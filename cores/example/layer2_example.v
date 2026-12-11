// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
//
// The example core of TRX64U-MC-CoreExample: a test picture as an RGB565 frame buffer in the DDR2, which the host's pixel layer shows on HDMI
// and the host's A/V port scans out at 15 kHz (blocks/host/hdmi_out.v, av_rgb.v).
// What is the host's contract here: the port list of this module (blocks/contract/layer2_ports.txt, `tools/layer2_ports.py check example`),
// the register window cw_* at 0x101A0000, the e_* DDR2 port, the halt rule below, and the `[video]` rules of the frame buffer
// (docs/upstream/core-guide.md, "The frame buffer the host reads"). Everything else is the example's: the register block (rtl/example_regs.v),
// the frame writer (rtl/example_pixw.v), the raster and the picture (rtl/example_dots.v, rtl/example_video.v), the clock loads, the idle values below.
// What this file fixes: a 352 x 200 picture, which stands in five places that change together: example_pixw's COLS and LINES, example_regs' PIX_W and
// GEOM_LINES, example_video's W and H, app/desc.toml [video] w and h, and W and H of app/lib/example.cc. ID "EXMP", four buffers.
// tools/build_core.sh renames the module to `layer2`, the module the host top instantiates, and builds host and core flat as one bitstream
// (a large core). What the core does not use sits at the idle value of the host's decoupler: no drive, no IEC, no cartridge port, no sound.
// Network, USB and SD are the host's (the app uses them through the base); the way back to the host menu is the ICAP loader of the host top.
`timescale 1ns / 1ps
module layer2_example (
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

    // ---------------------------------------------------------------- the machine: raster, pattern, frame count
    // CTRL (0x0A0): b0 reset hold, b1 halt (Freeze), b3:2 the pattern (the menu's "Test picture", app/desc.toml)
    // The halt line is the host's rule: c64_halt_req carries the app's stop (blocks/host/top.v: c64_halt_req = machine_ctl[3] | (app_stop & app_pause)),
    // so never OR app_pause (a permission, 1 on the board the whole time) or app_stop into it: the machine would be held from power-on.
    wire [7:0]  ctrl;
    wire        halt = c64_halt_req | mc_halt_s[1] | machine_ctl[1] | ctrl[1];
    reg         halted_q = 1'b0;
    always @(posedge cpu_clk) halted_q <= halt;
    wire [15:0] rgb565;
    wire        hblank, vblank, dotst, video_rst;
    wire [31:0] frames;
    example_video video (
        .cpu_clk(cpu_clk), .hold(ctrl[0]), .halt(halted_q), .pattern(ctrl[3:2]), .mclk(mclk), .mclk_rst(mclk_rst),
        .rgb565(rgb565), .hblank(hblank), .vblank(vblank), .dotst(dotst), .video_rst(video_rst), .frames(frames)
    );
    assign c64_halted = halted_q;
    assign c64_leds = 5'd0;
    wire [7:0] status = {6'd0, halted_q, ctrl[0] | cpu_rst};

    // ---------------------------------------------------------------- the window the app reads (0x101A0000, app/gateware.toml)
    wire [31:0] fb_base, fb_stride;
    wire [7:0]  fb_latest, fb_seq;
    wire [15:0] fb_over;
    example_regs #(.ID(32'h504D5845), .GEOM_LINES(16'd200), .PIX_W(16'd352)) regs (     // ID "EXMP", byte 0 first
        .clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(cw_rdata), .ack(cw_ack), .irq(cw_irq),
        .build(usr_access), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ctrl(ctrl), .status(status), .info(frames),
        .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .fb_base(fb_base), .fb_stride(fb_stride)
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

    // ---------------------------------------------------------------- the picture: four RGB565 buffers in the DDR2 through the port e_*
    example_pixw #(.COLS(352), .LINES(200)) pixw (
        .sys_clk(mclk), .sys_rst(video_rst), .dotst(dotst), .rgb565(rgb565), .hblank(hblank), .vblank(vblank),
        .quiet(), .frame_tgl(), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over), .lines_out(), .e_acc(), .ui_dbg(),
        .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );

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
    example_clk_load ld_gclk (.clk(c64_gclk));
    example_clk_load ld_sid2 (.clk(sid2x_clk));
    example_clk_load ld_adc  (.clk(adc_bclk));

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
    assign audio_l = 24'sd0;
    assign audio_r = 24'sd0;
    assign c_addr = 27'd0;
    assign c_cmd = 3'd0;
    assign c_en = 1'b0;
    assign c_wdf_data = 128'd0;
    assign c_wdf_mask = 16'd0;
    assign c_wdf_wren = 1'b0;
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
    assign trx_j_rdata = 32'd0;
    assign trx_j_rvalid = 1'b1;         // the JTAG read of the TRX window completes at once (the decoupler's value)
    assign tx_view = 16'd0;
    assign win_cram_addr = 10'd0;
    assign win_cram_use = 1'b0;
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_use = 1'b0;
    assign win_port_wdata = 8'd0;
    assign win_port_we = 1'b0;

endmodule
