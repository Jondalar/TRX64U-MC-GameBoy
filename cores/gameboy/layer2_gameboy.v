// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy core (docs/specs/gameboy.md): Game Bub's Game Boy / Game Boy Color machine (rtl/gamebub_gb.sv, generated from chisel/) on
// its own 8 MHz clock (rtl/gb_clk.v), the cartridge image in the DDR2 behind a cache on the port c_* (rtl/gb_cartmem.v), the picture as an
// RGB565 frame buffer in the DDR2 through the port e_* (rtl/gb_video.v, rtl/gb_fbw.v) for the host's pixel layer, the sound at
// 48 kHz to the host's audio, the buttons from the app's USB pad and the C64's joysticks and keys (rtl/gb_pad.v). The app's window: the
// common registers of rtl/ddt_regs.v and the core's own (rtl/gb_regs.v). The module has exactly the ports of the contract
// (blocks/contract/layer2_ports.txt); tools/build_core.sh renames it to `layer2` and builds host and core as one bitstream.
// What the core does not use sits at the idle value of the host's decoupler (MultiCore host/top.v): no drive, no IEC, no cartridge port.
`timescale 1ns / 1ps
module layer2_gameboy (
    input  wire IEC_ATN_I,
    input  wire IEC_CLOCK_I,
    input  wire IEC_DATA_I,
    input  wire SLOT_DMAn,
    input  wire SLOT_EXROMn,
    input  wire SLOT_GAMEn,
    input  wire SLOT_IRQn,
    input  wire SLOT_NMIn,
    input  wire SLOT_RST_I,
    input  wire adc_bclk,
    input  wire adc_lrck,
    input  wire adc_sdo,
    input  wire ap_gnt,
    input  wire app_cart_force_tgl,
    input  wire app_cart_kill_tgl,
    input  wire app_pause,
    input  wire app_stop,
    input  wire audio_sample_en,
    input  wire c2n_motor_i,
    input  wire c2n_read_i,
    input  wire c2n_sense_i,
    input  wire c2n_write_i,
    input  wire c64_freeze,
    input  wire c64_gclk,
    input  wire c64_halt_req,
    input  wire c64_restore,
    input  wire c_rd_valid,
    input  wire c_rdy,
    input  wire c_wdf_rdy,
    input  wire core_reset_req,
    input  wire cpu_clk,
    input  wire cpu_rst,
    input  wire cw_re,
    input  wire cw_we,
    input  wire dbg_re,
    input  wire dbg_trx_sel,
    input  wire dbg_we,
    input  wire ddr_calib,
    input  wire dma_bus,
    input  wire dma_req_tgl,
    input  wire dma_rom,
    input  wire dma_we,
    input  wire drv_c64_rst_n,
    input  wire drv_c64_stop,
    input  wire drv_done_tgl,
    input  wire drv_io_rd,
    input  wire drv_io_wr,
    input  wire drv_t16,
    input  wire drv_t1k,
    input  wire drv_t4,
    input  wire e_rd_valid,
    input  wire e_rdy,
    input  wire gcr_io_rd,
    input  wire gcr_io_wr,
    input  wire iec_port_off,
    input  wire iec_rst_n_cpu,
    input  wire mclk,
    input  wire mclk_rst,
    input  wire port_req,
    input  wire port_rom,
    input  wire port_we,
    input  wire pp_grant,
    input  wire pp_ready,
    input  wire px_ev_flip,
    input  wire px_ev_vsync,
    input  wire reu_cmd_ready,
    input  wire reu_rdata_valid,
    input  wire sid2x_clk,
    input  wire sidcv_we,
    input  wire smp_en,
    input  wire smp_f_done_tgl,
    input  wire snp_rack,
    input  wire snp_req,
    input  wire snp_rwn,
    input  wire stop_tgl,
    input  wire sys_clk,
    input  wire sys_rst,
    input  wire turbo_upd,
    input  wire ui_clk,
    input  wire ui_rst,
    input  wire [11:0] sidcv_addr,
    input  wire [127:0] c_rd_data,
    input  wire [127:0] drv_done_rdata,
    input  wire [15:0] dma_addr,
    input  wire [15:0] port_addr,
    input  wire [15:0] reu_rdata,
    input  wire [15:0] sid_base,
    input  wire [15:0] sid_mask,
    input  wire [16:0] cw_addr,
    input  wire [1:0] drv_halt_s,
    input  wire [1:0] mc_halt_s,
    input  wire [1:0] sid_res,
    input  wire [1:0] sid_waves,
    input  wire [1:0] vmode_sys,
    input  wire [23:0] dbg_addr,
    input  wire [23:0] drv_io_addr,
    input  wire [23:0] gcr_io_addr,
    input  wire [25:0] snp_addr,
    input  wire [2:0] sid_split,
    input  wire [31:0] dbg_wdata,
    input  wire [31:0] host_caps,
    input  wire [31:0] sid_gains,
    input  wire [31:0] sid_gains2,
    input  wire [31:0] smp_f_data,
    input  wire [31:0] snp_rdata,
    input  wire [31:0] snp_wdata,
    input  wire [31:0] usr_access,
    input  wire [3:0] paddle_cmp_i,
    input  wire [3:0] reu_s2,
    input  wire [3:0] sid_digi,
    input  wire [3:0] snp_be,
    input  wire [4:0] c64_joy1,
    input  wire [4:0] c64_joy2,
    input  wire [4:0] machine_ctl,
    input  wire [4:0] sid_lv_addr,
    input  wire [5:0] app_s2,
    input  wire [63:0] c64_keys,
    input  wire [63:0] ddr_cal,
    input  wire [7:0] SLOT_DATA,
    input  wire [7:0] bus_m_s2,
    input  wire [7:0] cart_type_s2,
    input  wire [7:0] cw_wdata,
    input  wire [7:0] dma_wdata,
    input  wire [7:0] drv_io_wdata,
    input  wire [7:0] gcr_io_wdata,
    input  wire [7:0] port_wdata,
    input  wire [7:0] px_rdata,
    input  wire [7:0] sidcv_wdata,
    input  wire [7:0] snp_dack_tag,
    input  wire [7:0] snp_rack_tag,
    input  wire [7:0] snp_tag,
    input  wire [7:0] turbo_en,
    input  wire [7:0] turbo_prefer,
    input  wire [9:0] cram_addr,
    output wire IEC_ATN_O,
    output wire IEC_CLOCK_O,
    output wire IEC_DATA_O,
    output wire SLOT_ADDRDIR,
    output wire SLOT_ADDROEn,
    output wire SLOT_BA,
    output wire SLOT_DATADIR,
    output wire SLOT_DATAOEn,
    output wire SLOT_DOTCLK,
    output wire SLOT_IO1n,
    output wire SLOT_IO2n,
    output wire SLOT_PHI2,
    output wire SLOT_ROMHn,
    output wire SLOT_ROMLn,
    output wire ap_req,
    output wire c2n_motor_en,
    output wire c2n_motor_o,
    output wire c2n_read_en,
    output wire c2n_read_o,
    output wire c2n_sense_o,
    output wire c2n_write_en,
    output wire c2n_write_o,
    output wire c64_atn_o,
    output wire c64_ce,
    output wire c64_clk_o,
    output wire c64_data_o,
    output wire c64_halted,
    output wire c_en,
    output wire c_wdf_wren,
    output wire cart_active,
    output wire cw_ack,
    output wire cw_irq,
    output wire d7ff_ev,
    output wire dbg_ev,
    output wire dbg_own,
    output wire dbg_stop,
    output wire dma_done_tgl,
    output wire drv_clk_o,
    output wire drv_data_o,
    output wire drv_io_ack,
    output wire drv_io_nc,
    output wire drv_tgl,
    output wire drv_we,
    output wire e_en,
    output wire e_wdf_wren,
    output wire gate_frz,
    output wire gcr_io_ack,
    output wire gcr_io_nc,
    output wire paddle_adj_en,
    output wire paddle_adj_o,
    output wire paddle_dis_en,
    output wire paddle_dis_o,
    output wire pp_eof,
    output wire pp_req,
    output wire pp_valid,
    output wire px_re,
    output wire px_we,
    output wire reu_cmd_valid,
    output wire reu_cmd_we,
    output wire sid_sock1_n,
    output wire sid_sock2_n,
    output wire sid_sock_addr,
    output wire slot_ahi_t,
    output wire slot_d_t,
    output wire slot_rst_o,
    output wire slot_rw,
    output wire smp_f_tgl,
    output wire trx_j_rvalid,
    output wire win_cram_use,
    output wire win_port_rom,
    output wire win_port_use,
    output wire win_port_we,
    output wire [127:0] c_wdf_data,
    output wire [127:0] e_wdf_data,
    output wire [15:0] ap_addr,
    output wire [15:0] c_wdf_mask,
    output wire [15:0] e_wdf_mask,
    output wire [15:0] reu_wdata,
    output wire [15:0] slot_a,
    output wire [15:0] tx_view,
    output wire [15:0] win_port_addr,
    output wire [1:0] reu_wdata_we,
    output wire [23:0] reu_cmd_addr,
    output wire [255:0] drive_dbg,
    output wire [25:0] drv_addr,
    output wire [26:0] c_addr,
    output wire [26:0] e_addr,
    output wire [26:0] smp_f_addr,
    output wire [2:0] c_cmd,
    output wire [2:0] drive_leds_n,
    output wire [2:0] e_cmd,
    output wire [31:0] drv_wdata,
    output wire [31:0] trx_j_rdata,
    output wire [3:0] cram_rdata,
    output wire [3:0] drv_be,
    output wire [3:0] pix_color,
    output wire [4:0] c64_leds,
    output wire [7:0] ap_wdata,
    output wire [7:0] cw_rdata,
    output wire [7:0] d7ff_data,
    output wire [7:0] dma_rdata_q,
    output wire [7:0] drv_io_rdata,
    output wire [7:0] gcr_io_rdata,
    output wire [7:0] pp_data,
    output wire [7:0] ram_rdata,
    output wire [7:0] sid_lv_data,
    output wire [7:0] slot_d_o,
    output wire [7:0] win_port_wdata,
    output wire [8:0] pix_y,
    output wire [9:0] pix_x,
    output wire [9:0] win_cram_addr,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r
);

    // ---------------------------------------------------------------- the machine's clock and reset
    wire gb_clk, gb_locked;
    gb_clk clkgen (.cpu_clk(cpu_clk), .rst(cpu_rst), .gb_clk(gb_clk), .locked(gb_locked));

    // CTRL (0x0A0, ddt_regs): b0 reset hold, b1 halt (Freeze). The machine is held in reset until the app sets gb_regs CTRL.run.
    wire [7:0]  ctrl;
    wire        g_run;
    // app_pause is no pause request: it says whether the app's C64_STOP may pause this core (top.v: gate_frz & !machine_ctl[4]), 1 on the
    // board the whole time; the stop itself comes through c64_halt_req. In this line it held the machine from power-on (black, silent).
    wire        halt = c64_halt_req | mc_halt_s[1] | machine_ctl[1] | ctrl[1];
    reg         halted_q = 1'b0;
    always @(posedge cpu_clk) halted_q <= halt;
    wire        m_rst_cpu = cpu_rst | ctrl[0] | ~g_run;
    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_s = 3'b111;
    (* ASYNC_REG = "TRUE" *) reg [1:0] halt_s = 2'b11;
    wire        gb_rst = rst_s[2];              // the machine's reset (gb_clk)
    always @(posedge gb_clk or negedge gb_locked) begin
        if (!gb_locked) rst_s <= 3'b111;
        else rst_s <= {rst_s[1:0], m_rst_cpu};
    end
    always @(posedge gb_clk) halt_s <= {halt_s[0], halted_q};
    assign c64_halted = halted_q;
    assign c64_leds = 5'd0;
    wire [7:0] status = {6'd0, halted_q, ctrl[0] | cpu_rst | ~g_run};

    // ---------------------------------------------------------------- the window the app reads (0x101A0000, app/gateware.toml)
    wire [31:0] fb_base, fb_stride;
    wire [7:0]  fb_latest, fb_seq;
    wire [15:0] fb_over;
    wire [7:0]  ddt_rdata, gb_rdata;
    reg  [31:0] frames = 32'd0;
    // the register blocks' read port, shared with rtl/trx_jrd.v (the JTAG read, in clocks the app leaves free; its ack hidden)
    wire        j_re, j_ack, ddt_ack;
    wire [16:0] j_addr;
    wire        reg_re = cw_re | j_re;
    wire [16:0] reg_addr = j_re ? j_addr : cw_addr;
    ddt_regs #(.ID(32'h594F4247), .GEOM_LINES(16'd144), .PIX_W(16'd160)) regs (     // ID "GBOY", byte 0 first
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(ddt_rdata), .ack(ddt_ack), .irq(cw_irq),
        .build(usr_access), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ctrl(ctrl), .status(status), .info(frames),
        .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .fb_base(fb_base), .fb_stride(fb_stride)
    );
    assign cw_rdata = ddt_rdata | gb_rdata;
    assign cw_ack = ddt_ack & ~j_ack;

    wire        g_cgb, g_has_ram, g_has_rtc, g_correct, g_flush_tgl, g_boot_we, g_rtc_latch, g_rtc_we_tgl;
    wire [2:0]  g_mbc;
    wire [7:0]  g_pad, g_boot_data;
    wire [11:0] g_boot_addr;
    wire [31:0] g_rom_base, g_ram_base;
    wire [22:0] g_rom_mask;
    wire [16:0] g_ram_mask;
    wire [39:0] g_rtc_wr, rtc_rd;
    wire [255:0] g_pal;
    wire [15:0] g_off, gb_pc;
    wire        cache_busy;
    wire [31:0] misses;
    reg  [31:0] ram_writes = 32'd0, stalls = 32'd0;
    gb_regs gregs (
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(gb_rdata),
        .run(g_run), .cgb(g_cgb), .has_ram(g_has_ram), .has_rtc(g_has_rtc), .mbc(g_mbc), .correct(g_correct), .pad(g_pad),
        .rom_base(g_rom_base), .rom_mask(g_rom_mask), .ram_base(g_ram_base), .ram_mask(g_ram_mask),
        .flush_tgl(g_flush_tgl), .cache_busy(cache_busy), .misses(misses), .ram_writes(ram_writes), .stalls(stalls), .pc(gb_pc),
        .boot_we(g_boot_we), .boot_addr(g_boot_addr), .boot_data(g_boot_data),
        .rtc_rd(rtc_rd), .rtc_wr(g_rtc_wr), .rtc_latch(g_rtc_latch), .rtc_we_tgl(g_rtc_we_tgl),
        .dmg_pal(g_pal), .off_colour(g_off)
    );

    // the drive and GCR windows: nothing behind them, they answer at once with 0 (a stray access is no bus timeout)
    reg drv_ack_r = 1'b0, gcr_ack_r = 1'b0;
    always @(posedge cpu_clk) begin
        drv_ack_r <= drv_io_rd | drv_io_wr;
        gcr_ack_r <= gcr_io_rd | gcr_io_wr;
    end
    assign drv_io_ack = drv_ack_r;
    assign gcr_io_ack = gcr_ack_r;
    assign drv_io_rdata = 8'd0;
    assign gcr_io_rdata = 8'd0;
    assign drv_io_nc = 1'b0;
    assign gcr_io_nc = 1'b0;

    // ---------------------------------------------------------------- the machine (gb_clk)
    wire        jp_a, jp_b, jp_sel, jp_start, jp_up, jp_down, jp_left, jp_right;
    gb_pad pad (
        .clk(gb_clk), .joy1(c64_joy1), .joy2(c64_joy2), .keys(c64_keys), .app(g_pad),
        .a(jp_a), .b(jp_b), .select(jp_sel), .start(jp_start), .up(jp_up), .down(jp_down), .left(jp_left), .right(jp_right)
    );

    // RTC writes: a toggle from cpu_clk; RTC_W and the latch select are quasi-static (the app sets them before the toggle)
    (* ASYNC_REG = "TRUE" *) reg [2:0] rtcw_s = 3'd0;
    always @(posedge gb_clk) rtcw_s <= {rtcw_s[1:0], g_rtc_we_tgl};
    wire        rtc_we = rtcw_s[2] ^ rtcw_s[1];

    wire [14:0] px;
    wire        px_valid, ppu_hb, ppu_vb, lcd_on, dmg_isbg, dmg_pi;
    wire [1:0]  dmg_shade;
    wire [15:0] au_l, au_r;
    wire        au_valid;
    wire        boot_rd;
    wire [11:0] boot_a;
    wire [7:0]  boot_q;
    wire        da_en, da_write, da_rom, da_valid;
    wire [22:0] da_addr;
    wire [7:0]  da_wdata, da_rdata;
    wire        gb_stalled, gb_enable;
    wire        rtc_halt, rtc_ovf;
    wire [8:0]  rtc_days;
    wire [4:0]  rtc_hours;
    wire [5:0]  rtc_min, rtc_sec;
    assign rtc_rd = {rtc_ovf, rtc_halt, 5'd0, rtc_days, 3'd0, rtc_hours, 2'd0, rtc_min, 2'd0, rtc_sec};    // gb_regs RTC layout
    gb_TrxGameboy gb (
        .clock(gb_clk), .reset(gb_rst),
        .io_run(~halt_s[1]), .io_isCgb(g_cgb),
        .io_cartConfig_hasRumble(1'b0), .io_cartConfig_hasRtc(g_has_rtc), .io_cartConfig_hasRam(g_has_ram),
        .io_cartConfig_mbcType(g_mbc), .io_cartConfig_enabled(1'b1),
        .io_joypad_start(jp_start), .io_joypad_select(jp_sel), .io_joypad_b(jp_b), .io_joypad_a(jp_a),
        .io_joypad_down(jp_down), .io_joypad_up(jp_up), .io_joypad_left(jp_left), .io_joypad_right(jp_right),
        .io_ppu_pixel(px), .io_ppu_valid(px_valid), .io_ppu_hblank(ppu_hb), .io_ppu_vblank(ppu_vb), .io_ppu_lcdEnable(lcd_on),
        .io_ppu_dmgColor_isBg(dmg_isbg), .io_ppu_dmgColor_paletteIndex(dmg_pi), .io_ppu_dmgColor_color(dmg_shade),
        .io_apu_left(), .io_apu_right(),
        .io_audio_left(au_l), .io_audio_right(au_r), .io_audio_valid(au_valid),
        .io_bootRom_read(boot_rd), .io_bootRom_address(boot_a), .io_bootRom_data(boot_q),
        .io_dataAccess_enable(da_en), .io_dataAccess_write(da_write), .io_dataAccess_selectRom(da_rom),
        .io_dataAccess_address(da_addr), .io_dataAccess_dataWrite(da_wdata), .io_dataAccess_dataRead(da_rdata),
        .io_dataAccess_valid(da_valid),
        .io_rtcAccess_readState_halt(rtc_halt), .io_rtcAccess_readState_dayOverflow(rtc_ovf),
        .io_rtcAccess_readState_days(rtc_days), .io_rtcAccess_readState_hours(rtc_hours),
        .io_rtcAccess_readState_minutes(rtc_min), .io_rtcAccess_readState_seconds(rtc_sec),
        .io_rtcAccess_writeState_halt(g_rtc_wr[38]), .io_rtcAccess_writeState_dayOverflow(g_rtc_wr[39]),
        .io_rtcAccess_writeState_days({g_rtc_wr[32], g_rtc_wr[31:24]}), .io_rtcAccess_writeState_hours(g_rtc_wr[20:16]),
        .io_rtcAccess_writeState_minutes(g_rtc_wr[13:8]), .io_rtcAccess_writeState_seconds(g_rtc_wr[5:0]),
        .io_rtcAccess_writeEnable(rtc_we), .io_rtcAccess_latchSelect(g_rtc_latch),
        .io_stalled(gb_stalled), .io_enable(gb_enable),
        .io_cpuDebug_regB(), .io_cpuDebug_regC(), .io_cpuDebug_regD(), .io_cpuDebug_regE(), .io_cpuDebug_regH(), .io_cpuDebug_regL(),
        .io_cpuDebug_regF(), .io_cpuDebug_regA(), .io_cpuDebug_regSp(), .io_cpuDebug_regPc(gb_pc)
    );

    // the boot ROM: SameBoy's built in (rtl/gb_bootrom.v); the app may overwrite it with the user's own through BOOT_ADDR/BOOT_DATA
    gb_bootrom bootrom (
        .clk(gb_clk), .rd(boot_rd), .cgb(g_cgb), .addr(boot_a), .q(boot_q),
        .wclk(cpu_clk), .we(g_boot_we), .waddr(g_boot_addr), .wdata(g_boot_data)
    );

    // statistics for the app: cartridge RAM writes (the app saves when they move), clocks held for the cartridge memory, frames
    always @(posedge gb_clk) begin
        if (da_en && da_write && !da_rom) ram_writes <= ram_writes + 32'd1;
        if (gb_stalled) stalls <= stalls + 32'd1;
    end

    // ---------------------------------------------------------------- the cartridge memory: the images in the DDR2 through the port c_*
    (* ASYNC_REG = "TRUE" *) reg [2:0] fl_s = 3'd0;
    reg         flush = 1'b0;
    always @(posedge ui_clk) begin
        fl_s <= {fl_s[1:0], g_flush_tgl};
        flush <= fl_s[2] ^ fl_s[1];
    end
    gb_cartmem cartmem (
        .clk(gb_clk), .req(da_en), .rom(da_rom), .write(da_write), .addr(da_addr), .wdata(da_wdata),
        .rdata(da_rdata), .valid(da_valid), .misses(misses),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .rom_base(g_rom_base), .rom_mask(g_rom_mask), .ram_base(g_ram_base), .ram_mask(g_ram_mask),
        .flush(flush), .busy(cache_busy),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_wdf_rdy(c_wdf_rdy), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );

    // ---------------------------------------------------------------- the picture: four RGB565 buffers in the DDR2 through the port e_*
    wire        v_dotst, v_hb, v_vb;
    wire [15:0] v_rgb;
    gb_video video (
        .clk(gb_clk), .rst(~gb_locked), .machine_rst(gb_rst), .enable(gb_enable),
        .valid(px_valid), .pixel(px), .hblank(ppu_hb), .vblank(ppu_vb), .lcd_on(lcd_on),
        .dmg_color({dmg_isbg, dmg_pi, dmg_shade}), .cgb(g_cgb), .correct(g_correct), .dmg_pal(g_pal), .off_colour(g_off),
        .dotst(v_dotst), .rgb565(v_rgb), .hb(v_hb), .vb(v_vb)
    );
    reg vb_q = 1'b1;
    always @(posedge gb_clk) if (v_dotst) begin
        vb_q <= v_vb;
        if (v_vb && !vb_q) frames <= frames + 32'd1;
    end
    // rows of 160 pixels back to back, as the host's layer reads them (w of app/desc.toml [video])
    gb_fbw #(.COLS(160), .LINES(144)) pixw (
        .sys_clk(gb_clk), .sys_rst(~gb_locked), .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb),
        .latest(fb_latest), .seq(fb_seq), .overruns(fb_over),
        .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );

    // ---------------------------------------------------------------- the sound: 16 bit at 48 kHz of gb_clk to the host's mclk
    // The filter holds its output between `valid` pulses (about 175 gb_clk) and updates it two clocks after one; the toggle crosses four
    // clocks after the pulse, so the value mclk takes on the toggle is the new one and stays for the rest of the period.
    reg  [3:0]  au_d = 4'd0;
    reg         au_tgl = 1'b0;
    always @(posedge gb_clk) begin
        au_d <= {au_d[2:0], au_valid};
        if (au_d[3]) au_tgl <= ~au_tgl;
    end
    (* ASYNC_REG = "TRUE" *) reg [2:0] au_s = 3'd0;
    reg  signed [23:0] aud_l = 24'sd0, aud_r = 24'sd0;
    always @(posedge mclk) begin
        au_s <= {au_s[1:0], au_tgl};
        if (au_s[2] ^ au_s[1]) begin
            aud_l <= {au_l, 8'd0};
            aud_r <= {au_r, 8'd0};
        end
        if (mclk_rst) begin aud_l <= 24'sd0; aud_r <= 24'sd0; end
    end
    assign audio_l = aud_l;
    assign audio_r = aud_r;

    // ---------------------------------------------------------------- the raster the host's scaler locks to
    // 504 dots of 4 sys_clk, 312 lines, colour 0; not tied to the picture, never stops (MultiCore's null, NES, ZX and DDT cores)
    reg [1:0] dph = 2'd0;
    reg [8:0] dx = 9'd0, dy = 9'd0;
    always @(posedge sys_clk) begin
        dph <= dph + 2'd1;
        if (dph == 2'd3) begin
            if (dx == 9'd503) begin
                dx <= 9'd0;
                dy <= (dy == 9'd311) ? 9'd0 : dy + 9'd1;
            end else dx <= dx + 9'd1;
        end
    end
    assign pix_color = 4'd0;
    assign pix_x = {1'b0, dx};
    assign pix_y = dy;

    // ---------------------------------------------------------------- a load on every clock port (MultiCore's DDT cores do the same)
    ddt_clk_load ld_gclk (.clk(c64_gclk));
    ddt_clk_load ld_sid2 (.clk(sid2x_clk));
    ddt_clk_load ld_adc  (.clk(adc_bclk));

    assign c64_ce = 1'b1;               // the enable of the host's c64_gclk gate: 0 would stop that clock
    assign gate_frz = 1'b1;             // the app's C64_STOP may pause the core (top.v: app_pause = gate_frz & !machine_ctl[4])

    // ---------------------------------------------------------------- idle values (the host decoupler's, MultiCore host/top.v)
    assign IEC_ATN_O = 1'b0;
    assign IEC_CLOCK_O = 1'b0;
    assign IEC_DATA_O = 1'b0;
    assign c64_atn_o = 1'b1;
    assign c64_clk_o = 1'b1;
    assign c64_data_o = 1'b1;
    assign drv_clk_o = 1'b1;
    assign drv_data_o = 1'b1;
    assign SLOT_ADDRDIR = 1'b1;
    assign SLOT_ADDROEn = 1'b1;
    assign SLOT_BA = 1'b1;
    assign SLOT_DATADIR = 1'b1;
    assign SLOT_DATAOEn = 1'b1;
    assign SLOT_DOTCLK = 1'b0;
    assign SLOT_IO1n = 1'b1;
    assign SLOT_IO2n = 1'b1;
    assign SLOT_PHI2 = 1'b0;
    assign SLOT_ROMHn = 1'b1;
    assign SLOT_ROMLn = 1'b1;
    assign slot_a = {16{1'b1}};
    assign slot_ahi_t = 1'b1;
    assign slot_d_o = {8{1'b1}};
    assign slot_d_t = 1'b1;
    assign slot_rst_o = 1'b0;
    assign slot_rw = 1'b1;
    assign ap_addr = 16'd0;
    assign ap_req = 1'b0;
    assign ap_wdata = 8'd0;
    assign cart_active = 1'b0;
    assign cram_rdata = 4'd0;
    assign d7ff_data = 8'd0;
    assign d7ff_ev = 1'b0;
    assign dbg_ev = 1'b0;
    assign dbg_own = 1'b0;
    assign dbg_stop = 1'b0;
    assign dma_done_tgl = 1'b0;
    assign dma_rdata_q = 8'd0;
    assign drive_dbg = 256'd0;
    assign drive_leds_n = 3'b111;
    assign drv_addr = 26'd0;
    assign drv_be = 4'd0;
    assign drv_tgl = 1'b0;
    assign drv_we = 1'b0;
    assign drv_wdata = 32'd0;
    assign paddle_adj_en = 1'b0;
    assign paddle_adj_o = 1'b0;
    assign paddle_dis_en = 1'b0;
    assign paddle_dis_o = 1'b0;
    assign pp_data = 8'd0;
    assign pp_eof = 1'b0;
    assign pp_req = 1'b0;
    assign pp_valid = 1'b0;
    assign ram_rdata = 8'd0;
    assign reu_cmd_addr = 24'd0;
    assign reu_cmd_valid = 1'b0;
    assign reu_cmd_we = 1'b0;
    assign reu_wdata = 16'd0;
    assign reu_wdata_we = 2'd0;
    assign sid_lv_data = 8'd0;
    assign sid_sock1_n = 1'b1;
    assign sid_sock2_n = 1'b1;
    assign sid_sock_addr = 1'b0;
    assign smp_f_addr = 27'd0;
    assign smp_f_tgl = 1'b0;
    assign c2n_motor_en = 1'b0;
    assign c2n_motor_o = 1'b0;
    assign c2n_read_en = 1'b0;
    assign c2n_read_o = 1'b0;
    assign c2n_sense_o = 1'b0;
    assign c2n_write_en = 1'b0;
    assign c2n_write_o = 1'b0;
    // the window over JTAG (tools/trxdbg.sh trx <off>), read only; out with the host's debug master (features without "jtag")
    trx_jrd jrd (
        .sys_clk(sys_clk), .dbg_addr(dbg_addr), .dbg_re(dbg_re), .dbg_we(dbg_we), .dbg_wdata(dbg_wdata), .dbg_trx_sel(dbg_trx_sel),
        .j_rdata(trx_j_rdata), .j_rvalid(trx_j_rvalid),
        .cpu_clk(cpu_clk), .cw_re(cw_re), .cw_we(cw_we), .j_re(j_re), .j_addr(j_addr), .rdata(cw_rdata), .j_ack(j_ack)
    );
    assign tx_view = 16'd0;
    assign win_cram_addr = 10'd0;
    assign win_cram_use = 1'b0;
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_use = 1'b0;
    assign win_port_wdata = 8'd0;
    assign win_port_we = 1'b0;

endmodule
