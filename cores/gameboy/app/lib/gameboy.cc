// SPDX-License-Identifier: GPL-3.0-or-later
// The code of the Game Boy core (the library `gameboy` of app/sdk.toml, the hooks desc.toml names). docs/specs/gameboy.md is the spec.
//   gb.load PATH     a cartridge file (.gb, .gbc): the header picks Game Boy Color mode and the mapper (D1, D2); the ROM goes to the DDR2 at
//                    0x01000000, the cartridge RAM to 0x01800000 from saves/<name>.sav; the boot ROM (D7); the machine runs. The menu's
//                    job of "Play" (desc.toml job = true) and the base's restore and config job (slot_steps) load it in steps with a
//                    percentage and <- to cancel (SDK base 4.2, MultiCore T312; load below)
//   gb.poll          every 100 ms: a cartridge RAM write marks the save file (the base's write-back service writes it, the setting
//                    "Save Changed Cartridge"); the MBC3 clock is read for the save
//   gb.palette N     the black-and-white palette (D6): 0 grey, 1 green
//   gb.boot N        the boot (D7): 0 SameBoy's with its animation, 1 SameBoy's fast one; the user's own files in roms/ win
//   gb.cartridge     state: the cartridge's file name
//   gb.clock         state: what the cartridge clock (MBC3) did while the C64U was off
// The mount slot "Cartridge" (desc.toml [mount]; slot_spec, slot_mount, slot_eject): its spec is the file's path, so "Persist medium mounts"
// mounts it again at the next start. desc.toml's needs_program: the base holds the machine while the slot is empty and opens the menu at
// Library; a cartridge that arrives in an empty slot is released by the base after the operation (SDK api.md 9.7.14). The hooks hold the
// machine (init) and let it run (release), so Reset restarts the game.
// The save file is the common one: the RAM image, for a cartridge with a clock the 48 bytes of VBA-M / BGB behind it (the clock now and its
// latched copy, five 32-bit words each, then the time of writing as a 64-bit Unix time). Without the wall clock (D11) the clock stood still.
// Registers: drvtab.h from gateware.toml (DRV_<block>_<property>_ADDR), relative to the core window; the layout is rtl/gb_regs.v's.
#include <stddef.h>
#include <stdint.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "drvtab.h"
#include "gb_bootroms.h"

namespace {

const LibApi *g_api;

// text into a fixed buffer: `*p` is the next position, the text stays 0-terminated and is cut at the buffer's end (the SDK has no such helper)
void str_add(char *b, int n, int *p, const char *s)
{
    while (*s && *p < n - 1) b[(*p)++] = *s++;
    if (*p < n) b[*p] = 0;
}
void str_hex(char *b, int n, int *p, uint32_t v, int digits)
{
    char t[9];
    for (int i = 0; i < digits && i < 8; i++) t[i] = "0123456789ABCDEF"[(v >> (4 * (digits - 1 - i))) & 15];
    t[digits < 8 ? digits : 8] = 0;
    str_add(b, n, p, t);
}

enum : uint32_t {
    ROM_OFF = 0x000000, RAM_OFF = 0x800000,            // DDR2 window offsets (0x01000000 + off)
    ROM_MAX = 8u << 20, RAM_MAX = 128u << 10, RTC_BYTES = 48,
    MBC_NONE = 0, MBC1 = 1, MBC2 = 2, MBC3 = 3, MBC5 = 4,
};

struct Cart {
    bool loaded, cgb, ram, rtc, battery;
    uint8_t mbc;
    uint32_t rom_size, ram_size;
    char name[96];                                      // the file name without its folder
    char save[300];                                     // saves/<name>.sav, empty: no save file
    char path[260];                                     // the file, the slot's spec
    uint8_t cfg;                                        // gb.ctrl without the run bit
};
Cart g_cart;
int g_boot = 0;                                         // gb.boot
uint32_t g_ram_writes;                                  // RAM_WRITES at the last poll
uint8_t g_rtc_now[5], g_rtc_lat[5];                     // the clock at the last poll (the writer runs without the lock)
bool g_wb;                                              // the save file is registered with the write-back service
bool g_wb_later;                                        // the write-back service was not there yet (a mount the start restores): the poll registers
char g_clock_note[80] = "No cartridge clock";
uint8_t g_buf[32768];

uint32_t reg(uint32_t addr) { return addr - DRV_ident_ADDR; }
uint8_t rd8(uint32_t addr, uint32_t i = 0) { return g_api->io->rd(reg(addr) + i); }
void wr8(uint32_t addr, uint8_t v, uint32_t i = 0) { g_api->io->wr(reg(addr) + i, v); }
uint32_t rd32(uint32_t addr)
{
    uint32_t v = 0;
    for (int i = 3; i >= 0; i--) v = (v << 8) | rd8(addr, (uint32_t)i);
    return v;
}
void wr32(uint32_t addr, uint32_t v)
{
    for (uint32_t i = 0; i < 4; i++) wr8(addr, (uint8_t)(v >> (8 * i)), i);
}

int fail(OpOut &o, const char *why, const char *what = nullptr)
{
    int p = 0;
    str_add(o.msg, o.msglen, &p, why);
    if (what) str_add(o.msg, o.msglen, &p, what);
    return OPE_FAILED;
}

// ---------------------------------------------------------------- the wall clock as Unix time (the C64U's local time; 0: none)
int64_t days_from_civil(int y, unsigned m, unsigned d)
{
    y -= m <= 2;
    const int64_t era = (y >= 0 ? y : y - 399) / 400;
    const unsigned yoe = (unsigned)(y - era * 400);
    const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + (int64_t)doe - 719468;
}
uint64_t now_unix()
{
    uint8_t t[6];
    if (!g_api->sys->wall_time(t)) return 0;
    return (uint64_t)(days_from_civil(2000 + t[0], t[1], t[2]) * 86400 + t[3] * 3600 + t[4] * 60 + t[5]);
}

// ---------------------------------------------------------------- the MBC3 clock: 5 bytes {seconds, minutes, hours, days[7:0], b0 days[8] b6 halt b7 carry}
void rtc_read(bool latched, uint8_t r[5])
{
    wr8(DRV_gb_rtc_cmd_ADDR, latched ? 1 : 0);
    g_api->sys->delay_us(2);
    for (uint32_t i = 0; i < 5; i++) r[i] = rd8(DRV_gb_rtc_ADDR, i);
}
void rtc_write(bool latched, const uint8_t r[5])
{
    for (uint32_t i = 0; i < 5; i++) wr8(DRV_gb_rtc_w_ADDR, r[i], i);
    wr8(DRV_gb_rtc_cmd_ADDR, (latched ? 1 : 0) | 2);
    g_api->sys->delay_us(2);
    wr8(DRV_gb_rtc_cmd_ADDR, 0);
}
// the clock advanced by `secs` (not while halted); past day 511 the carry is set and the days wrap
void rtc_advance(uint8_t r[5], uint64_t secs)
{
    if (r[4] & 0x40) return;
    uint64_t days = r[3] | (uint64_t)(r[4] & 1) << 8;
    uint64_t t = r[0] % 60 + (uint64_t)(r[1] % 60) * 60 + (uint64_t)(r[2] % 24) * 3600 + days * 86400 + secs;
    r[0] = (uint8_t)(t % 60); r[1] = (uint8_t)(t / 60 % 60); r[2] = (uint8_t)(t / 3600 % 24);
    days = t / 86400;
    if (days > 511) r[4] |= 0x80;
    days &= 511;
    r[3] = (uint8_t)days;
    r[4] = (uint8_t)((r[4] & 0xC0) | (days >> 8));
}
void put32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
uint32_t get32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

// ---------------------------------------------------------------- the save file through the write-back service
// The writer: the RAM image from the DDR2, then the clock as the last poll read it, stamped with the time of that poll's wall clock.
uint64_t g_rtc_stamp;
int writer(void *, SvcWbFile *, SvcWbFile *out, const SvcWbDirty *, char *msg, int msglen)
{
    for (uint32_t off = 0; off < g_cart.ram_size; off += sizeof g_buf) {
        const uint32_t n = g_cart.ram_size - off < sizeof g_buf ? g_cart.ram_size - off : (uint32_t)sizeof g_buf;
        g_api->io->ddr_read(RAM_OFF + off, g_buf, n);
        if (!g_api->wb->file_write(out, off, g_buf, n)) {
            int p = 0;
            str_add(msg, msglen, &p, "The save file could not be written");
            return 1;
        }
    }
    if (g_cart.rtc) {
        uint8_t t[RTC_BYTES] = {};
        for (int i = 0; i < 5; i++) { put32(t + 4 * i, g_rtc_now[i]); put32(t + 20 + 4 * i, g_rtc_lat[i]); }
        put32(t + 40, (uint32_t)g_rtc_stamp);
        put32(t + 44, (uint32_t)(g_rtc_stamp >> 32));
        if (!g_api->wb->file_write(out, g_cart.ram_size, t, RTC_BYTES)) {
            int p = 0;
            str_add(msg, msglen, &p, "The save file's clock could not be written");
            return 1;
        }
    }
    return 0;
}

// ---------------------------------------------------------------- the boot ROM (D7): the user's file in roms/ over SameBoy's
void boot_put(uint32_t at, const uint8_t *b, uint32_t n)
{
    wr8(DRV_gb_boot_addr_ADDR, (uint8_t)at, 0);
    wr8(DRV_gb_boot_addr_ADDR, (uint8_t)(at >> 8), 1);
    for (uint32_t i = 0; i < n; i++) wr8(DRV_gb_boot_data_ADDR, b[i]);
}
void boot_load()
{
    char dir[200], path[260];
    const bool have = g_api->ctx && g_api->ctx->core_folder("roms", dir, sizeof dir);
    static uint8_t own[2304];
    struct { const char *file; uint32_t at, n; const uint8_t *ours; } parts[2] = {
        { "/dmg_boot.bin", 0, 256, gb_boot_dmg },
        { "/cgb_boot.bin", 256, 2304, g_boot ? gb_boot_cgb_fast : gb_boot_cgb },
    };
    for (auto &pt : parts) {
        int p = 0;
        str_add(path, sizeof path, &p, dir);
        str_add(path, sizeof path, &p, pt.file);
        if (have && g_api->fs->load(path, own, pt.n) == (int)pt.n) boot_put(pt.at, own, pt.n);
        else boot_put(pt.at, pt.ours, pt.n);
    }
}

// ---------------------------------------------------------------- gb.load
bool header(const uint8_t *h, Cart &c, OpOut &o)
{
    const uint8_t type = h[0x147];
    c.mbc = MBC_NONE; c.ram = c.rtc = c.battery = false;
    switch (type) {
    case 0x00: break;
    case 0x08: c.ram = true; break;
    case 0x09: c.ram = c.battery = true; break;
    case 0x01: c.mbc = MBC1; break;
    case 0x02: c.mbc = MBC1; c.ram = true; break;
    case 0x03: c.mbc = MBC1; c.ram = c.battery = true; break;
    case 0x05: c.mbc = MBC2; c.ram = true; break;
    case 0x06: c.mbc = MBC2; c.ram = c.battery = true; break;
    case 0x0F: c.mbc = MBC3; c.rtc = c.battery = true; break;
    case 0x10: c.mbc = MBC3; c.rtc = c.ram = c.battery = true; break;
    case 0x11: c.mbc = MBC3; break;
    case 0x12: c.mbc = MBC3; c.ram = true; break;
    case 0x13: c.mbc = MBC3; c.ram = c.battery = true; break;
    case 0x19: case 0x1C: c.mbc = MBC5; break;
    case 0x1A: case 0x1D: c.mbc = MBC5; c.ram = true; break;
    case 0x1B: case 0x1E: c.mbc = MBC5; c.ram = c.battery = true; break;
    default: {
        int p = 0;
        str_add(o.msg, o.msglen, &p, "This cartridge's mapper is not supported (header byte 0x147 = 0x");
        str_hex(o.msg, o.msglen, &p, type, 2);
        str_add(o.msg, o.msglen, &p, "): MBC1, MBC2, MBC3 and MBC5 are");
        return false;
    }
    }
    static const uint32_t ram_sizes[6] = { 0, 2048, 8192, 32768, 131072, 65536 };
    c.ram_size = 0;
    if (c.mbc == MBC2) c.ram_size = 512;
    else if (c.ram) c.ram_size = h[0x149] < 6 && ram_sizes[h[0x149]] ? ram_sizes[h[0x149]] : 8192;
    c.cgb = (h[0x143] & 0x80) != 0;
    return true;
}

// The save file to the write-back service; a mount the start restores comes before the service is there (SVCWB_E_NOSERVICE): the poll tries again
void wb_register()
{
    g_wb_later = false;
    if (!g_cart.save[0]) return;
    SvcWbMedium m = { (uint32_t)sizeof(SvcWbMedium), g_cart.save, g_cart.name, writer, nullptr, true, nullptr };
    const int r = g_api->wb ? g_api->wb->register_medium(&m) : SVCWB_E_NOSERVICE;
    g_wb = r == SVCWB_OK;
    g_wb_later = r == SVCWB_E_NOSERVICE;
}
bool restoring() { return g_api->ctx && (g_api->ctx->state() & CTX_MEDIA_RESTORING); }
void slot_emptied() { if (g_api->ctx) g_api->ctx->mount_notify("Cartridge"); }      // the old cartridge is gone, the slot is empty

// A cartridge into the machine, in steps when the caller steps it (T312, SDK base 4.2): the menu's job of "Play" (desc.toml job = true, api.md
// 6.8.7) and the base's stepped slot_mount (the restore at the start with its boot screen, the menu's config job; slot_steps below, api.md
// 9.7.11). Each step loads STEP_BYTES of the ROM, reports the percentage (ctx.job_progress) and asks to be called again; the last one loads
// the save and starts the machine. While the ROM is half in the old cartridge is gone, the machine is held in reset and slot_spec answers 0
// (a load half in is no medium, api.md 9.7.14). A call that is not stepped (REST, config.load, a library) loads in one, as before.
// 128 KiB is about half a second of the SD card's ~240 KB/s: an 8 MiB ROM takes 64 steps, a common 1 MiB one 8 (api.md 4.14.11.4).
enum : uint32_t { STEP_BYTES = 128u << 10 };
struct Job {
    bool on;                                            // a ROM is half in: `c` is its cartridge, `off` the next byte of the DDR2 image
    bool replaces;                                      // a cartridge ran before it: the base does not release again
    SvcFile *f;
    uint32_t off, size;                                 // size: the file's (the image is c.rom_size, the power of two above it)
    Cart c;
};
Job g_job;

bool same(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}
void job_close()
{
    if (g_job.f) g_api->fs->close(g_job.f);
    g_job = Job{};
}
// A half load let go (<-, the base's cancel, an eject, a load of another file): the slot stays empty, the machine held in reset
void load_drop()
{
    if (!g_job.on) return;
    job_close();
    slot_emptied();
}

// The file opened, its header read, the old cartridge out: the job is on with nothing of the ROM loaded. Into an empty slot (and while the
// base restores the stored mounts) the base releases the machine after the operation's last call (hook_release, api.md 9.7.14).
int load_begin(const char *path, OpOut &o)
{
    if (!g_api->io || !g_api->fs) return fail(o, "No register window or file service");
    int len = 0;
    while (path[len]) len++;
    if (len >= (int)sizeof g_cart.path) return fail(o, "The path is too long: ", path);   // the slot's spec and the step's check hold it whole
    SvcFile *f = g_api->fs->open(path, false);
    if (!f) return fail(o, "Cannot open ", path);
    const uint64_t size = g_api->fs->fsize(f);
    Cart c = {};
    if (size < 0x150 || size > ROM_MAX) { g_api->fs->close(f); return fail(o, "Not a Game Boy cartridge file (size)"); }
    if (!g_api->fs->read(f, 0, g_buf, 0x150)) { g_api->fs->close(f); return fail(o, "Cannot read ", path); }
    if (!header(g_buf, c, o)) { g_api->fs->close(f); return OPE_FAILED; }
    c.rom_size = 0x8000;
    while (c.rom_size < size) c.rom_size <<= 1;
    int p = 0;
    str_add(c.path, sizeof c.path, &p, path);

    // the old cartridge's save goes out before its RAM image is overwritten (setting Auto; Ask and Off drop it, as the base's own media)
    if (g_wb) { g_api->wb->unregister_medium(); g_wb = false; }
    g_wb_later = false;
    g_job = Job{};
    g_job.replaces = g_cart.loaded;
    wr8(DRV_gb_ctrl_ADDR, 0);                                   // held in reset
    g_cart.loaded = false;
    g_job.f = f;
    g_job.size = (uint32_t)size;
    g_job.c = c;
    g_job.on = true;
    return OPE_OK;
}

// Up to `budget` bytes of the image into the DDR2 (a multiple of g_buf's size): the ROM, then 0xFF up to the power of two the mapper masks with
int load_chunk(uint32_t budget, OpOut &o)
{
    Job &j = g_job;
    const uint32_t end = j.c.rom_size - j.off > budget ? j.off + budget : j.c.rom_size;
    for (uint32_t off = j.off; off < end; off += sizeof g_buf) {
        const uint32_t n = (uint32_t)sizeof g_buf;
        uint32_t k = off < j.size ? (j.size - off < n ? j.size - off : n) : 0;
        if (k && !g_api->fs->read(j.f, off, g_buf, k)) {
            char path[sizeof j.c.path];
            for (uint32_t i = 0; i < sizeof path; i++) path[i] = j.c.path[i];
            load_drop();
            return fail(o, "Cannot read ", path);
        }
        for (uint32_t i = k; i < n; i++) g_buf[i] = 0xFF;
        g_api->io->ddr_write(ROM_OFF + off, g_buf, n);
    }
    j.off = end;
    return OPE_OK;
}

// The ROM is in: the save file, the clock, the machine's configuration, the boot ROM, then run
int load_finish(OpOut &o)
{
    g_api->fs->close(g_job.f);
    g_job.f = nullptr;
    g_job.on = false;                                           // its path stays readable below
    Cart c = g_job.c;
    const char *path = g_job.c.path;
    const bool replaces = g_job.replaces;

    // the name, and the save file beside the core: saves/<name>.sav
    const char *base = path;
    for (const char *s = path; *s; s++) if (*s == '/') base = s + 1;
    int p = 0;
    str_add(c.name, sizeof c.name, &p, base);                   // c.path holds the file since load_begin
    c.save[0] = 0;
    char dir[200];
    if (c.battery && g_api->ctx && g_api->ctx->core_folder("saves", dir, sizeof dir)) {
        int q = 0;
        str_add(c.save, sizeof c.save, &q, dir);
        str_add(c.save, sizeof c.save, &q, "/");
        int stem = q;
        str_add(c.save, sizeof c.save, &q, base);
        for (int i = q - 1; i > stem; i--) if (c.save[i] == '.') { c.save[i] = 0; q = i; break; }
        str_add(c.save, sizeof c.save, &q, ".sav");
    }

    // the cartridge RAM: the save file, else 0xFF; the clock from the save's tail, advanced by the time the C64U was off
    uint8_t rtc_now[5] = {}, rtc_lat[5] = {};
    uint64_t stamp = 0;
    bool have_rtc = false;
    for (uint32_t off = 0; off < c.ram_size; off += sizeof g_buf) {
        const uint32_t n = c.ram_size - off < sizeof g_buf ? c.ram_size - off : (uint32_t)sizeof g_buf;
        for (uint32_t i = 0; i < n; i++) g_buf[i] = 0xFF;
        g_api->io->ddr_write(RAM_OFF + off, g_buf, n);
    }
    SvcFile *s = c.save[0] ? g_api->fs->open(c.save, false) : nullptr;
    if (s) {
        const uint64_t ss = g_api->fs->fsize(s);
        for (uint32_t off = 0; off < c.ram_size && off < ss; off += sizeof g_buf) {
            uint32_t n = c.ram_size - off < sizeof g_buf ? c.ram_size - off : (uint32_t)sizeof g_buf;
            if (ss - off < n) n = (uint32_t)(ss - off);
            if (g_api->fs->read(s, off, g_buf, n)) g_api->io->ddr_write(RAM_OFF + off, g_buf, n);
        }
        uint8_t t[RTC_BYTES];
        if (c.rtc && ss >= c.ram_size + RTC_BYTES && g_api->fs->read(s, c.ram_size, t, RTC_BYTES)) {
            for (int i = 0; i < 5; i++) { rtc_now[i] = (uint8_t)get32(t + 4 * i); rtc_lat[i] = (uint8_t)get32(t + 20 + 4 * i); }
            stamp = get32(t + 40) | (uint64_t)get32(t + 44) << 32;
            have_rtc = true;
        }
        g_api->fs->close(s);
    }
    if (c.rtc) {
        const uint64_t now = now_unix();
        int q = 0;
        g_clock_note[0] = 0;
        if (!have_rtc) str_add(g_clock_note, sizeof g_clock_note, &q, "Cartridge clock starts at 0");
        else if (!now) str_add(g_clock_note, sizeof g_clock_note, &q, "No wall clock: the cartridge clock stood still while off");
        else if (!stamp || now < stamp) str_add(g_clock_note, sizeof g_clock_note, &q, "The save has no time: the cartridge clock stood still");
        else {
            rtc_advance(rtc_now, now - stamp);
            str_add(g_clock_note, sizeof g_clock_note, &q, "Cartridge clock advanced by the time off");
        }
    } else {
        int q = 0;
        g_clock_note[0] = 0;
        str_add(g_clock_note, sizeof g_clock_note, &q, "No cartridge clock");
    }

    // the machine's configuration, an empty cache, the boot ROM, the clock, then run
    wr32(DRV_gb_rom_base_ADDR, 0x01000000 + ROM_OFF);
    wr32(DRV_gb_rom_mask_ADDR, c.rom_size - 1);
    wr32(DRV_gb_ram_base_ADDR, 0x01000000 + RAM_OFF);
    wr32(DRV_gb_ram_mask_ADDR, c.ram_size ? c.ram_size - 1 : 0);
    const uint8_t cfg = (uint8_t)((c.cgb ? 2 : 0) | (c.ram_size ? 4 : 0) | (c.rtc ? 8 : 0) | (c.mbc << 4));
    wr8(DRV_gb_ctrl_ADDR, cfg);
    wr8(DRV_gb_cache_ADDR, 1);
    for (int i = 0; i < 1000 && (rd8(DRV_gb_cache_ADDR) & 1); i++) g_api->sys->delay_us(10);
    if (rd8(DRV_gb_cache_ADDR) & 1) {
        slot_emptied();
        return fail(o, "The cartridge cache does not clear");
    }
    g_cart = c;
    g_cart.cfg = cfg;
    g_cart.loaded = true;
    boot_load();
    if (c.rtc) { rtc_write(false, rtc_now); rtc_write(true, rtc_lat); }
    g_ram_writes = rd32(DRV_gb_ram_writes_ADDR);
    for (int i = 0; i < 5; i++) { g_rtc_now[i] = rtc_now[i]; g_rtc_lat[i] = rtc_lat[i]; }
    g_rtc_stamp = now_unix();
    if (replaces && !restoring()) wr8(DRV_gb_ctrl_ADDR, cfg | 1);

    wb_register();
    if (g_api->ctx) g_api->ctx->mount_notify("Cartridge");
    int q = 0;
    str_add(o.msg, o.msglen, &q, c.cgb ? "Game Boy Color: " : "Game Boy: ");
    str_add(o.msg, o.msglen, &q, c.name);
    return OPE_OK;
}

// One call: the whole load (`step` false), or one step of it; `cancel` lets go of a half load (the slot stays empty, the call is done).
// `*more`: the caller calls again with the same file. A stepped call for another file than the half one, or a call that is not stepped,
// drops the half load and starts from the beginning.
int load(const char *path, bool step, bool cancel, OpOut &o, bool *more)
{
    *more = false;
    if (cancel) { load_drop(); return OPE_OK; }
    if (!(step && g_job.on && same(path, g_job.c.path))) {
        load_drop();
        const int r = load_begin(path, o);
        if (r != OPE_OK) return r;
    }
    const int r = load_chunk(step ? (uint32_t)STEP_BYTES : (uint32_t)ROM_MAX, o);
    if (r != OPE_OK) return r;
    if (g_job.off < g_job.c.rom_size) {
        g_api->ctx->job_progress((int)((uint64_t)g_job.off * 100 / g_job.c.rom_size), g_job.c.path);   // step: ctx is there
        *more = true;
        return OPE_OK;
    }
    return load_finish(o);
}
// ctx.job_cancelled clears its flag: read once per call, only when stepped
bool stepped() { return g_api->ctx && g_api->ctx->job_step(); }
bool cancelled(bool step) { return step && g_api->ctx->job_cancelled(); }

// gb.load: the menu's job of "Play" steps it and answers `more` until the cartridge runs
int op_load(CoreCtx *, const OpArgs &a, OpOut &o)
{
    const bool step = stepped();
    bool more;
    const int r = load(a.s(0), step, cancelled(step), o, &more);
    o.more = more;
    return r;
}

// ---------------------------------------------------------------- gb.poll
int op_poll(CoreCtx *, const OpArgs &, OpOut &)
{
    if (!g_api->io) return OPE_OK;
    if (!g_cart.loaded) return OPE_OK;
    if (g_wb_later) wb_register();
    const uint32_t w = rd32(DRV_gb_ram_writes_ADDR);
    const bool changed = w != g_ram_writes;
    if (changed) g_ram_writes = w;
    if (g_cart.rtc) {
        rtc_read(false, g_rtc_now);
        rtc_read(true, g_rtc_lat);
        g_rtc_stamp = now_unix();
    }
    if (changed && g_wb) g_api->wb->mark(0, g_cart.ram_size);
    return OPE_OK;
}

// ---------------------------------------------------------------- the settings
// RGB565 of {isBg, palette, shade}: shade 3 is white (Game Bub's dmgColor); background and both sprite palettes alike
const uint16_t PAL_GREY[4] = { 0x0000, 0x52AA, 0xAD55, 0xFFFF };
const uint16_t PAL_GREEN[4] = { 0x09C1, 0x3306, 0x8D61, 0x9DE1 };     // #0F380F #306230 #8BAC0F #9BBC0F
const ArgSpec value_args[] = { ARG_INT("value", 0, 1) };
int op_palette(CoreCtx *, const OpArgs &a, OpOut &)
{
    if (!g_api->io) return OPE_OK;
    const uint16_t *pal = a.i(0) ? PAL_GREEN : PAL_GREY;
    for (uint32_t i = 0; i < 16; i++) {
        wr8(DRV_gb_dmg_pal_ADDR, (uint8_t)pal[i & 3], 2 * i);
        wr8(DRV_gb_dmg_pal_ADDR, (uint8_t)(pal[i & 3] >> 8), 2 * i + 1);
    }
    wr8(DRV_gb_off_colour_ADDR, (uint8_t)pal[3], 0);
    wr8(DRV_gb_off_colour_ADDR, (uint8_t)(pal[3] >> 8), 1);
    return OPE_OK;
}
int op_boot(CoreCtx *, const OpArgs &a, OpOut &)
{
    g_boot = a.i(0);
    if (g_api->io && !(rd8(DRV_gb_ctrl_ADDR) & 1)) boot_load();        // the machine runs: the next cartridge or reset takes it
    return OPE_OK;
}

// ---------------------------------------------------------------- states, hooks, the record
const char *st_cartridge(CoreCtx *) { return g_cart.loaded ? g_cart.name : ""; }
const char *st_clock(CoreCtx *) { return g_clock_note; }

// init holds the machine at every start, cold reset and reload, with the boot ROM as the setting and roms/ say; release lets it run (a
// cartridge in it). Reset is the two in turn: the game starts again with its cartridge RAM.
int hook_init(char *, int)
{
    if (!g_api->io) return 0;
    wr8(DRV_gb_ctrl_ADDR, g_cart.loaded ? g_cart.cfg : 0);
    if (g_cart.loaded) boot_load();
    return 0;
}
int hook_release(char *, int)
{
    if (g_api->io && g_cart.loaded) wr8(DRV_gb_ctrl_ADDR, g_cart.cfg | 1);
    return 0;
}

// the mount slot "Cartridge": the spec is the file's path
int slot_spec(int, char *buf, int n)
{
    if (!g_cart.loaded || !g_cart.path[0]) return 0;
    int len = 0;
    while (g_cart.path[len]) len++;
    if (len > n - 1) return -1;
    for (int i = 0; i <= len; i++) buf[i] = g_cart.path[i];
    return len;
}
// stepped by the base (slot_steps): SLOT_MORE after each step but the last, and only from a base 4.2 on (api.md 9.7.11.2)
int slot_mount(int, const char *spec, char *msg, int msglen)
{
    OpOut o = { msg, msglen, false, nullptr, 0, 0 };
    const bool step = g_api->abi_minor >= 2 && stepped();
    bool more;
    if (load(spec, step, cancelled(step), o, &more) != OPE_OK) return 1;
    return more ? (int)SLOT_MORE : 0;
}
int slot_eject(int, char *, int)
{
    job_close();                                                // a half load goes too
    if (g_wb) { g_api->wb->unregister_medium(); g_wb = false; }
    g_wb_later = false;
    if (g_api->io) wr8(DRV_gb_ctrl_ADDR, 0);
    g_cart.loaded = false;
    g_cart.path[0] = 0;
    slot_emptied();
    return 0;
}

const ArgSpec load_args[] = { ARG_PATH("path") };
const LibOpDecl ops[] = {
    { "gb.load", load_args, 1, op_load },
    { "gb.poll", nullptr, 0, op_poll },
    { "gb.palette", value_args, 1, op_palette },
    { "gb.boot", value_args, 1, op_boot },
};
const LibStateDecl states[] = { { "gb.cartridge", st_cartridge }, { "gb.clock", st_clock } };
// size: the whole table of base 4.2 (start, menu_closed, base_setting_changed, menu_video: none); slot_steps 1: slot_mount loads in steps
// (api.md 9.7.11.2; a base before 4.2 reads no slot_steps and loads in one call)
const CoreHooks hooks = { sizeof(CoreHooks), hook_init, hook_release, 0, 0, 0, 0, 0, 0, 0, slot_spec, slot_mount, slot_eject, 0, 1 };
const LibExportDecl exports[] = { { "corehooks", 1, &hooks, (uint32_t)sizeof(CoreHooks) } };

}  // namespace

extern "C" int gameboy_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) return 1;
    g_api = api;
    out->ops = ops;
    out->nops = (int)(sizeof ops / sizeof ops[0]);
    out->states = states;
    out->nstates = (int)(sizeof states / sizeof states[0]);
    out->poll = { "gb.poll", 100, false };
    out->export_list = exports;
    out->nexport_list = 1;
    return 0;
}
