// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
//
// The layer2 bench of the example core (l2.sh): the core's board top, layer2_example.v, as it is, with the host's side as blocks/host/top.v
// gives it on the board. A bench of the machine under a top of its own never saw layer2: a halt line that holds the machine from power-on, a frame
// writer whose rows are not the host's rows, both pass such a bench and show black or noise on the board. This one sees them.
//
// What stands in for the host:
//   - the clocks cpu_clk 100 MHz, ui_clk 75 MHz, sys_clk 31.5 MHz, mclk 12.288 MHz; the core's own clock, if it makes one, from unisim.v;
//   - the lines top.v computes from the core's own outputs, again before every evaluation: app_pause = gate_frz & !machine_ctl[4]
//     (blocks/host/top.v:1289), c64_halt_req = machine_ctl[3] | (app_stop & app_pause) (top.v:1293); app_stop = app_s2[1] & !dbg_own
//     (top.v:1292) is the app's C64_STOP (Freeze), driven by this bench; machine_ctl = 0 as after power-on (top.v:412, only JTAG writes it);
//   - the register window cw_*: one access at a time, request for one cpu_clk, data with cw_ack (top.v:536-549, 1608-1620);
//   - the DDR2 behind mig_arb: c_* reads come back 22..52 ui_clk later in order, writes take their byte mask; e_* is busy one clock in eight;
//   - the app: it writes the descriptor's fb_base and fb_stride to the registers as the app's video init does (MultiCore coreapp/src/video.cc), after
//     checking that the registers' reset values are the same, then polls FRAME_SEQ and FB_LATEST as its flip does.
//
//   tb_l2 [--frames N]
//
// Checks: the machine runs (STATUS b1 "held" 0), N frames counted (machine.frames), a frame published (video.fb_latest b7, video.frame_seq moves,
// e_* writes); the frames lie where the host's layer reads them: buffer b at FB_BASE + b * FB_STRIDE, rows of w * 2 bytes back to back (the
// host's PX_STRIDE = [video] w x bytes per pixel, rows 16-byte aligned), so no e_* write lands outside w * h * 2 bytes of a buffer and the
// newest buffer is written whole, and the example's picture (colour bars) is where the host's rows put it; then Freeze: the app's stop (app_stop)
// holds the machine (STATUS b1 1, frames stand still) and its release lets it run on.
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
    t->c_rdy = 1;                   // mig_arb: c_rdy = ok && c_en, the cartridge port first (blocks/host/ddr2_port.v)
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

// the register window, run before every rising edge of cpu_clk: one access, request for one clock, data with the ack
enum { B_IDLE, B_ISSUE, B_WAIT, B_DONE };
static int bus = B_IDLE, bus_we = 0, bus_wait = 0;
static uint32_t bus_addr = 0;
static uint8_t bus_wdata = 0, bus_rdata = 0;
static void cpu_pre_edge()
{
    t->cw_we = 0;
    t->cw_re = 0;
    if (bus == B_ISSUE) {
        t->cw_we = bus_we; t->cw_re = !bus_we; t->cw_addr = bus_addr; t->cw_wdata = bus_wdata;
        bus = B_WAIT; bus_wait = 0;
    } else if (bus == B_WAIT) {
        if (t->cw_ack) { bus_rdata = t->cw_rdata; bus = B_DONE; }
        else if (++bus_wait > 64) { fprintf(stderr, "tb_l2: no cw_ack for 0x%03X\n", bus_addr); exit(2); }
    }
}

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
    if (n_cpu == tn) { t->cpu_clk = !t->cpu_clk; n_cpu += H_CPU; }
    if (n_ui == tn) { t->ui_clk = !t->ui_clk; n_ui += H_UI; if (t->ui_clk) ui_cycle++; }
    if (n_sys == tn) { t->sys_clk = !t->sys_clk; n_sys += H_SYS; }
    if (n_mclk == tn) { t->mclk = !t->mclk; n_mclk += H_MCLK; }
    now = tn;
    eval();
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
    printf("ident 0x%08X\n", rd32(R_IDENT_ID));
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
