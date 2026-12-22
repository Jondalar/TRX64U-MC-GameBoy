// SPDX-License-Identifier: CERN-OHL-S-2.0
// The layer2 bench of both cores (cores/gameboy/sim/run.sh l2, cores/gba/sim/run.sh l2): the core's board top, layer2_gameboy.v or
// layer2_gba.v, as it is, with the host's side as host/top.v gives it on the board. The machine benches (tb_gb.cpp, tb_gba.cpp) build
// their own top around the machine and never saw layer2; there a halt line held both machines from power-on and the board showed black.
//
// What stands in for the host:
//   - the clocks cpu_clk 100 MHz, ui_clk 75 MHz, sys_clk 31.5 MHz, mclk 12.2887 MHz (top.v mmcm_ddr) with i2s_out's frame_en every 256
//     mclk (audio_sample_en, 48,003 Hz); the core's own clock from l2/unisim.v's MMCM model;
//   - the lines top.v computes from the core's own outputs, again before every evaluation: app_pause = gate_frz & !machine_ctl[4]
//     (top.v:1289), c64_halt_req = machine_ctl[3] | (app_stop & app_pause) (top.v:1293); machine_ctl = 0 as after power-on (top.v:412,
//     only JTAG writes it);
//   - the register window cw_*: one access at a time, request for one cpu_clk, data with cw_ack, a register stage on each side as
//     top.v has them (top.v:533-549, 1609-1617);
//   - the debug master (jtag_dbg.v) for the window over JTAG (rtl/trx_jrd.v, trxdbg's `trx`);
//   - the DDR2 behind mig_arb: c_* reads come back 22..52 ui_clk later in order, writes take their byte mask; e_* is busy one clock in
//     eight (as tb_gb.cpp's model);
//   - the app's load sequence (app/lib/gameboy.cc gb.load, app/lib/gba.cc gba.load): the image into the DDR2 (the app's ddr_write), the
//     registers in the app's order, the cache flush, the boot ROM or BIOS, then run.
//
//   tb_l2 --rom FILE [--boot FILE (gba: the BIOS, 16 KiB)] [--frames N]
//
// Checks: the machine runs (STATUS b1 "held" 0), N frames counted (machine.frames), a frame published to the frame buffers
// (video.fb_latest b7, e_* writes), on the Game Boy the PC moves; the frames lie where the host's layer reads them: buffer b at
// FB_BASE + b * FB_STRIDE (the core's registers), rows of w * 2 bytes back to back (MultiCore coreapp video.cc: PX_STRIDE =
// VideoDesc::stride_bytes(), w and h from app/desc.toml [video]), so no e_* write lands outside w * h * 2 bytes of a buffer and the newest
// buffer is written whole; then Freeze: the app's stop (app_stop) holds the machine (STATUS b1 1, frames stand still) and its release
// lets it run on.
// Exit: 0 pass, 1 fail, 2 error.
#include "l2top.h"        // l2.sh: the Verilated top (VTOP), the core (CORE_GB or CORE_GBA), FB_W and FB_H of app/desc.toml [video]
#include "verilated.h"
#include "regs.h"          // l2.sh: R_<BLOCK>_<PROPERTY>, the register offsets of the core's app/gateware.toml
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <unordered_map>
#include <vector>
#ifdef CORE_GB
#include "../../app/lib/gb_bootroms.h"
#endif

static VTOP *t;

static std::vector<uint8_t> load(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "tb_l2: cannot open %s\n", path); exit(2); }
    std::vector<uint8_t> v;
    uint8_t buf[65536];
    size_t n;
    while ((n = fread(buf, 1, sizeof buf, f)) > 0) v.insert(v.end(), buf, buf + n);
    fclose(f);
    return v;
}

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
static bool app_stop = false;       // top.v: app_s2[1] & !dbg_own, the app's C64_STOP (Freeze)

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
        const uint32_t a = t->e_addr * 2u;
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

// the register window, run before every rising edge of cpu_clk: the app's master asks for one clock and waits from the next clock for
// the ack, which brings the data; top.v puts one register stage on the request (top.v:533-549, cw_*_r) and one on the ack and data
// (top.v:1609-1617, cw_ack_q, cw_rdata_q), so the core sees the request a clock late and the master its ack a clock late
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

// the debug master (host/jtag_dbg.v:54-79 and top.v:1080, 1142-1145, 1237-1243), run before every rising edge of sys_clk:
// re or we for one clock; the master takes the read data at the first edge, from the edge of `re` on, at which the host's registered
// selection (dbg_is_trx, updated at the edge of re or we) and the core's trx_j_rvalid are both high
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

// ---------------------------------------------------------------- time: picoseconds, the next edge of each clock
static uint64_t now = 0;
static const uint64_t H_CPU = 5000, H_UI = 6667, H_SYS = 15859, H_MCLK = 40688;
static uint64_t n_cpu = H_CPU, n_ui = H_UI, n_sys = H_SYS, n_mclk = H_MCLK;
static uint32_t mclk_n = 0;          // i2s_out.v: an 8-bit counter of mclk, frame_en registered at 127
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
    if (n_sys == tn) { t->sys_clk = !t->sys_clk; n_sys += H_SYS; }
    const bool mclk_rise = n_mclk == tn && !t->mclk;
    if (n_mclk == tn) { t->mclk = !t->mclk; n_mclk += H_MCLK; }
    now = tn;
    eval();
    if (mclk_rise) { t->audio_sample_en = (mclk_n & 255) == 127; mclk_n++; eval(); }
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

static int fails = 0;
static void check(bool ok, const char *what)
{
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) fails++;
}

// ---------------------------------------------------------------- the app's load sequence
#ifdef CORE_GB
// app/lib/gameboy.cc: ROM_OFF 0, RAM_OFF 0x800000 in the window 0x01000000; the header table as the app's (header())
static void app_load(const std::vector<uint8_t> &rom, const std::vector<uint8_t> &)
{
    if (rom.size() < 0x150) { fprintf(stderr, "tb_l2: the image is shorter than its header\n"); exit(2); }
    const uint8_t type = rom[0x147];
    uint8_t mbc = 0;
    bool ram = false, rtc = false;
    switch (type) {
    case 0x00: break;
    case 0x01: mbc = 1; break;
    case 0x02: case 0x03: mbc = 1; ram = true; break;
    case 0x05: case 0x06: mbc = 2; ram = true; break;
    case 0x0F: case 0x10: mbc = 3; rtc = true; ram = type == 0x10; break;
    case 0x11: mbc = 3; break;
    case 0x12: case 0x13: mbc = 3; ram = true; break;
    case 0x19: case 0x1C: mbc = 4; break;
    case 0x1A: case 0x1B: case 0x1D: case 0x1E: mbc = 4; ram = true; break;
    default: fprintf(stderr, "tb_l2: cartridge type 0x%02X\n", type); exit(2);
    }
    static const uint32_t RAM_SIZES[] = { 0, 2048, 8192, 32768, 131072, 65536 };
    uint32_t ram_size = mbc == 2 ? 512 : (ram && rom[0x149] < 6 ? RAM_SIZES[rom[0x149]] : 0);
    const bool cgb = rom[0x143] & 0x80;
    uint32_t rom_size = 32768;
    while (rom_size < rom.size()) rom_size <<= 1;
    for (uint32_t i = 0; i < rom.size(); i++) ddr.at(0x01000000 + i) = rom[i];
    for (uint32_t i = 0; i < ram_size; i++) ddr.at(0x01800000 + i) = 0xFF;
    wr32(R_GB_ROM_BASE, 0x01000000);
    wr32(R_GB_ROM_MASK, rom_size - 1);
    wr32(R_GB_RAM_BASE, 0x01800000);
    wr32(R_GB_RAM_MASK, ram_size ? ram_size - 1 : 0);
    const uint8_t cfg = (uint8_t)((cgb ? 2 : 0) | (ram_size ? 4 : 0) | (rtc ? 8 : 0) | (mbc << 4));
    wr8(R_GB_CTRL, cfg);
    wr8(R_GB_CACHE, 1);
    for (int i = 0; i < 1000 && (rd8(R_GB_CACHE) & 1); i++) run_us(10);
    check(!(rd8(R_GB_CACHE) & 1), "the cartridge cache clears");
    // boot_load(): the DMG boot ROM at 0, the CGB one at 256 (the setting "Animation")
    const struct { uint32_t at, n; const uint8_t *b; } parts[2] = { { 0, 256, gb_boot_dmg }, { 256, 2304, gb_boot_cgb } };
    for (auto &p : parts) {
        wr8(R_GB_BOOT_ADDR, (uint8_t)p.at);
        wr8(R_GB_BOOT_ADDR + 1, (uint8_t)(p.at >> 8));
        for (uint32_t i = 0; i < p.n; i++) wr8(R_GB_BOOT_DATA, p.b[i]);
    }
    wr8(R_GB_CTRL, cfg | 1);
}
static uint32_t progress() { return rd8(R_GB_PC) | (uint32_t)rd8(R_GB_PC + 1) << 8; }
#else
// app/lib/gba.cc: the image at 0x01000000 + ROM_OFF (0x01000000) = rtl/gba_mem.v ROM_BASE 0x02000000; no save, no clock (cfg 0)
static void app_load(const std::vector<uint8_t> &rom, const std::vector<uint8_t> &bios)
{
    wr8(R_GBA_CTRL, 0);
    wr8(R_GBA_BIOS_ADDR, 0);
    wr8(R_GBA_BIOS_ADDR + 1, 0);
    for (uint32_t i = 0; i < 16384; i++) wr8(R_GBA_BIOS_DATA, i < bios.size() ? bios[i] : 0);
    for (uint32_t i = 0; i < rom.size(); i++) ddr.at(0x02000000 + i) = rom[i];
    wr32(R_GBA_ROM_LAST, (uint32_t)rom.size() - 1);
    const uint8_t cfg = 0;
    wr8(R_GBA_CTRL, cfg);
    wr8(R_GBA_CACHE, 1);
    for (int i = 0; i < 1000 && (rd8(R_GBA_CACHE) & 1); i++) run_us(10);
    check(!(rd8(R_GBA_CACHE) & 1), "the cartridge cache clears");
    wr8(R_GBA_CTRL, cfg | 1);
}
static uint32_t progress() { return rd32(R_GBA_STALLS) ^ rd32(R_GBA_ROM_MISSES) << 8 ^ rd32(R_GBA_EW_MISSES) << 16; }
#endif

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    bool jtag = true;
    const char *rom_path = nullptr, *boot_path = nullptr;
    int frames_wanted = 3;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--rom") && i + 1 < argc) rom_path = argv[++i];
        else if (!strcmp(argv[i], "--boot") && i + 1 < argc) boot_path = argv[++i];
        else if (!strcmp(argv[i], "--no-jtag")) jtag = false;
        else if (!strcmp(argv[i], "--frames") && i + 1 < argc) frames_wanted = atoi(argv[++i]);
    }
    if (!rom_path) { fprintf(stderr, "usage: tb_l2 --rom FILE [--boot FILE] [--frames N]\n"); return 2; }
    const std::vector<uint8_t> rom = load(rom_path);
    const std::vector<uint8_t> boot = boot_path ? load(boot_path) : std::vector<uint8_t>();

    t = new VTOP;
    // power-on: every reset of the host for 2 us, ddr_calib high (the DDR2 calibrated)
    t->cpu_rst = 1; t->ui_rst = 1; t->sys_rst = 1; t->mclk_rst = 1; t->ddr_calib = 1;
    eval();
    run_us(2);
    t->cpu_rst = 0; t->ui_rst = 0; t->sys_rst = 0; t->mclk_rst = 0;
    run_us(20);
    const uint32_t id = rd32(R_IDENT_ID);
    printf("ident 0x%08X\n", id);
    fb_base = rd32(R_VIDEO_FB_BASE);
    fb_stride = rd32(R_VIDEO_FB_STRIDE);
    for (auto &s : fb_seen) s.assign(FB_W * FB_H * 2 / 16, 0);

    app_load(rom, boot);
    const uint32_t p0 = progress();
    run_us(200);
    check(!(rd8(R_MACHINE_STATUS) & 2), "the machine runs after the load (STATUS b1 held = 0)");

    // N frames, at most 20 ms each (both machines draw one in 16.7 ms) after 100 ms for the start: the Game Boy's boot ROM keeps the LCD off
    // while it clears the video memory and unpacks the logo (about 60 ms on this bench), and gb_video counts no frame meanwhile
    const uint32_t f0 = rd32(R_MACHINE_FRAMES);
    uint32_t f = f0;
    for (int ms = 0; ms < 100 + 20 * frames_wanted && f - f0 < (uint32_t)frames_wanted; ms++) { run_us(1000); f = rd32(R_MACHINE_FRAMES); }
    printf("frames %u, e_ writes %llu, c_ reads %llu, c_ writes %llu\n", f - f0, (unsigned long long)e_writes,
           (unsigned long long)c_reads, (unsigned long long)c_writes);
    check(f - f0 >= (uint32_t)frames_wanted, "the machine counts frames (machine.frames)");
    const uint8_t latest = rd8(R_VIDEO_FB_LATEST);
    check((latest & 0x80) && e_writes > 0, "a frame is published to the frame buffers (video.fb_latest b7, e_ writes)");
    check(progress() != p0, "the machine moves (GB: the PC; GBA: cache misses and stalls)");
    size_t whole = 0;
    for (uint8_t s : fb_seen[latest & 3]) whole += s;
    printf("frame buffers at 0x%08X, 0x%X apart; buffer %u: %zu of %zu words of %u x %u written; %llu e_ writes outside\n", fb_base,
           fb_stride, latest & 3, whole, fb_seen[0].size(), FB_W, FB_H, (unsigned long long)e_outside);
    check(e_outside == 0 && whole == fb_seen[0].size(), "the frames lie where the host's layer reads them (rows of w * 2 bytes)");
#ifdef CORE_GBA
    // the sound (rtl/gba_aufifo.v, spec G13): the FIFO filled to half and played since, the host's frames taking the machine's pairs at the
    // same rate: none missing, none dropped, the level near half (the pacing's debt, at most its cap of about 47 pairs, below it)
    const uint32_t au_level = rd8(R_GBA_AU_LEVEL), au_under = rd8(R_GBA_AU_UNDER) | rd8(R_GBA_AU_UNDER + 1) << 8;
    const uint32_t au_over = rd8(R_GBA_AU_OVER) | rd8(R_GBA_AU_OVER + 1) << 8, lag = rd8(R_GBA_LAG_MAX) | rd8(R_GBA_LAG_MAX + 1) << 8;
    printf("sound FIFO: level %u, %u ran empty, %u dropped; the pacing owed %u machine clocks at most\n", au_level, au_under, au_over, lag);
    check(au_under == 0 && au_over == 0 && au_level >= 16 && au_level <= 112,
          "the sound FIFO keeps its level: no pair missing or dropped (gba.au_level, au_under, au_over)");
#endif

    // the window over JTAG (rtl/trx_jrd.v): the words the app reads, one after the other (a word answered before its read is the last
    // one's), and while the app reads the window itself (the port shared, the JTAG reads' acks not the app's)
    // --no-jtag: a build with NO_JTAG_DBG, which has no such reads
    if (jtag) {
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
    }

    // Freeze: the app's stop holds the machine, its release lets it run on
    app_stop = true;
    run_us(20);
    check(rd8(R_MACHINE_STATUS) & 2, "Freeze: the app's stop holds the machine (STATUS b1 = 1)");
    const uint32_t fz = rd32(R_MACHINE_FRAMES);
    run_us(40000);
    check(rd32(R_MACHINE_FRAMES) == fz, "Freeze: no frame while held");
    app_stop = false;
    run_us(40000);
    check(!(rd8(R_MACHINE_STATUS) & 2) && rd32(R_MACHINE_FRAMES) != fz, "Freeze released: the machine runs on");

    printf("%s\n", fails ? "FAIL" : "PASS");
    t->final();
    delete t;
    return fails ? 1 : 0;
}
