// SPDX-License-Identifier: CERN-OHL-S-2.0
// Bench top of the Game Boy Advance core: the board's path as layer2_gba.v wires it, on one machine clock and ui_clk. The machine
// (rtl/gamebub_gba.sv), its BIOS RAM (rtl/gba_bios.v), the outside memories through rtl/gba_mem.v against tb_gba.cpp's DDR2 model
// (port c_*), the picture through rtl/gba_video.v and rtl/gba_fbw.v into frame buffers in that model (port e_*), the buttons
// through rtl/gba_pad.v, the sound from the machine's filter chain on its own clock as rtl/gba_clk.v's BUFGCE gives it (the clocks after
// the machine advanced). `clock` is the raw clock; TrxGba's pacing grants the machine its clocks (spec G13). Written for this core.
// With GBA_AUD_RAW_TEST defined (a control of run.sh pace): the filter on the raw clock, as before the pacing.
// With IDEAL defined (G4, spec docs/specs/gba.md): no gba_mem; tb_gba.cpp answers every ROM, EWRAM and save access from its DDR2 array
// in the clock it is asked (the i_* ports), with a cache hit's timing: ROM data in the next clock, EWRAM and save done two clocks after
// the request shows. The c_ port stays idle.
module sim_gba (
`ifdef IDEAL
    output reg  [23:0] i_rom_q = 24'd0,  // the ROM halfword asked in the clock before
    input  wire [15:0] i_rom_data,
    output reg         i_es = 1'b0,      // an EWRAM access in its second clock: tb_gba.cpp writes it or gives i_ew_rdata before the edge
    output reg  [16:0] i_ea = 17'd0,
    output reg         i_ewe = 1'b0,
    output reg  [15:0] i_ewd = 16'd0,
    output reg  [1:0]  i_est = 2'd0,
    input  wire [15:0] i_ew_rdata,
    output reg         i_bs = 1'b0,      // a save access in its second clock, likewise
    output reg  [16:0] i_ba = 17'd0,
    output reg         i_bwe = 1'b0,
    output reg  [7:0]  i_bwd = 8'd0,
    input  wire [7:0]  i_bk_rdata,
`endif
    input  wire        clock,
    input  wire        reset,
    input  wire        run,
    input  wire        pace_off,         // TrxGba paceOff: the bench's control of the pacing
    output wire        pace_tick,
    output wire [13:0] lag_max,
    input  wire        has_rtc,
    input  wire        bk_auto,
    input  wire        bk_size,
    input  wire [1:0]  bk_type,
    input  wire        bk_detect,
    output wire [7:0]  save_found,
    input  wire [24:0] rom_last,
    input  wire [9:0]  app_pad,          // gba_pad's sources: the app's pad register, joysticks, keys
    input  wire [4:0]  joy1,
    input  wire [4:0]  joy2,
    input  wire [63:0] keys,
    input  wire        bios_we,          // the app's write port of the BIOS RAM (cpu_clk on the board)
    input  wire [13:0] bios_waddr,
    input  wire [7:0]  bios_wdata,
    input  wire        rtc_sel,
    input  wire [31:0] rtc_wr,
    input  wire        rtc_we,
    output wire [31:0] rtc_rd,
    output wire [15:0] au_l,
    output wire [15:0] au_r,
    output wire        au_valid,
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
    output wire [31:0] rom_misses,
    output wire [31:0] ew_misses,
    output wire [26:0] e_addr,
    output wire        e_en,
    input  wire        e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire [7:0]  fb_latest,
    output wire [15:0] fb_over,
    output wire        ppu_vblank,
    output wire        bk_write,         // a write to the save memory this clock
    output wire        stalled,
    output wire        enable
);
    wire m_rst = reset | ~run;
    // the filter's clock: rtl/gba_clk.v's BUFGCE passes the edge after a clock with aud_ce high, aud_ce the machine's enable a clock later
    reg  aud_ce = 1'b0, aud_ce_l = 1'b0;
    always @(posedge clock) aud_ce <= enable;
    always @(negedge clock) aud_ce_l <= aud_ce;
`ifdef GBA_AUD_RAW_TEST
    wire aud_clk = clock;
`else
    wire aud_clk = clock & aud_ce_l;
`endif
    wire k_a, k_b, k_sel, k_start, k_up, k_down, k_left, k_right, k_l, k_r;
    gba_pad pad (
        .clk(clock), .joy1(joy1), .joy2(joy2), .keys(keys), .app(app_pad),
        .a(k_a), .b(k_b), .select(k_sel), .start(k_start), .up(k_up), .down(k_down), .left(k_left), .right(k_right), .l(k_l), .r(k_r)
    );
    wire [14:0] px;
    wire        px_valid, ppu_hb;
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
    gba_TrxGba gba (
        .clock(clock), .reset(m_rst),
        .io_run(1'b1),
        .io_audioClock(aud_clk), .io_paceOff(pace_off), .io_paceTick(pace_tick), .io_lagMax(lag_max),
        .io_cartConfig_hasGyro(1'b0), .io_cartConfig_hasAccel(1'b0), .io_cartConfig_hasRtc(has_rtc), .io_cartConfig_hasRumble(1'b0),
        .io_cartConfig_hasGpio(has_rtc), .io_cartConfig_backupAutodetect(bk_auto), .io_cartConfig_backupSize(bk_size),
        .io_cartConfig_backupType(bk_type), .io_cartConfig_enabled(1'b1),
        .io_romSize(rom_last), .io_saveDetect(bk_detect), .io_saveFound(save_found),
        .io_keypad_l(k_l), .io_keypad_r(k_r), .io_keypad_down(k_down), .io_keypad_up(k_up), .io_keypad_left(k_left),
        .io_keypad_right(k_right), .io_keypad_start(k_start), .io_keypad_select(k_sel), .io_keypad_b(k_b), .io_keypad_a(k_a),
        .io_ppu_pixel(px), .io_ppu_valid(px_valid), .io_ppu_hblank(ppu_hb), .io_ppu_vblank(ppu_vblank),
        .io_audio_left(au_l), .io_audio_right(au_r), .io_audio_valid(au_valid),
        .io_biosRom_read(bios_rd), .io_biosRom_address(bios_a), .io_biosRom_data(bios_q),
        .io_ewram_address(ew_addr), .io_ewram_enable(ew_en), .io_ewram_write(ew_we), .io_ewram_dataRead(ew_rdata),
        .io_ewram_dataWrite(ew_wdata), .io_ewram_writeStrobe(ew_strb), .io_ewram_done(ew_done),
        .io_rom_ready(rom_ready), .io_rom_enable(rom_en), .io_rom_address(rom_addr), .io_rom_isWrite(), .io_rom_writeStrobe(),
        .io_rom_dataRead(rom_data), .io_rom_dataWrite(),
        .io_backup_address(bk_addr), .io_backup_enable(bk_en), .io_backup_write(bk_we), .io_backup_dataRead(bk_rdata),
        .io_backup_dataWrite(bk_wdata), .io_backup_writeStrobe(), .io_backup_done(bk_done),
        .io_rtcDataSelect(rtc_sel), .io_rtcDataIn(rtc_wr), .io_rtcDataOut(rtc_rd), .io_rtcDataWrite(rtc_we),
        .io_stalled(stalled), .io_enable(enable)
    );
    gba_bios bios (
        .clk(clock), .rd(bios_rd), .addr(bios_a), .q(bios_q),
        .wclk(clock), .we(bios_we), .waddr(bios_waddr), .wdata(bios_wdata)
    );
    reg bk_en_q = 1'b0;
    always @(posedge clock) bk_en_q <= bk_en;
    assign bk_write = bk_en && !bk_en_q && bk_we;
`ifdef IDEAL
    reg        ew_done_r = 1'b0, bk_done_r = 1'b0;
    reg [15:0] ew_rdata_r = 16'd0;
    reg [7:0]  bk_rdata_r = 8'hFF;
    assign rom_ready = 1'b1;
    assign rom_data = i_rom_data;
    assign ew_done = ew_done_r; assign ew_rdata = ew_rdata_r;
    assign bk_done = bk_done_r; assign bk_rdata = bk_rdata_r;
    always @(posedge clock) begin
        if (rom_en) i_rom_q <= rom_addr;
        ew_done_r <= 1'b0; bk_done_r <= 1'b0;
        if (m_rst) begin i_es <= 1'b0; i_bs <= 1'b0; end
        else begin
            if (!i_es) begin
                if (ew_en && !ew_done_r) begin i_ea <= ew_addr; i_ewe <= ew_we; i_ewd <= ew_wdata; i_est <= ew_strb; i_es <= 1'b1; end
            end else begin ew_done_r <= 1'b1; if (!i_ewe) ew_rdata_r <= i_ew_rdata; i_es <= 1'b0; end
            if (!i_bs) begin
                if (bk_en && !bk_done_r) begin i_ba <= bk_addr; i_bwe <= bk_we; i_bwd <= bk_wdata; i_bs <= 1'b1; end
            end else begin bk_done_r <= 1'b1; if (!i_bwe) bk_rdata_r <= i_bk_rdata; i_bs <= 1'b0; end
        end
    end
    assign c_addr = 27'd0; assign c_cmd = 3'd0; assign c_en = 1'b0; assign c_wdf_data = 128'd0; assign c_wdf_mask = 16'hFFFF;
    assign c_wdf_wren = 1'b0; assign cache_busy = 1'b0; assign rom_misses = 32'd0; assign ew_misses = 32'd0;
`else
    gba_mem mem (
        .clk(clock), .mrst(m_rst),
        .rom_en(rom_en), .rom_addr(rom_addr), .rom_ready(rom_ready), .rom_data(rom_data), .rom_last(rom_last),
        .ew_en(ew_en), .ew_we(ew_we), .ew_addr(ew_addr), .ew_wdata(ew_wdata), .ew_strb(ew_strb), .ew_rdata(ew_rdata), .ew_done(ew_done),
        .bk_en(bk_en), .bk_we(bk_we), .bk_addr(bk_addr), .bk_wdata(bk_wdata), .bk_rdata(bk_rdata), .bk_done(bk_done),
        .rom_misses(rom_misses), .ew_misses(ew_misses),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .flush(1'b0), .busy(cache_busy),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_wdf_rdy(c_rdy), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );
`endif
    wire        v_dotst, v_hb, v_vb;
    wire [15:0] v_rgb;
    gba_video video (
        .clk(clock), .rst(reset), .machine_rst(m_rst), .enable(enable),
        .valid(px_valid), .pixel(px), .hblank(ppu_hb), .vblank(ppu_vblank), .blank(16'h0000),
        .dotst(v_dotst), .rgb565(v_rgb), .hb(v_hb), .vb(v_vb)
    );
    wire [2:0] e_cmd;
    wire       e_wdf_wren;
    gba_fbw #(.COLS(240), .LINES(160)) pixw (
        .sys_clk(clock), .sys_rst(reset), .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb),
        .latest(fb_latest), .seq(), .overruns(fb_over),
        .fb_base(32'h01C00000), .fb_stride(32'h00100000),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );
endmodule
