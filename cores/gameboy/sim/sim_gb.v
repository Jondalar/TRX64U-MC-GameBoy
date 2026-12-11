// SPDX-License-Identifier: CERN-OHL-S-2.0
// Bench top: the machine (rtl/gamebub_gb.sv) and its boot ROM (rtl/gb_bootrom.v) on one clock. The cartridge memory, the picture and the
// checks are tb_gb.cpp's. With CARTMEM the board's path instead: the cartridge through rtl/gb_cartmem.v, the picture through rtl/gb_video.v
// and blocks/ddt/ddt_pixw.v into frame buffers in tb_gb.cpp's DDR2 model (ports c_* and e_* as layer2_gameboy.v wires them).
module sim_gb (
    input  wire        clock,
    input  wire        reset,
    input  wire        run,
    input  wire        is_cgb,
    input  wire        has_rtc,
    input  wire        has_ram,
    input  wire [2:0]  mbc_type,
    input  wire [7:0]  app_pad,          // gb_pad's sources (spec D8): the app's pad register, joysticks, keys
    input  wire [4:0]  joy1,
    input  wire [4:0]  joy2,
    input  wire [63:0] keys,
    input  wire        boot_we,          // the app's write port of the boot ROM
    input  wire [11:0] boot_waddr,
    input  wire [7:0]  boot_wdata,
    output wire [14:0] pixel,
    output wire        pixel_valid,
    output wire        hblank,
    output wire        vblank,
    output wire        lcd_on,
    output wire [3:0]  dmg_color,        // {isBg, paletteIndex, color[1:0]}
    output wire [9:0]  audio_l,
    output wire [9:0]  audio_r,
    output wire [15:0] au_l,             // Game Bub's filter chain: 16 bit at 48 kHz, new on au_valid
    output wire [15:0] au_r,
    output wire        au_valid,
`ifdef CARTMEM
    input  wire        ui_clk,
    input  wire        ui_rst,
    output wire [26:0] c_addr,
    output wire [2:0]  c_cmd,
    output wire        c_en,
    input  wire        c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0] c_wdf_mask,
    output wire        c_wdf_wren,
    input  wire [127:0] c_rd_data,
    input  wire        c_rd_valid,
    output wire        cache_busy,
    output wire [31:0] cache_misses,
    input  wire        correct,          // gb_video: colour correction of Game Boy Color colours
    output wire [26:0] e_addr,
    output wire        e_en,
    input  wire        e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire [7:0]  fb_latest,
    output wire [15:0] fb_over,
`endif
    output wire        mem_enable,
    output wire        mem_write,
    output wire        mem_rom,
    output wire [22:0] mem_addr,
    output wire [7:0]  mem_wdata,
    input  wire [7:0]  mem_rdata,        // without CARTMEM: tb_gb.cpp's memory
    input  wire [22:0] rom_mask,         // with CARTMEM: the image sizes minus 1
    input  wire [16:0] ram_mask,
    input  wire        mem_valid,
    output wire        stalled,
    output wire        enable,
    output wire [63:0] regs,             // B C D E H L F A
    output wire [15:0] pc
);
    wire        boot_rd;
    wire [11:0] boot_addr;
    wire [7:0]  boot_q;
    gb_bootrom boot (.clk(clock), .rd(boot_rd), .cgb(is_cgb), .addr(boot_addr), .q(boot_q),
                     .wclk(clock), .we(boot_we), .waddr(boot_waddr), .wdata(boot_wdata));
`ifdef CARTMEM
    // the cartridge memory through the cache and the DDR2 model of tb_gb.cpp (ROM at 0x01000000, RAM at 0x01800000)
    wire [7:0] cm_rdata;
    wire       cm_valid;
    gb_cartmem cm (
        .clk(clock), .req(mem_enable), .rom(mem_rom), .write(mem_write), .addr(mem_addr), .wdata(mem_wdata),
        .rdata(cm_rdata), .valid(cm_valid), .misses(cache_misses),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .rom_base(32'h01000000), .rom_mask(rom_mask), .ram_base(32'h01800000), .ram_mask(ram_mask),
        .flush(1'b0), .busy(cache_busy),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_wdf_rdy(c_rdy), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );
    wire [7:0] gb_rdata = cm_rdata;
    wire       gb_valid = cm_valid;

    // the picture: gb_video with the grey palette (gb_regs' reset value), ddt_pixw into four buffers from 0x01D00000, 1 MiB apart
    wire [255:0] grey_pal;
    genvar g;
    generate for (g = 0; g < 16; g = g + 1) begin : pal
        assign grey_pal[16 * g +: 16] = (g % 4 == 0) ? 16'h0000 : (g % 4 == 1) ? 16'h52AA : (g % 4 == 2) ? 16'hAD55 : 16'hFFFF;
    end endgenerate
    wire        v_dotst, v_hb, v_vb;
    wire [15:0] v_rgb;
    gb_video video (
        .clk(clock), .rst(reset), .machine_rst(reset | ~run), .enable(enable),
        .valid(pixel_valid), .pixel(pixel), .hblank(hblank), .vblank(vblank), .lcd_on(lcd_on),
        .dmg_color(dmg_color), .cgb(is_cgb), .correct(correct), .dmg_pal(grey_pal), .off_colour(16'hFFFF),
        .dotst(v_dotst), .rgb565(v_rgb), .hb(v_hb), .vb(v_vb)
    );
    wire [2:0] e_cmd;
    wire       e_wdf_wren;
    ddt_pixw #(.COLS(160), .LINES(144)) pixw (
        .sys_clk(clock), .sys_rst(reset), .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb),
        .quiet(), .frame_tgl(), .latest(fb_latest), .seq(), .overruns(fb_over), .lines_out(), .e_acc(), .ui_dbg(),
        .fb_base(32'h01D00000), .fb_stride(32'h00100000),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );
`else
    wire [7:0] gb_rdata = mem_rdata;
    wire       gb_valid = mem_valid;
`endif
    wire p_a, p_b, p_sel, p_sta, p_up, p_down, p_left, p_right;
    gb_pad pad (.clk(clock), .joy1(joy1), .joy2(joy2), .keys(keys), .app(app_pad), .a(p_a), .b(p_b), .select(p_sel), .start(p_sta),
                .up(p_up), .down(p_down), .left(p_left), .right(p_right));
    gb_TrxGameboy gb (
        .clock(clock), .reset(reset), .io_run(run), .io_isCgb(is_cgb),
        .io_cartConfig_hasRumble(1'b0), .io_cartConfig_hasRtc(has_rtc), .io_cartConfig_hasRam(has_ram),
        .io_cartConfig_mbcType(mbc_type), .io_cartConfig_enabled(1'b1),
        .io_joypad_start(p_sta), .io_joypad_select(p_sel), .io_joypad_b(p_b), .io_joypad_a(p_a),
        .io_joypad_down(p_down), .io_joypad_up(p_up), .io_joypad_left(p_left), .io_joypad_right(p_right),
        .io_ppu_pixel(pixel), .io_ppu_valid(pixel_valid), .io_ppu_hblank(hblank), .io_ppu_vblank(vblank), .io_ppu_lcdEnable(lcd_on),
        .io_ppu_dmgColor_isBg(dmg_color[3]), .io_ppu_dmgColor_paletteIndex(dmg_color[2]), .io_ppu_dmgColor_color(dmg_color[1:0]),
        .io_apu_left(audio_l), .io_apu_right(audio_r),
        .io_audio_left(au_l), .io_audio_right(au_r), .io_audio_valid(au_valid),
        .io_bootRom_read(boot_rd), .io_bootRom_address(boot_addr), .io_bootRom_data(boot_q),
        .io_dataAccess_enable(mem_enable), .io_dataAccess_write(mem_write), .io_dataAccess_selectRom(mem_rom),
        .io_dataAccess_address(mem_addr), .io_dataAccess_dataWrite(mem_wdata), .io_dataAccess_dataRead(gb_rdata),
        .io_dataAccess_valid(gb_valid),
        .io_rtcAccess_readState_halt(), .io_rtcAccess_readState_dayOverflow(), .io_rtcAccess_readState_days(),
        .io_rtcAccess_readState_hours(), .io_rtcAccess_readState_minutes(), .io_rtcAccess_readState_seconds(),
        .io_rtcAccess_writeState_halt(1'b0), .io_rtcAccess_writeState_dayOverflow(1'b0), .io_rtcAccess_writeState_days(9'd0),
        .io_rtcAccess_writeState_hours(5'd0), .io_rtcAccess_writeState_minutes(6'd0), .io_rtcAccess_writeState_seconds(6'd0),
        .io_rtcAccess_writeEnable(1'b0), .io_rtcAccess_latchSelect(1'b0),
        .io_stalled(stalled), .io_enable(enable),
        .io_cpuDebug_regB(regs[63:56]), .io_cpuDebug_regC(regs[55:48]), .io_cpuDebug_regD(regs[47:40]), .io_cpuDebug_regE(regs[39:32]),
        .io_cpuDebug_regH(regs[31:24]), .io_cpuDebug_regL(regs[23:16]), .io_cpuDebug_regF(regs[15:8]), .io_cpuDebug_regA(regs[7:0]),
        .io_cpuDebug_regSp(), .io_cpuDebug_regPc(pc)
    );
endmodule
