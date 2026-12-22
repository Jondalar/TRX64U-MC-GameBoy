// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy Advance core (docs/specs/gba.md): Game Bub's Game Boy Advance machine (rtl/gamebub_gba.sv, generated from chisel/) on its
// own 18.44 MHz clock (rtl/gba_clk.v), paced to the Game Boy Advance's 16.78 MHz (TrxGba: it catches up after a memory held it);
// cartridge ROM, EWRAM and save memory in the DDR2 behind caches on the port c_* (rtl/gba_mem.v); the BIOS, the user's own file, in
// block RAM (rtl/gba_bios.v); the picture as an RGB565 frame buffer in the DDR2 through the port e_* (rtl/gba_video.v, rtl/gba_fbw.v)
// for the host's pixel layer; the sound at 48 kHz of machine time through a FIFO (rtl/gba_aufifo.v) to the host's audio; the buttons from the app's
// USB pad and the C64's joysticks and keys (rtl/gba_pad.v). The app's window: the common registers of rtl/ddt_regs.v (this core's
// copy: the frame buffers at 0x01C00000, below the ROM) and the core's own (rtl/gba_regs.v). The module has exactly the ports of the
// contract (contract/layer2_ports.txt); tools/build_core.sh renames it to `layer2` and builds host and core as one bitstream.
// What the core does not use sits at the idle value of the host's decoupler (MultiCore host/top.v): no drive, no IEC, no cartridge port.
//
// DDR2 (byte addresses; MultiCore session 2026-12-11: a large SDK core may use 0x01000000-0x03FFFFFF while it runs):
//   0x01000000-0x0103FFFF EWRAM, 0x01040000-0x0105FFFF save memory, 0x01C00000-0x01FFFFFF four frame buffers (the base reads them
//   only below 0x02000000), 0x02000000-0x03FFFFFF the cartridge image (to 32 MiB).
`timescale 1ns / 1ps
module layer2_gba (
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
    wire gba_clk, aud_clk, gba_locked;
    wire m_enable;
    reg  aud_ce = 1'b0;                         // the clock after the machine advanced: aud_clk passes it (the filter's clock)
    gba_clk clkgen (.cpu_clk(cpu_clk), .rst(cpu_rst), .aud_ce(aud_ce), .gba_clk(gba_clk), .aud_clk(aud_clk), .locked(gba_locked));
    always @(posedge gba_clk) aud_ce <= m_enable;
    // CTRL (0x0A0, ddt_regs): b0 reset hold, b1 halt (Freeze). The machine is held in reset until the app sets gba_regs CTRL.run.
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
    wire        m_rst = rst_s[2];               // the machine's reset (gba_clk)
    always @(posedge gba_clk or negedge gba_locked) begin
        if (!gba_locked) rst_s <= 3'b111;
        else rst_s <= {rst_s[1:0], m_rst_cpu};
    end
    always @(posedge gba_clk) halt_s <= {halt_s[0], halted_q};
    assign c64_halted = halted_q;
    assign c64_leds = 5'd0;
    wire [7:0] status = {6'd0, halted_q, ctrl[0] | cpu_rst | ~g_run};
    // ---------------------------------------------------------------- the window the app reads (0x101A0000, app/gateware.toml)
    wire [31:0] fb_base, fb_stride;
    wire [7:0]  fb_latest, fb_seq;
    wire [15:0] fb_over;
    wire [7:0]  ddt_rdata, g_rdata;
    reg  [31:0] frames = 32'd0;
    // the register blocks' read port, shared with rtl/trx_jrd.v (the JTAG read, in clocks the app leaves free; its ack hidden)
    wire        j_re, j_ack, ddt_ack;
    wire [16:0] j_addr;
    wire        reg_re = cw_re | j_re;
    wire [16:0] reg_addr = j_re ? j_addr : cw_addr;
    ddt_regs #(.ID(32'h44414247), .GEOM_LINES(16'd160), .PIX_W(16'd240), .FB_BASE(32'h01C00000), .FB_STRIDE(32'h00100000)) regs (  // "GBAD"
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(ddt_rdata), .ack(ddt_ack), .irq(cw_irq),
        .build(usr_access), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ctrl(ctrl), .status(status), .info(frames),
        .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .fb_base(fb_base), .fb_stride(fb_stride)
    );
    assign cw_rdata = ddt_rdata | g_rdata;
    assign cw_ack = ddt_ack & ~j_ack;
    wire        g_has_rtc, g_has_gpio, g_bk_auto, g_bk_size, g_bk_detect, g_flush_tgl, g_bios_we, g_rtc_sel, g_rtc_we_tgl;
    wire [7:0]  save_found;
    wire [1:0]  g_bk_type;
    wire [9:0]  g_pad;
    wire [24:0] g_rom_last;
    wire [13:0] g_bios_addr;
    wire [7:0]  g_bios_data;
    wire [31:0] g_rtc_wr, rtc_rd;
    wire        cache_busy;
    wire [31:0] rom_misses, ew_misses;
    reg  [31:0] save_writes = 32'd0, stalls = 32'd0;
    wire [13:0] lag_max;
    wire [15:0] au_under, au_over;
    wire [7:0]  au_level;
    gba_regs gregs (
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(g_rdata),
        .run(g_run), .has_rtc(g_has_rtc), .has_gpio(g_has_gpio), .bk_auto(g_bk_auto), .bk_size(g_bk_size), .bk_type(g_bk_type),
        .bk_detect(g_bk_detect), .save_found(save_found), .pad(g_pad), .rom_last(g_rom_last), .flush_tgl(g_flush_tgl), .cache_busy(cache_busy),
        .rom_misses(rom_misses), .ew_misses(ew_misses), .stalls(stalls), .save_writes(save_writes), .frames(frames),
        .lag_max(lag_max), .au_under(au_under), .au_over(au_over), .au_level(au_level),
        .bios_we(g_bios_we), .bios_addr(g_bios_addr), .bios_data(g_bios_data),
        .rtc_rd(rtc_rd), .rtc_wr(g_rtc_wr), .rtc_sel(g_rtc_sel), .rtc_we_tgl(g_rtc_we_tgl)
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
    // ---------------------------------------------------------------- the machine (gba_clk)
    wire        k_a, k_b, k_sel, k_start, k_up, k_down, k_left, k_right, k_l, k_r;
    gba_pad pad (
        .clk(gba_clk), .joy1(c64_joy1), .joy2(c64_joy2), .keys(c64_keys), .app(g_pad),
        .a(k_a), .b(k_b), .select(k_sel), .start(k_start), .up(k_up), .down(k_down), .left(k_left), .right(k_right), .l(k_l), .r(k_r)
    );
    // RTC writes: a toggle from cpu_clk; RTC_W and the register select are quasi-static (the app sets them before the toggle)
    (* ASYNC_REG = "TRUE" *) reg [2:0] rtcw_s = 3'd0;
    always @(posedge gba_clk) rtcw_s <= {rtcw_s[1:0], g_rtc_we_tgl};
    wire        rtc_we = rtcw_s[2] ^ rtcw_s[1];
    wire [14:0] px;
    wire        px_valid, ppu_hb, ppu_vb;
    wire [15:0] au_l, au_r;
    wire        au_valid;
    wire        bios_rd;
    wire [11:0] bios_a;
    wire [31:0] bios_q;
    wire        ew_en, ew_we, ew_done;
    wire [16:0] ew_addr;
    wire [15:0] ew_wdata, ew_rdata;
    wire [1:0]  ew_strb;
    wire        rom_en, rom_ready;
    wire [23:0] rom_addr;
    wire [15:0] rom_data;
    wire        bk_en, bk_we, bk_done;
    wire [16:0] bk_addr;
    wire [7:0]  bk_wdata, bk_rdata;
    wire        m_stalled;
    gba_TrxGba gba (
        .clock(gba_clk), .reset(m_rst),
        .io_run(~halt_s[1]),
        .io_audioClock(aud_clk), .io_paceOff(1'b0), .io_paceTick(), .io_lagMax(lag_max),
        .io_cartConfig_hasGyro(1'b0), .io_cartConfig_hasAccel(1'b0), .io_cartConfig_hasRtc(g_has_rtc), .io_cartConfig_hasRumble(1'b0),
        .io_cartConfig_hasGpio(g_has_gpio), .io_cartConfig_backupAutodetect(g_bk_auto), .io_cartConfig_backupSize(g_bk_size),
        .io_cartConfig_backupType(g_bk_type), .io_cartConfig_enabled(1'b1),
        .io_romSize(g_rom_last), .io_saveDetect(g_bk_detect), .io_saveFound(save_found),
        .io_keypad_l(k_l), .io_keypad_r(k_r), .io_keypad_down(k_down), .io_keypad_up(k_up), .io_keypad_left(k_left),
        .io_keypad_right(k_right), .io_keypad_start(k_start), .io_keypad_select(k_sel), .io_keypad_b(k_b), .io_keypad_a(k_a),
        .io_ppu_pixel(px), .io_ppu_valid(px_valid), .io_ppu_hblank(ppu_hb), .io_ppu_vblank(ppu_vb),
        .io_audio_left(au_l), .io_audio_right(au_r), .io_audio_valid(au_valid),
        .io_biosRom_read(bios_rd), .io_biosRom_address(bios_a), .io_biosRom_data(bios_q),
        .io_ewram_address(ew_addr), .io_ewram_enable(ew_en), .io_ewram_write(ew_we), .io_ewram_dataRead(ew_rdata),
        .io_ewram_dataWrite(ew_wdata), .io_ewram_writeStrobe(ew_strb), .io_ewram_done(ew_done),
        .io_rom_ready(rom_ready), .io_rom_enable(rom_en), .io_rom_address(rom_addr), .io_rom_isWrite(), .io_rom_writeStrobe(),
        .io_rom_dataRead(rom_data), .io_rom_dataWrite(),
        .io_backup_address(bk_addr), .io_backup_enable(bk_en), .io_backup_write(bk_we), .io_backup_dataRead(bk_rdata),
        .io_backup_dataWrite(bk_wdata), .io_backup_writeStrobe(), .io_backup_done(bk_done),
        .io_rtcDataSelect(g_rtc_sel), .io_rtcDataIn(g_rtc_wr), .io_rtcDataOut(rtc_rd), .io_rtcDataWrite(rtc_we),
        .io_stalled(m_stalled), .io_enable(m_enable)
    );
    gba_bios bios (
        .clk(gba_clk), .rd(bios_rd), .addr(bios_a), .q(bios_q),
        .wclk(cpu_clk), .we(g_bios_we), .waddr(g_bios_addr), .wdata(g_bios_data)
    );
    // statistics for the app: save memory writes (the app saves when they move), clocks held for the outside memories
    reg bk_en_q = 1'b0;
    always @(posedge gba_clk) begin
        bk_en_q <= bk_en;
        if (bk_en && !bk_en_q && bk_we) save_writes <= save_writes + 32'd1;
        if (m_stalled) stalls <= stalls + 32'd1;
    end
    // ---------------------------------------------------------------- the outside memories: the DDR2 through the port c_*
    gba_mem mem (
        .clk(gba_clk), .mrst(m_rst),
        .rom_en(rom_en), .rom_addr(rom_addr), .rom_ready(rom_ready), .rom_data(rom_data), .rom_last(g_rom_last),
        .ew_en(ew_en), .ew_we(ew_we), .ew_addr(ew_addr), .ew_wdata(ew_wdata), .ew_strb(ew_strb), .ew_rdata(ew_rdata), .ew_done(ew_done),
        .bk_en(bk_en), .bk_we(bk_we), .bk_addr(bk_addr), .bk_wdata(bk_wdata), .bk_rdata(bk_rdata), .bk_done(bk_done),
        .rom_misses(rom_misses), .ew_misses(ew_misses),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .flush(g_flush_tgl), .busy(cache_busy),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_wdf_rdy(c_wdf_rdy), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );
    // ---------------------------------------------------------------- the picture: four RGB565 buffers in the DDR2 through the port e_*
    wire        v_dotst, v_hb, v_vb;
    wire [15:0] v_rgb;
    gba_video video (
        .clk(gba_clk), .rst(~gba_locked), .machine_rst(m_rst), .enable(m_enable),
        .valid(px_valid), .pixel(px), .hblank(ppu_hb), .vblank(ppu_vb), .blank(16'h0000),
        .dotst(v_dotst), .rgb565(v_rgb), .hb(v_hb), .vb(v_vb)
    );
    reg vb_q = 1'b1;
    always @(posedge gba_clk) if (v_dotst) begin
        vb_q <= v_vb;
        if (v_vb && !vb_q) frames <= frames + 32'd1;
    end
    // rows of 240 pixels back to back, as the host's layer reads them (w of app/desc.toml [video])
    gba_fbw #(.COLS(240), .LINES(160)) pixw (
        .sys_clk(gba_clk), .sys_rst(~gba_locked), .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb),
        .latest(fb_latest), .seq(fb_seq), .overruns(fb_over),
        .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );
    // ---------------------------------------------------------------- the sound: 16 bit at 48 kHz of machine time to the host's mclk
    // The filter (aud_clk, the machine's clocks) holds its output between `valid` pulses (about 350 machine clocks) and updates it two
    // clocks after one; the toggle crosses four of its clocks after the pulse, so the value mclk takes on the toggle is the new one and
    // stays for the rest of the period. In mclk the pairs go through the FIFO the host's frames take them from (rtl/gba_aufifo.v).
    reg  [3:0]  au_d = 4'd0;
    reg         au_tgl = 1'b0;
    always @(posedge aud_clk) begin
        au_d <= {au_d[2:0], au_valid};
        if (au_d[3]) au_tgl <= ~au_tgl;
    end
    (* ASYNC_REG = "TRUE" *) reg [2:0] au_s = 3'd0;
    always @(posedge mclk) au_s <= {au_s[1:0], au_tgl};
    wire [31:0] au_out;
    wire [7:0]  au_lvl;
    gba_aufifo #(.AW(7)) aufifo (
        .clk(mclk), .rst(mclk_rst), .push(au_s[2] ^ au_s[1]), .din({au_l, au_r}), .pop(audio_sample_en),
        .dout(au_out), .level(au_lvl), .underruns(au_under), .overruns(au_over)
    );
    assign au_level = au_lvl;
    wire signed [23:0] aud_l = {au_out[31:16], 8'd0};
    wire signed [23:0] aud_r = {au_out[15:0], 8'd0};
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
    // the window over JTAG (tools/trxdbg.sh trx <off>), read only; out with the host's debug master (NO_JTAG_DBG, set in core.toml defs)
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
