// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
//
// The picture checks below (colour bars, frame counter standing still while frozen) are the example's. A new core rewrites them for its own picture
// and its own registers; the host's side (clocks, halt line, register window, DDR2, the frame-buffer rules) is the part that stays.
//
// The layer2 bench of the example core (l2.sh): the core's board top, layer2_example.v, as it is, with the host's side as host/top.v
// gives it on the board. A bench of the machine under a top of its own never saw layer2: a halt line that holds the machine from power-on, a frame
// writer whose rows are not the host's rows, both pass such a bench and show black or noise on the board. This one sees them.
//
// What stands in for the host:
//   - the clocks cpu_clk 100 MHz, ui_clk 75 MHz, sys_clk 31.5 MHz, mclk 12.288 MHz; the core's own clock, if it makes one, from unisim.v;
//   - the lines top.v computes from the core's own outputs, again before every evaluation: app_pause = gate_frz & !machine_ctl[4]
//     (host/top.v:1289), c64_halt_req = machine_ctl[3] | (app_stop & app_pause) (top.v:1293); app_stop = app_s2[1] & !dbg_own
//     (top.v:1292) is the app's C64_STOP (Freeze), driven by this bench; machine_ctl = 0 as after power-on (top.v:412, only JTAG writes it);
//   - the register window cw_*: one access at a time, request for one cpu_clk, data with cw_ack, through the host's two register stages: one on
//     the request (top.v:533-549, cw_*_r) and one on the ack and the data (top.v:1609-1619, cw_ack_q, cw_rdata_q);
//   - the debug master (jtag_dbg.v) and the host's selection of the core's debug window (top.v dbg_trx_sel, dbg_is_trx): trxdbg's `trx <off>`;
//   - the DDR2 behind mig_arb: c_* reads come back 22..52 ui_clk later in order, writes take their byte mask; e_* is busy one clock in eight;
//   - the app: it writes the descriptor's fb_base and fb_stride to the registers as the app's video init does (MultiCore coreapp/src/video.cc), after
//     checking that the registers' reset values are the same, then polls FRAME_SEQ and FB_LATEST as its flip does.
//
//   tb_l2 [--frames N]
//
// Checks: the machine runs (STATUS b1 "held" 0), N frames counted (machine.frames), a frame published (video.fb_latest b7, video.frame_seq moves,
// e_* writes); the frames lie where the host's layer reads them: buffer b at FB_BASE + b * FB_STRIDE, rows of w * 2 bytes back to back (the
// host's PX_STRIDE = [video] w x bytes per pixel, rows 16-byte aligned), so no e_* write lands outside w * h * 2 bytes of a buffer and the
// newest buffer is written whole, and the example's picture (colour bars) is where the host's rows put it; the test picture follows PICTURE (the
// menu's reg_bind register); the raster on pix_x / pix_y is 504 x 312 and 501 x 263 with VMODE b0 (the 60 Hz the A/V port counts); the init hook's
// hold (CTRL b0) holds the machine (STATUS b0 1, frames stand) and the release hook's clear lets it run; JTAG reads the window as the app does, alone
// and while the app reads it; then Freeze: the app's stop (app_stop) holds the machine (STATUS b1 1, frames stand still) and its release lets it run on.
// Exit: 0 pass, 1 fail, 2 error.
#include "l2top.h"        // l2.sh: the Verilated top (VTOP), FB_W and FB_H of app/desc.toml [video]
#include "verilated.h"
#include "regs.h"          // l2.sh: R_<BLOCK>_<PROPERTY>, the register offsets of the core's app/gateware.toml
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <unordered_map>
#include <vector>

static VTOP *t;

// ---------------------------------------------------------------- the DDR2: 64 KiB pages on demand, byte addresses
struct Ddr {
    std::unordered_map<uint32_t, std::vector<uint8_t>> pages;
    uint8_t &at(uint32_t a)
    {
        auto &p = pages[a >> 16];
        if (p.empty()) p.assign(65536, 0);
        return p[a & 0xFFFF];
    }
} ddr;

// ---------------------------------------------------------------- the host's side
static uint8_t machine_ctl = 0;     // top.v:412, power-on value
static bool app_stop = false;       // top.v:1292: app_s2[1] & !dbg_own, the app's C64_STOP (Freeze)

static void host_lines()
{
    const bool app_pause = t->gate_frz && !(machine_ctl >> 4 & 1);                     // top.v:1289
    t->app_pause = app_pause;
    t->app_stop = app_stop;
    t->machine_ctl = machine_ctl;
    t->c64_halt_req = (machine_ctl >> 3 & 1) | (app_stop && app_pause);                // top.v:1293
}
static void eval()
{
    host_lines();
    t->eval();
    host_lines();       // gate_frz is the core's output: once more with its new value
    t->eval();
}

// the DDR2 model, run before every rising edge of ui_clk
struct Rd { uint32_t byte; uint64_t due; };
static std::deque<Rd> rq;
static uint64_t ui_cycle = 0, e_writes = 0, c_reads = 0, c_writes = 0;
// the frame buffers as the host's layer reads them; fb_stride 0 until the bench has read the registers
static uint32_t fb_base = 0, fb_stride = 0;
static uint64_t e_outside = 0;                       // e_* writes outside the w * h * 2 bytes of every buffer
static std::vector<uint8_t> fb_seen[4];              // per buffer: the 16-byte words of its w * h * 2 bytes written
static uint32_t lcg = 1;
static void ddr_pre_edge()
{
    t->c_rd_valid = 0;
    if (!rq.empty() && rq.front().due <= ui_cycle) {
        for (int i = 0; i < 4; i++) {
            uint32_t w = 0;
            for (int j = 0; j < 4; j++) w |= (uint32_t)ddr.at(rq.front().byte + i * 4 + j) << (8 * j);
            t->c_rd_data[i] = w;
        }
        t->c_rd_valid = 1;
        rq.pop_front();
    }
    t->c_rdy = 1;                   // mig_arb: c_rdy = ok && c_en, the cartridge port first (host/ddr2_port.v)
    t->c_wdf_rdy = 1;
    lcg = lcg * 1103515245u + 12345u;
    t->e_rdy = ((lcg >> 16) % 8) != 0;
    if (t->e_en && t->e_rdy && t->e_cmd == 0) {
        const uint32_t a = t->e_addr * 2u;           // e_addr counts 16-bit units
        for (int j = 0; j < 16; j++)
            if (!(t->e_wdf_mask >> j & 1)) ddr.at(a + j) = (t->e_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
        e_writes++;
        if (fb_stride) {
            const uint32_t off = a - fb_base, b = off / fb_stride, in = off % fb_stride;
            if (a >= fb_base && b < 4 && in < FB_W * FB_H * 2u) fb_seen[b][in / 16] = 1; else e_outside++;
        }
    }
    if (t->c_en && t->c_rdy) {
        const uint32_t a = t->c_addr * 2u;
        if (t->c_cmd == 1) {
            rq.push_back({ a, ui_cycle + 22 + (lcg >> 8) % 31 });
            c_reads++;
        } else {
            for (int j = 0; j < 16; j++)
                if (!(t->c_wdf_mask >> j & 1)) ddr.at(a + j) = (t->c_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
            c_writes++;
        }
    }
}

// the register window, run before every rising edge of cpu_clk: the app's master asks for one clock and waits from the next clock for the ack,
// which brings the data; top.v puts one register stage on the request (top.v:533-549, cw_*_r) and one on the ack and the data (top.v:1609-1619,
// cw_ack_q, cw_rdata_q), so the core sees the request a clock late and the master its ack a clock late. A core whose ack or data hold for one
// clock only where the master looks passes a bench without the stages and fails on the board; this one sees it.
enum { B_IDLE, B_ISSUE, B_WAIT, B_DONE };
static int bus = B_IDLE, bus_we = 0, bus_wait = 0;
static uint32_t bus_addr = 0;
static uint8_t bus_wdata = 0, bus_rdata = 0;
static bool rq_re = false, rq_we = false;           // the request register's input: the master's request this clock
static uint32_t rq_addr = 0;
static uint8_t rq_wdata = 0;
static bool ack_q = false;                          // cw_ack_q, cw_rdata_q
static uint8_t rdata_q = 0;
static void cpu_pre_edge()
{
    if (bus == B_WAIT) {
        if (ack_q) { bus_rdata = rdata_q; bus = B_DONE; }
        else if (++bus_wait > 64) { fprintf(stderr, "tb_l2: no cw_ack for 0x%03X\n", bus_addr); exit(2); }
    }
    ack_q = t->cw_ack; rdata_q = t->cw_rdata;
    t->cw_we = rq_we; t->cw_re = rq_re; t->cw_addr = rq_addr; t->cw_wdata = rq_wdata;
    rq_we = rq_re = false;
    if (bus == B_ISSUE) {
        rq_we = bus_we; rq_re = !bus_we; rq_addr = bus_addr; rq_wdata = bus_wdata;
        bus = B_WAIT; bus_wait = 0;
    }
}

// the debug master (host/jtag_dbg.v and the selection in top.v: dbg_trx_sel = the addresses 0x101000-0x101FFF, dbg_is_trx registered at
// the edge of re or we), run before every rising edge of sys_clk: re or we for one clock; the master takes the read data at the first edge, from
// the edge of `re` on, at which the host's registered selection and the core's trx_j_rvalid are both high
enum { J_IDLE, J_ISSUE, J_WAIT, J_DONE };
static int jt = J_IDLE;
static bool jt_we = false, jt_pending = false, jt_is_trx = false;
static uint32_t jt_addr = 0, jt_wdata = 0, jt_rdata = 0;
static void sys_pre_edge()
{
    t->dbg_re = 0; t->dbg_we = 0;
    if (jt == J_ISSUE) {
        t->dbg_addr = jt_addr; t->dbg_wdata = jt_wdata; t->dbg_re = !jt_we; t->dbg_we = jt_we;
        jt_pending = !jt_we;
        jt = jt_we ? J_DONE : J_WAIT;
    }
    t->dbg_trx_sel = (t->dbg_addr >> 12) == 0x101;
    eval();
    if (jt_pending && jt_is_trx && t->trx_j_rvalid) { jt_rdata = t->trx_j_rdata; jt_pending = false; jt = J_DONE; }
    if (t->dbg_re || t->dbg_we) jt_is_trx = t->dbg_trx_sel;
}

// the raster on pix_x / pix_y (layer2's host wiring), sampled at every rising edge of sys_clk while `ras_on`: the largest values seen
static bool ras_on = false;
static uint32_t ras_x = 0, ras_y = 0;

// ---------------------------------------------------------------- time: picoseconds, the next edge of each clock
static uint64_t now = 0;
static const uint64_t H_CPU = 5000, H_UI = 6667, H_SYS = 15859, H_MCLK = 40687;
static uint64_t n_cpu = H_CPU, n_ui = H_UI, n_sys = H_SYS, n_mclk = H_MCLK;
static void step()
{
    uint64_t tn = n_cpu;
    if (n_ui < tn) tn = n_ui;
    if (n_sys < tn) tn = n_sys;
    if (n_mclk < tn) tn = n_mclk;
    if (n_ui == tn && !t->ui_clk) ddr_pre_edge();
    if (n_cpu == tn && !t->cpu_clk) cpu_pre_edge();
    if (n_sys == tn && !t->sys_clk) sys_pre_edge();
    if (n_cpu == tn) { t->cpu_clk = !t->cpu_clk; n_cpu += H_CPU; }
    if (n_ui == tn) { t->ui_clk = !t->ui_clk; n_ui += H_UI; if (t->ui_clk) ui_cycle++; }
    const bool sys_rise = n_sys == tn && !t->sys_clk;
    if (n_sys == tn) { t->sys_clk = !t->sys_clk; n_sys += H_SYS; }
    if (n_mclk == tn) { t->mclk = !t->mclk; n_mclk += H_MCLK; }
    now = tn;
    eval();
    if (sys_rise && ras_on) {
        if (t->pix_x > ras_x) ras_x = t->pix_x;
        if (t->pix_y > ras_y) ras_y = t->pix_y;
    }
}
static void run_us(uint64_t us) { const uint64_t end = now + us * 1000000ull; while (now < end) step(); }

static uint8_t access(uint32_t addr, bool we, uint8_t v)
{
    bus = B_ISSUE; bus_we = we; bus_addr = addr; bus_wdata = v;
    while (bus != B_DONE) step();
    bus = B_IDLE;
    return bus_rdata;
}
static uint8_t rd8(uint32_t a) { return access(a, false, 0); }
static void wr8(uint32_t a, uint8_t v) { access(a, true, v); }
static uint32_t rd32(uint32_t a) { uint32_t v = 0; for (int i = 3; i >= 0; i--) v = v << 8 | rd8(a + i); return v; }
static void wr32(uint32_t a, uint32_t v) { for (int i = 0; i < 4; i++) wr8(a + i, (uint8_t)(v >> (8 * i))); }
// trxdbg's `trx <off>` (MultiCore tools/trxdbg.py _trx_page): the page to 0x101400, then the word at 0x101000 + (off & 0xFFF) / 4
static void jt_start(uint32_t addr, bool we, uint32_t v) { jt = J_ISSUE; jt_addr = addr; jt_we = we; jt_wdata = v; }
static uint32_t jt_wait()
{
    for (uint64_t end = now + 100000000ull; jt != J_DONE; step())
        if (now > end) { fprintf(stderr, "tb_l2: the JTAG read of 0x%06X got no trx_j_rvalid\n", jt_addr); exit(2); }
    jt = J_IDLE;
    return jt_rdata;
}
static uint32_t jt_read(uint32_t off)
{
    jt_start(0x101400, true, off >> 12 & 0xF); jt_wait();
    jt_start(0x101000 + ((off & 0xFFF) >> 2), false, 0);
    return jt_wait();
}
// the largest pix_x and pix_y over `ms` milliseconds, after one frame to settle
static void raster(uint32_t &x, uint32_t &y, uint64_t ms)
{
    run_us(21000);
    ras_x = ras_y = 0; ras_on = true;
    run_us(ms * 1000);
    ras_on = false;
    x = ras_x; y = ras_y;
}

static int fails = 0;
static void check(bool ok, const char *what)
{
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) fails++;
}

// a pixel of buffer b, row y, column x, as the host's layer reads it: PX_STRIDE = w x 2 bytes from row to row
static uint16_t host_pixel(uint32_t b, uint32_t y, uint32_t x)
{
    const uint32_t a = fb_base + b * fb_stride + y * (FB_W * 2u) + x * 2u;
    return (uint16_t)(ddr.at(a) | ddr.at(a + 1) << 8);
}

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    int frames_wanted = 3;
    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "--frames") && i + 1 < argc) frames_wanted = atoi(argv[++i]);

    t = new VTOP;
    // power-on: every reset of the host for 2 us, ddr_calib high (the DDR2 calibrated)
    t->cpu_rst = 1; t->ui_rst = 1; t->sys_rst = 1; t->mclk_rst = 1; t->ddr_calib = 1;
    eval();
    run_us(2);
    t->cpu_rst = 0; t->ui_rst = 0; t->sys_rst = 0; t->mclk_rst = 0;
    run_us(20);
    const uint32_t id = rd32(R_IDENT_ID);
    printf("ident 0x%08X\n", id);
    check((FB_W * 2u) % 16 == 0, "the host's row stride (w x 2 bytes of app/desc.toml [video]) is a multiple of 16 (pix_layer.v PX_STRIDE)");

    // the app's video init (MultiCore coreapp/src/video.cc:300-305): the descriptor's fb_base and fb_stride (DESC_FB_*, from app/desc.toml [video] and the
    // reset states of app/gateware.toml) are written to the registers; the registers' reset values in the RTL must be the same numbers
    const uint32_t reset_base = rd32(R_VIDEO_FB_BASE), reset_stride = rd32(R_VIDEO_FB_STRIDE);
    printf("reset FB_BASE 0x%08X FB_STRIDE 0x%08X; descriptor 0x%08X 0x%08X\n", reset_base, reset_stride, DESC_FB_BASE, DESC_FB_STRIDE);
    check(reset_base == DESC_FB_BASE && reset_stride == DESC_FB_STRIDE, "the registers' reset values are the descriptor's fb_base and fb_stride (RTL and TOML agree)");
    fb_base = DESC_FB_BASE;
    fb_stride = DESC_FB_STRIDE;
    wr32(R_VIDEO_FB_BASE, fb_base);
    wr32(R_VIDEO_FB_STRIDE, fb_stride);
    for (auto &s : fb_seen) s.assign(FB_W * FB_H * 2 / 16, 0);
    const uint8_t seq0 = rd8(R_VIDEO_FRAME_SEQ);

    run_us(200);
    check(!(rd8(R_MACHINE_STATUS) & 2), "the machine runs (STATUS b1 held = 0)");

    // N frames, at most 25 ms each (the example's raster makes one in 20.3 ms)
    const uint32_t f0 = rd32(R_MACHINE_FRAMES);
    uint32_t f = f0;
    for (int ms = 0; ms < 25 * (frames_wanted + 1) && f - f0 < (uint32_t)frames_wanted; ms++) { run_us(1000); f = rd32(R_MACHINE_FRAMES); }
    printf("frames %u, e_ writes %llu, c_ reads %llu, c_ writes %llu\n", f - f0, (unsigned long long)e_writes,
           (unsigned long long)c_reads, (unsigned long long)c_writes);
    check(f - f0 >= (uint32_t)frames_wanted, "the machine counts frames (machine.frames)");
    run_us(25000);      // the last frame's lines are on their way to the DDR2 after the count
    const uint8_t latest = rd8(R_VIDEO_FB_LATEST);
    check((latest & 0x80) && e_writes > 0, "a frame is published to the frame buffers (video.fb_latest b7, e_ writes)");
    check(rd8(R_VIDEO_FRAME_SEQ) != seq0, "video.frame_seq moved (the app's flip sees a new frame)");
    size_t whole = 0;
    for (uint8_t s : fb_seen[latest & 3]) whole += s;
    printf("frame buffers at 0x%08X, 0x%X apart; buffer %u: %zu of %zu words of %u x %u written; %llu e_ writes outside\n", fb_base,
           fb_stride, latest & 3, whole, fb_seen[0].size(), FB_W, FB_H, (unsigned long long)e_outside);
    check(e_outside == 0 && whole == fb_seen[0].size(), "the frames lie where the host's layer reads them (rows of w * 2 bytes)");

    // the example's picture (pattern 0, colour bars of w / 8 pixels, white first, yellow second) read with the host's stride
    const uint32_t bar = FB_W / 8;
    bool bars = true;
    const uint32_t rows[] = { 0, 1, 2, FB_H / 2, FB_H - 41 };
    for (uint32_t y : rows)
        bars = bars && host_pixel(latest & 3, y, 0) == 0xFFFF && host_pixel(latest & 3, y, bar - 1) == 0xFFFF &&
               host_pixel(latest & 3, y, bar) == 0xFFE0 && host_pixel(latest & 3, y, 2 * bar) == 0x07FF;
    check(bars, "the colour bars stand in every row read with the host's stride (white, yellow, cyan)");

    // the test picture follows PICTURE b1:0 (the menu's "Test picture", a reg_bind register: app/desc.toml): the grid has no colour bars
    wr8(R_MACHINE_PICTURE, 1);
    run_us(65000);
    const uint8_t lg = rd8(R_VIDEO_FB_LATEST) & 3;
    check(host_pixel(lg, 1, bar) != 0xFFE0 && host_pixel(lg, 1, 2 * bar) != 0x07FF, "PICTURE = 1: the picture is the grid, the colour bars are gone");
    wr8(R_MACHINE_PICTURE, 0);

    // the raster the A/V port counts (av_rgb.v s60: fewer than 288 lines = 60 Hz): 504 x 312 dots of 4 sys_clk, and 501 x 263 with VMODE b0
    // (the app's "Video system" NTSC or PAL-60: app/lib/example.cc); the System Mode itself is the base's (picture_set_system), no vmode_sys here
    uint32_t rx = 0, ry = 0;
    raster(rx, ry, 45);
    printf("raster: %u x %u dots of 4 sys_clk (%.2f Hz)\n", rx + 1, ry + 1, 1e12 / ((rx + 1) * (ry + 1) * 4.0 * 2 * H_SYS));
    check(rx == 503 && ry == 311, "VMODE 0: the raster is 504 x 312 (50 Hz)");
    wr8(R_MACHINE_VMODE, 1);
    raster(rx, ry, 40);
    printf("raster: %u x %u dots of 4 sys_clk (%.2f Hz)\n", rx + 1, ry + 1, 1e12 / ((rx + 1) * (ry + 1) * 4.0 * 2 * H_SYS));
    check(rx == 500 && ry == 262, "VMODE b0 = 1: the raster is 501 x 263 (60 Hz; the A/V port runs 60 Hz below 288 lines)");
    wr8(R_MACHINE_VMODE, 0);
    raster(rx, ry, 45);
    check(rx == 503 && ry == 311, "VMODE back to 0: the raster is 504 x 312 again");

    // the core hooks: init sets CTRL b0 (the hold), release clears it (app/lib/example.cc; the base's Reset and Restart Core are these two calls)
    wr8(R_MACHINE_CTRL, rd8(R_MACHINE_CTRL) | 1);
    run_us(20);
    const uint32_t fh = rd32(R_MACHINE_FRAMES);
    run_us(50000);
    check((rd8(R_MACHINE_STATUS) & 1) && rd32(R_MACHINE_FRAMES) == fh, "init's hold (CTRL b0): the machine is in reset (STATUS b0 = 1), no frame");
    wr8(R_MACHINE_CTRL, rd8(R_MACHINE_CTRL) & ~1);
    run_us(50000);
    check(!(rd8(R_MACHINE_STATUS) & 1) && rd32(R_MACHINE_FRAMES) != fh, "release (CTRL b0 = 0): the machine runs again");

    // the window over JTAG (rtl/example_jrd.v): the words the app reads, one after the other (a word answered before its read is the last one's),
    // and while the app reads the window itself (the port shared, the JTAG reads' acks not the app's)
    const uint32_t j_id = jt_read(R_IDENT_ID), j_fb = jt_read(R_VIDEO_FB_BASE);
    printf("JTAG: ident 0x%08X, fb_base 0x%08X\n", j_id, j_fb);
    check(j_id == id && j_fb == fb_base, "JTAG reads the window as the app does (trxdbg trx: ident, video.fb_base)");
    bool app_ok = true;
    uint32_t j_par = 0;
    int rounds = 0;
    for (int k = 0; k < 8; k++) {
        jt_start(0x101000 + ((R_IDENT_ID & 0xFFF) >> 2), false, 0);
        for (int i = 0; jt != J_DONE && i < 64; i++, rounds++) app_ok &= rd32(R_VIDEO_FB_BASE) == fb_base;
        j_par = jt_wait();
        if (j_par != id) break;
    }
    printf("JTAG beside the app: %d app reads of video.fb_base, last JTAG word 0x%08X\n", rounds, j_par);
    check(app_ok && j_par == id && rounds > 8, "JTAG and the app read the window at the same time, each its own word");

    // Freeze: the app's stop holds the machine, its release lets it run on
    app_stop = true;
    run_us(20);
    check(rd8(R_MACHINE_STATUS) & 2, "Freeze: the app's stop holds the machine (STATUS b1 = 1)");
    const uint32_t fz = rd32(R_MACHINE_FRAMES);
    run_us(50000);
    check(rd32(R_MACHINE_FRAMES) == fz, "Freeze: no frame while held");
    app_stop = false;
    run_us(50000);
    check(!(rd8(R_MACHINE_STATUS) & 2) && rd32(R_MACHINE_FRAMES) != fz, "Freeze released: the machine runs on");

    printf("%s\n", fails ? "FAIL" : "PASS");
    t->final();
    delete t;
    return fails ? 1 : 0;
}
