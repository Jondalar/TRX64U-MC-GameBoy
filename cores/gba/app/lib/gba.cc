// SPDX-License-Identifier: GPL-3.0-or-later
// The code of the Game Boy Advance core (the library `gba` of app/sdk.toml, the hooks desc.toml names). docs/specs/gba.md is the spec.
//   gba.load PATH    a cartridge file (.gba): the user's BIOS from roms/gba_bios.bin into the core's block RAM (D2: there is no built-in one),
//                    the image into the DDR2 at 0x02000000, the save memory from saves/<name>.sav into the DDR2 at 0x01040000, the save
//                    type and the cartridge clock (D4), the clock from the save file or the wall clock (D5); the machine runs. The menu's
//                    job of "Play" (desc.toml job = true) and the base's restore and config job (slot_steps) load it in steps with a
//                    percentage and <- to cancel (SDK base 4.2, MultiCore T312; load below)
//   gba.poll        every 100 ms: a write to the save memory marks the save file (the base's write-back service writes it, the setting
//                    "Save Changed Cartridge"); the cartridge clock is read for the save
//   gba.cartridge    state: the cartridge's file name
//   gba.save         state: the save type found
// The mount slot "Cartridge" (desc.toml [mount]; slot_spec, slot_mount, slot_eject): its spec is the file's path, so "Persist medium mounts"
// mounts it again at the next start. desc.toml's needs_program: the base holds the machine while the slot is empty and opens the menu at
// Library; a cartridge that arrives in an empty slot is released by the base after the operation (SDK api.md 9.7.14). The hooks hold the
// machine (init) and let it run (release), so Reset restarts the game.
// Save type and clock as Game Bub's firmware finds them (upstream-src/gamebub/firmware/handheld/src/bitstream/gba, GPL-3.0-only; the table
// and the strings are facts taken from it, the code is written here): first the game database by the header's game code, else the
// library strings of the image (EEPROM_V, SRAM_V, SRAM_F_V, FLASH_V, FLASH512_V, FLASH1M_V at a 4-byte boundary).
// The save file is Game Bub's: the save memory (SRAM 32 KiB, Flash 64 / 128 KiB, EEPROM 8 KiB, whose first 512 bytes are a small EEPROM's), for a
// cartridge with a clock 16 bytes behind it: year, month, day, weekday, hour, minute, second, status (BCD as the S-3511A), then the time of
// writing as a 64-bit Unix time.
// Registers: drvtab.h from gateware.toml (DRV_<block>_<property>_ADDR), relative to the core window; the layout is rtl/gba_regs.v's.
#include <stddef.h>
#include <stdint.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "drvtab.h"
#include "gba_clock.h"

namespace {

const LibApi *g_api;

// text into a fixed buffer: `*p` is the next position, the text stays 0-terminated and is cut at the buffer's end (the SDK has no such helper)
void str_add(char *b, int n, int *p, const char *s)
{
    while (*s && *p < n - 1) b[(*p)++] = *s++;
    if (*p < n) b[*p] = 0;
}

enum : uint32_t {
    ROM_OFF = 0x01000000, SAVE_OFF = 0x040000,         // DDR2 window offsets (0x01000000 + off): rtl/gba_mem.v ROM_BASE, BK_BASE
    ROM_MAX = 32u << 20, BIOS_BYTES = 16384, RTC_BYTES = 16,
};

enum SaveType : uint8_t { S_NONE, S_SRAM, S_FLASH64, S_FLASH128, S_EEPROM, S_EEPROM512 };
const char *const SAVE_NAMES[] = { "no save", "SRAM", "Flash 64 KiB", "Flash 128 KiB", "EEPROM", "EEPROM 512 B" };
const uint32_t SAVE_SIZES[] = { 0, 32768, 65536, 131072, 8192, 512 };

// gba_regs CTRL b6:1 for a save type (Game Bub's EmulatedCartridge.Config): b3 EEPROM size found by the game, b4 the larger size,
// b6:5 the type (1 SRAM, 2 Flash, 3 EEPROM)
uint8_t save_bits(SaveType t)
{
    switch (t) {
    case S_SRAM: return 1 << 5;
    case S_FLASH64: return 2 << 5;
    case S_FLASH128: return 2 << 5 | 1 << 4;
    case S_EEPROM: return 3 << 5 | 1 << 3;
    case S_EEPROM512: return 3 << 5;
    default: return 0;
    }
}

// Game Bub's game database (game_db.rs): the games whose save type or clock the strings do not tell. The cartridges' sensors and
// rumble are not emulated here (spec D4); their save types are.
struct GameEntry { char code[5]; SaveType save; bool rtc; };
const GameEntry GAME_DB[] = {
    { "AXPJ", S_FLASH128, true }, { "AXPE", S_FLASH128, true }, { "AXPP", S_FLASH128, true }, { "AXPI", S_FLASH128, true },   // Pokemon Sapphire
    { "AXPS", S_FLASH128, true }, { "AXPD", S_FLASH128, true }, { "AXPF", S_FLASH128, true },
    { "AXVJ", S_FLASH128, true }, { "AXVP", S_FLASH128, true }, { "AXVE", S_FLASH128, true }, { "AXVI", S_FLASH128, true },   // Pokemon Ruby
    { "AXVS", S_FLASH128, true }, { "AXVD", S_FLASH128, true }, { "AXVF", S_FLASH128, true },
    { "BPEJ", S_FLASH128, true }, { "BPEE", S_FLASH128, true }, { "BPEP", S_FLASH128, true }, { "BPEI", S_FLASH128, true },   // Pokemon Emerald
    { "BPES", S_FLASH128, true }, { "BPED", S_FLASH128, true }, { "BPEF", S_FLASH128, true },
    { "BKAJ", S_FLASH128, true },                                                                                           // Sennen Kazoku
    { "BLJJ", S_FLASH64, true }, { "BLJK", S_FLASH64, true },                                                               // Legendz 1
    { "BLVJ", S_FLASH64, true },                                                                                            // Legendz 2
    { "BR4J", S_FLASH64, true },                                                                                            // RockMan EXE 4.5
    { "U3IJ", S_EEPROM, true }, { "U3IE", S_EEPROM, true }, { "U3IP", S_EEPROM, true },                                     // Boktai
    { "KHPJ", S_EEPROM, false },                                                                                            // Koro Koro Puzzle
    { "KYGJ", S_EEPROM, false }, { "KYGE", S_EEPROM, false }, { "KYGP", S_EEPROM, false },                                  // Yoshi's Univ. Gravitation
    { "RZWJ", S_SRAM, false }, { "RZWE", S_SRAM, false },                                                                   // WarioWare Twisted
    { "U32J", S_EEPROM, true }, { "U32E", S_EEPROM, true }, { "U32P", S_EEPROM, true },                                     // Boktai 2
    { "U33J", S_EEPROM, true },                                                                                             // Shin Bokura no Taiyou
    { "V49J", S_SRAM, false }, { "V49E", S_SRAM, false }, { "V49P", S_SRAM, false },                                        // Drill Dozer
    { "2GBP", S_SRAM, false },                                                                                              // Goodboy Galaxy
    { "2ATE", S_SRAM, false },                                                                                              // Apotris
};

struct Cart {
    bool loaded, rtc;
    bool detect;                                        // the core may turn an EEPROM or no save into SRAM (gba_regs CTRL b7)
    SaveType save;
    uint32_t rom_size, save_size;
    char name[96];                                      // the file name without its folder
    char save_path[300];                                // saves/<name>.sav, empty: no save file
    char path[260];                                     // the file, the slot's spec
    uint8_t cfg;                                        // gba.ctrl without the run bit
};
Cart g_cart;
uint32_t g_save_writes;                                 // SAVE_WRITES at the last poll
uint8_t g_rtc[8];                                       // the clock at the last poll (the writer runs without the lock)
uint64_t g_rtc_stamp;
bool g_wb;                                              // the save file is registered with the write-back service
bool g_wb_later;                                        // the write-back service was not there yet (a mount the start restores): the poll registers
char g_save_note[64] = "No cartridge";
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

// ---------------------------------------------------------------- the wall clock (the C64U's local time) and the cartridge clock
uint64_t now_unix()
{
    uint8_t t[6];
    if (!g_api->sys->wall_time(t)) return 0;
    return (uint64_t)(gba_clock::days_from_civil(2000 + t[0], t[1], t[2]) * 86400 + t[3] * 3600 + t[4] * 60 + t[5]);
}

void rtc_read(uint8_t r[8])
{
    for (uint8_t sel = 0; sel < 2; sel++) {
        wr8(DRV_gba_rtc_cmd_ADDR, sel);
        g_api->sys->delay_us(2);
        for (uint32_t i = 0; i < 4; i++) r[4 * sel + i] = rd8(DRV_gba_rtc_ADDR, i);
    }
}
void rtc_write(const uint8_t r[8])
{
    for (uint8_t sel = 0; sel < 2; sel++) {
        for (uint32_t i = 0; i < 4; i++) wr8(DRV_gba_rtc_w_ADDR, r[4 * sel + i], i);
        wr8(DRV_gba_rtc_cmd_ADDR, (uint8_t)(sel | 2));
        g_api->sys->delay_us(2);
    }
    wr8(DRV_gba_rtc_cmd_ADDR, 0);
}
void put64(uint8_t *p, uint64_t v) { for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i)); }
uint64_t get64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = v << 8 | p[i]; return v; }

// ---------------------------------------------------------------- the save file through the write-back service
// The writer: the save memory from the DDR2, then the clock as the last poll read it, stamped with that poll's wall clock.
int writer(void *, SvcWbFile *, SvcWbFile *out, const SvcWbDirty *, char *msg, int msglen)
{
    for (uint32_t off = 0; off < g_cart.save_size; off += sizeof g_buf) {
        const uint32_t n = g_cart.save_size - off < sizeof g_buf ? g_cart.save_size - off : (uint32_t)sizeof g_buf;
        g_api->io->ddr_read(SAVE_OFF + off, g_buf, n);
        if (!g_api->wb->file_write(out, off, g_buf, n)) {
            int p = 0;
            str_add(msg, msglen, &p, "The save file could not be written");
            return 1;
        }
    }
    if (g_cart.rtc) {
        uint8_t t[RTC_BYTES];
        for (int i = 0; i < 8; i++) t[i] = g_rtc[i];
        put64(t + 8, g_rtc_stamp);
        if (!g_api->wb->file_write(out, g_cart.save_size, t, RTC_BYTES)) {
            int p = 0;
            str_add(msg, msglen, &p, "The save file's clock could not be written");
            return 1;
        }
    }
    return 0;
}

// ---------------------------------------------------------------- the save type from the image's library strings
bool starts(const uint8_t *p, const uint8_t *end, const char *s)
{
    for (; *s; s++, p++) if (p >= end || *p != (uint8_t)*s) return false;
    return true;
}
// Game Bub's order: the EEPROM strings, then SRAM, then Flash; the first chunk with one decides. `n` bytes at a 4-byte aligned file offset,
// plus up to 16 bytes of the next chunk behind them (the caller's carry), so a string across the chunk's end is seen.
SaveType scan(const uint8_t *p, uint32_t n, const uint8_t *end)
{
    static const struct { const char *prefix; const char *s; SaveType t; } PAT[] = {
        { "EEPR", "EEPROM_V", S_EEPROM }, { "SRAM", "SRAM_V", S_SRAM }, { "SRAM", "SRAM_F_V", S_SRAM },
        { "FLAS", "FLASH_V", S_FLASH64 }, { "FLAS", "FLASH512_V", S_FLASH64 }, { "FLAS", "FLASH1M_V", S_FLASH128 },
    };
    static const char *const PRE[] = { "EEPR", "SRAM", "FLAS" };
    for (const char *pre : PRE)
        for (uint32_t i = 0; i + 4 <= n; i += 4) {
            if (!starts(p + i, end, pre)) continue;
            for (auto &pt : PAT) if (pt.prefix[0] == pre[0] && starts(p + i, end, pt.s)) return pt.t;
        }
    return S_NONE;
}

// ---------------------------------------------------------------- the BIOS (D2): the user's own file, required
bool bios_load(OpOut &o)
{
    char dir[200], path[260];
    if (!g_api->ctx || !g_api->ctx->core_folder("roms", dir, sizeof dir)) { fail(o, "No folder for the BIOS"); return false; }
    int p = 0;
    str_add(path, sizeof path, &p, dir);
    str_add(path, sizeof path, &p, "/gba_bios.bin");
    if (g_api->fs->load(path, g_buf, BIOS_BYTES) != (int)BIOS_BYTES) {
        fail(o, "The Game Boy Advance needs its BIOS: put your 16 KiB file as ", path);
        return false;
    }
    wr8(DRV_gba_bios_addr_ADDR, 0, 0);
    wr8(DRV_gba_bios_addr_ADDR, 0, 1);
    for (uint32_t i = 0; i < BIOS_BYTES; i++) wr8(DRV_gba_bios_data_ADDR, g_buf[i]);
    return true;
}

// ---------------------------------------------------------------- gba.load
// The save file to the write-back service; a mount the start restores comes before the service is there (SVCWB_E_NOSERVICE): the poll tries again
void wb_register()
{
    g_wb_later = false;
    if (!g_cart.save_path[0]) return;
    SvcWbMedium m = { (uint32_t)sizeof(SvcWbMedium), g_cart.save_path, g_cart.name, writer, nullptr, true, nullptr };
    const int r = g_api->wb ? g_api->wb->register_medium(&m) : SVCWB_E_NOSERVICE;
    g_wb = r == SVCWB_OK;
    g_wb_later = r == SVCWB_E_NOSERVICE;
}
bool restoring() { return g_api->ctx && (g_api->ctx->state() & CTX_MEDIA_RESTORING); }
void slot_emptied() { if (g_api->ctx) g_api->ctx->mount_notify("Cartridge"); }

// A cartridge into the machine, in steps when the caller steps it (T312, SDK base 4.2): the menu's job of "Play" (desc.toml job = true, api.md
// 6.8.7) and the base's stepped slot_mount (the restore at the start with its boot screen, the menu's config job; slot_steps below, api.md
// 9.7.11). Each step loads STEP_BYTES of the image, reports the percentage (ctx.job_progress) and asks to be called again; the last one loads
// the save and starts the machine. While the image is half in the old cartridge is gone, the machine is held in reset and slot_spec answers 0
// (a load half in is no medium, api.md 9.7.14). A call that is not stepped (REST, config.load, a library) loads in one, as before.
// 128 KiB is about half a second of the SD card's ~240 KB/s: a 32 MiB image takes 256 steps, which add about 2.6 s of the menu's 10 ms waits,
// and the percentage moves every three steps at the most, far inside the base's 256 answers without progress (api.md 4.14.11.4).
enum : uint32_t { STEP_BYTES = 128u << 10 };
struct Job {
    bool on;                                            // an image is half in: `c` is its cartridge, `off` the next byte of it
    bool replaces;                                      // a cartridge ran before it: the base does not release again
    SvcFile *f;
    uint32_t off;
    SaveType found;                                     // the save type from the library strings so far
    char code[5];                                       // the header's game code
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

// The file opened and checked, the old cartridge out, the BIOS in: the job is on with nothing of the image loaded. Into an empty slot (and
// while the base restores the stored mounts) the base releases the machine after the operation's last call (hook_release, api.md 9.7.14).
int load_begin(const char *path, OpOut &o)
{
    if (!g_api->io || !g_api->fs) return fail(o, "No register window or file service");
    int len = 0;
    while (path[len]) len++;
    if (len >= (int)sizeof g_cart.path) return fail(o, "The path is too long: ", path);   // the slot's spec and the step's check hold it whole
    SvcFile *f = g_api->fs->open(path, false);
    if (!f) return fail(o, "Cannot open ", path);
    const uint64_t size = g_api->fs->fsize(f);
    if (size < 0xC0 || size > ROM_MAX) { g_api->fs->close(f); return fail(o, "Not a Game Boy Advance cartridge file (size)"); }

    // the old cartridge's save goes out before its memory is overwritten (setting Auto; Ask and Off drop it, as the base's own media)
    if (g_wb) { g_api->wb->unregister_medium(); g_wb = false; }
    g_wb_later = false;
    g_job = Job{};
    g_job.replaces = g_cart.loaded;
    wr8(DRV_gba_ctrl_ADDR, 0);                                  // held in reset
    g_cart.loaded = false;
    if (!bios_load(o)) { g_api->fs->close(f); slot_emptied(); return OPE_FAILED; }
    g_job.f = f;
    g_job.c.rom_size = (uint32_t)size;
    int p = 0;
    str_add(g_job.c.path, sizeof g_job.c.path, &p, path);
    g_job.on = true;
    return OPE_OK;
}

// Up to `budget` bytes of the image into the DDR2 (a multiple of g_buf's size), its save type from the library strings on the way
int load_chunk(uint32_t budget, OpOut &o)
{
    Job &j = g_job;
    const uint32_t size = j.c.rom_size;
    const uint32_t end = size - j.off > budget ? j.off + budget : size;
    for (uint32_t off = j.off; off < end; off += sizeof g_buf) {
        const uint32_t n = size - off < sizeof g_buf ? size - off : (uint32_t)sizeof g_buf;
        if (!g_api->fs->read(j.f, off, g_buf, n)) {
            char path[sizeof j.c.path];
            for (uint32_t i = 0; i < sizeof path; i++) path[i] = j.c.path[i];
            load_drop();
            return fail(o, "Cannot read ", path);
        }
        if (off == 0) for (int i = 0; i < 4; i++) j.code[i] = (char)g_buf[0xAC + i];
        g_api->io->ddr_write(ROM_OFF + off, g_buf, n);
        if (j.found == S_NONE) {
            uint8_t edge[32];                                   // the chunk's last 16 bytes and the next one's first 16
            j.found = scan(g_buf, n, g_buf + n);
            if (j.found == S_NONE && off + n < size && n >= 16) {
                const uint32_t k = size - (off + n) < 16 ? size - (off + n) : 16;
                for (int i = 0; i < 16; i++) edge[i] = g_buf[n - 16 + i];
                if (g_api->fs->read(j.f, off + n, edge + 16, k)) j.found = scan(edge, 16, edge + 16 + k);
            }
        }
    }
    j.off = end;
    return OPE_OK;
}

// The image is in: the save type, the save memory, the clock, the machine's configuration, then run
int load_finish(OpOut &o)
{
    g_api->fs->close(g_job.f);
    g_job.f = nullptr;
    g_job.on = false;                                           // its path and game code stay readable below
    Cart c = g_job.c;
    const char *path = g_job.c.path;
    const char *code = g_job.code;
    const bool replaces = g_job.replaces;
    c.save = g_job.found;
    // the save type from the strings is a guess the game may correct (an image patched to SRAM keeps its EEPROM string): the core
    // takes SRAM at the game's first SRAM access unless it wrote the EEPROM first. Fixed, as mGBA's overrides (src/gba/overrides.c):
    // the table's games, and the Classic NES Series (code F...), which are EEPROM and must not find SRAM
    c.detect = code[0] != 'F';
    for (auto &e : GAME_DB)
        if (e.code[0] == code[0] && e.code[1] == code[1] && e.code[2] == code[2] && e.code[3] == code[3]) {
            c.save = e.save; c.rtc = e.rtc; c.detect = false; break;
        }
    c.save_size = SAVE_SIZES[c.save];
    const bool may_sram = c.detect && (c.save == S_EEPROM || c.save == S_EEPROM512 || c.save == S_NONE);
    const uint32_t load_size = may_sram && c.save_size < SAVE_SIZES[S_SRAM] ? SAVE_SIZES[S_SRAM] : c.save_size;

    // the name, and the save file beside the core: saves/<name>.sav
    const char *base = path;
    for (const char *s = path; *s; s++) if (*s == '/') base = s + 1;
    int p = 0;
    str_add(c.name, sizeof c.name, &p, base);                   // c.path holds the file since load_begin
    c.save_path[0] = 0;
    char dir[200];
    if (load_size && g_api->ctx && g_api->ctx->core_folder("saves", dir, sizeof dir)) {
        int q = 0;
        str_add(c.save_path, sizeof c.save_path, &q, dir);
        str_add(c.save_path, sizeof c.save_path, &q, "/");
        int stem = q;
        str_add(c.save_path, sizeof c.save_path, &q, base);
        for (int i = q - 1; i > stem; i--) if (c.save_path[i] == '.') { c.save_path[i] = 0; q = i; break; }
        str_add(c.save_path, sizeof c.save_path, &q, ".sav");
    }

    // the save memory: the save file, else 0xFF (erased Flash); the clock from the save's tail, advanced by the time the C64U was off.
    // A save the game may turn into SRAM is read as far as the SRAM's size, so a save from that SRAM is in place when it does.
    for (uint32_t off = 0; off < load_size; off += sizeof g_buf) {
        const uint32_t n = load_size - off < sizeof g_buf ? load_size - off : (uint32_t)sizeof g_buf;
        for (uint32_t i = 0; i < n; i++) g_buf[i] = 0xFF;
        g_api->io->ddr_write(SAVE_OFF + off, g_buf, n);
    }
    uint8_t rtc[8];
    bool have_rtc = false;
    uint64_t stamp = 0;
    SvcFile *s = c.save_path[0] ? g_api->fs->open(c.save_path, false) : nullptr;
    if (s) {
        const uint64_t ss = g_api->fs->fsize(s);
        for (uint32_t off = 0; off < load_size && off < ss; off += sizeof g_buf) {
            uint32_t n = load_size - off < sizeof g_buf ? load_size - off : (uint32_t)sizeof g_buf;
            if (ss - off < n) n = (uint32_t)(ss - off);
            if (g_api->fs->read(s, off, g_buf, n)) g_api->io->ddr_write(SAVE_OFF + off, g_buf, n);
        }
        uint8_t t[RTC_BYTES];
        if (c.rtc && ss >= c.save_size + RTC_BYTES && g_api->fs->read(s, c.save_size, t, RTC_BYTES)) {
            for (int i = 0; i < 8; i++) rtc[i] = t[i];
            stamp = get64(t + 8);
            have_rtc = true;
        }
        g_api->fs->close(s);
    }
    const uint64_t now = now_unix();
    int q = 0;
    g_save_note[0] = 0;
    str_add(g_save_note, sizeof g_save_note, &q, SAVE_NAMES[c.save]);
    if (c.rtc) {
        uint8_t saved[8];
        for (int i = 0; i < 8; i++) saved[i] = rtc[i];
        static const char *const FROM[] = { ", clock advanced by the time off", ", clock stood still while off", ", clock from the wall clock",
                                            ", clock from 2000-01-01 (no wall clock)" };
        str_add(g_save_note, sizeof g_save_note, &q, FROM[(int)gba_clock::rtc_at_load(have_rtc, saved, stamp, now, rtc)]);
    }

    // the machine's configuration, an empty cache, the clock, then run
    wr32(DRV_gba_rom_last_ADDR, c.rom_size - 1);
    const uint8_t cfg = (uint8_t)((c.rtc ? 6 : 0) | save_bits(c.save) | (may_sram ? 0x80 : 0));   // b1 clock, b2 its GPIO port, b7 detect
    wr8(DRV_gba_ctrl_ADDR, cfg);
    wr8(DRV_gba_cache_ADDR, 1);
    for (int i = 0; i < 1000 && (rd8(DRV_gba_cache_ADDR) & 1); i++) g_api->sys->delay_us(10);
    if (rd8(DRV_gba_cache_ADDR) & 1) { slot_emptied(); return fail(o, "The cartridge cache does not clear"); }
    g_cart = c;
    g_cart.cfg = cfg;
    g_cart.loaded = true;
    if (c.rtc) rtc_write(rtc);
    for (int i = 0; i < 8; i++) g_rtc[i] = rtc[i];
    g_rtc_stamp = now;
    g_save_writes = rd32(DRV_gba_save_writes_ADDR);
    if (replaces && !restoring()) wr8(DRV_gba_ctrl_ADDR, cfg | 1);

    wb_register();
    if (g_api->ctx) g_api->ctx->mount_notify("Cartridge");
    int r = 0;
    str_add(o.msg, o.msglen, &r, "Game Boy Advance: ");
    str_add(o.msg, o.msglen, &r, c.name);
    str_add(o.msg, o.msglen, &r, " (");
    str_add(o.msg, o.msglen, &r, g_save_note);
    str_add(o.msg, o.msglen, &r, ")");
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

// gba.load: the menu's job of "Play" steps it and answers `more` until the cartridge runs
int op_load(CoreCtx *, const OpArgs &a, OpOut &o)
{
    const bool step = stepped();
    bool more;
    const int r = load(a.s(0), step, cancelled(step), o, &more);
    o.more = more;
    return r;
}

// ---------------------------------------------------------------- gba.poll
int op_poll(CoreCtx *, const OpArgs &, OpOut &)
{
    if (!g_api->io) return OPE_OK;
    if (!g_cart.loaded) return OPE_OK;
    if (g_wb_later) wb_register();
    // the game selected the SRAM window of a cartridge set to EEPROM or no save: the core switched to SRAM, the file follows
    if (g_cart.save != S_SRAM && (rd8(DRV_gba_save_found_ADDR) & 0x80)) {
        g_cart.save = S_SRAM;
        g_cart.save_size = SAVE_SIZES[S_SRAM];
        g_cart.cfg = (uint8_t)((g_cart.cfg & 0x06) | save_bits(S_SRAM));        // a reset starts as SRAM, no detection
        g_cart.detect = false;
        int q = 0;
        g_save_note[0] = 0;
        str_add(g_save_note, sizeof g_save_note, &q, "SRAM (the game's own choice)");
        if (!g_wb) wb_register();
        if (g_api->ctx) g_api->ctx->notice("The game saves in SRAM: its save type is switched to SRAM", false);
    }
    const uint32_t w = rd32(DRV_gba_save_writes_ADDR);
    const bool changed = w != g_save_writes;
    if (changed) g_save_writes = w;
    if (g_cart.rtc) {
        rtc_read(g_rtc);
        g_rtc_stamp = now_unix();
    }
    if (changed && g_wb) g_api->wb->mark(0, g_cart.save_size);
    return OPE_OK;
}

// ---------------------------------------------------------------- states, hooks, the record
const char *st_cartridge(CoreCtx *) { return g_cart.loaded ? g_cart.name : ""; }
const char *st_save(CoreCtx *) { return g_save_note; }

// init holds the machine at every start, cold reset and reload; release lets it run (a cartridge in it). Reset is the two in turn: the game
// starts again with its save memory.
int hook_init(char *, int)
{
    if (g_api->io) wr8(DRV_gba_ctrl_ADDR, g_cart.loaded ? g_cart.cfg : 0);
    return 0;
}
int hook_release(char *, int)
{
    if (g_api->io && g_cart.loaded) wr8(DRV_gba_ctrl_ADDR, g_cart.cfg | 1);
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
    if (g_api->io) wr8(DRV_gba_ctrl_ADDR, 0);
    g_cart.loaded = false;
    g_cart.path[0] = 0;
    slot_emptied();
    return 0;
}

const ArgSpec load_args[] = { ARG_PATH("path") };
const LibOpDecl ops[] = {
    { "gba.load", load_args, 1, op_load },
    { "gba.poll", nullptr, 0, op_poll },
};
const LibStateDecl states[] = { { "gba.cartridge", st_cartridge }, { "gba.save", st_save } };
// size: the whole table of base 4.2 (start, menu_closed, base_setting_changed, menu_video: none); slot_steps 1: slot_mount loads in steps
// (api.md 9.7.11.2; a base before 4.2 reads no slot_steps and loads in one call)
const CoreHooks hooks = { sizeof(CoreHooks), hook_init, hook_release, 0, 0, 0, 0, 0, 0, 0, slot_spec, slot_mount, slot_eject, 0, 1 };
const LibExportDecl exports[] = { { "corehooks", 1, &hooks, (uint32_t)sizeof(CoreHooks) } };

}  // namespace

extern "C" int gba_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) return 1;
    g_api = api;
    out->ops = ops;
    out->nops = (int)(sizeof ops / sizeof ops[0]);
    out->states = states;
    out->nstates = (int)(sizeof states / sizeof states[0]);
    out->poll = { "gba.poll", 100, false };
    out->export_list = exports;
    out->nexport_list = 1;
    return 0;
}
