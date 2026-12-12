// SPDX-License-Identifier: CERN-OHL-S-2.0
// The bench of the Game Boy Advance core (sim_gba.v): the user's BIOS into the BIOS RAM, a cartridge image in a DDR2 model, the machine
// run for a number of frames, the picture read back from the frame buffer as the host would read it. Written for this core.
//
//   tb_gba --bios FILE --rom FILE [--frames N] [--out FILE.ppm] [--save sram|flash64|flash128|eeprom|eeprom512] [--save-in FILE]
//          [--save-detect] [--save-out FILE] [--rtc] [--stats] [--audio FILE] [--pad-test [--pad-swap]] [--rtc-set B0,..,B7 [--rtc-test]] [--dump FILE]
//
// The DDR2 as rtl/gba_mem.v and layer2_gba.v lay it out (MultiCore's layout for a large SDK core): EWRAM at 0x01000000, the save memory at
// 0x01040000, the four frame buffers from 0x01C00000 (1 MiB apart, rows of 480 bytes back to back as
// the host's layer reads them: w * 2, w of app/desc.toml [video]), the image at 0x02000000. Reads come back 22..52
// ui_clk clocks after the command, in order; the e_ port is busy one clock in eight.
// --pad-test (with pad/make_pad.py's program, which shows KEYINPUT as the pixel at (0, 0)): after --frames frames every source of
// gba_pad alone, then nothing, each held 4 frames; the pixel must be KEYINPUT with exactly the expected bit clear (the register's layout
// from GBATEK, written here, not from gba_pad.v). --pad-swap swaps two expectations: the control, which must fail.
// --rtc-set (with --rtc): the cartridge clock's 8 bytes (hex: year, month, day, weekday, hour, minute, second, status) written through
// the core's clock port when the machine starts, as the app writes them. --rtc-test (with rtc/make_rtc.py's program, which shows the
// clock as read through the GPIO port as pixels 0-6 of line 0) prints after --frames frames the clock written, the machine clocks since,
// the clock as the core's port reads it and as the program read it; rtc/check_rtc.py judges them.
// --dump (G4): after the frames (and the picture, with --out) and a pause for the cache's writes, EWRAM (256 KiB), the save memory
// (128 KiB) and the last picture (240 x 160 RGB) into one file. Built with IDEAL (sim_gba.v), the bench answers the machine's ROM,
// EWRAM and save accesses itself, from the same DDR2 array, in the clock they are asked: the ideal memory G4 compares against.
// Exit 0 when the frames ran and the picture (with --out) was written or every pad case passed, 1 on a failed case, 2 on a usage or
// file error.
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include "Vsim_gba.h"
#include "verilated.h"

static std::vector<uint8_t> load(const char* path) {
    std::vector<uint8_t> v;
    FILE* f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "tb_gba: cannot read %s\n", path); exit(2); }
    uint8_t b[65536];
    size_t n;
    while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n);
    fclose(f);
    return v;
}

int main(int argc, char** argv) {
    const char *bios_path = nullptr, *rom_path = nullptr, *out = nullptr, *save_in = nullptr, *save_out = nullptr, *audio_path = nullptr;
    const char* dump = nullptr;
    int frames = 300;
    bool rtc = false, stats = false, detect = false, pad_test = false, pad_swap = false, rtc_test = false, rtc_set = false, pace_off = false;
    uint8_t rtc_bytes[8] = {0};
    int bk_type = 0, bk_size = 0, bk_auto = 0;
    uint32_t save_bytes = 0;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        auto next = [&]() -> const char* { if (i + 1 >= argc) { fprintf(stderr, "tb_gba: %s needs a value\n", a.c_str()); exit(2); } return argv[++i]; };
        if (a == "--bios") bios_path = next();
        else if (a == "--rom") rom_path = next();
        else if (a == "--frames") frames = atoi(next());
        else if (a == "--out") out = next();
        else if (a == "--save-in") save_in = next();
        else if (a == "--save-out") save_out = next();
        else if (a == "--audio") audio_path = next();
        else if (a == "--dump") dump = next();
        else if (a == "--rtc") rtc = true;
        else if (a == "--stats") stats = true;
        else if (a == "--save-detect") detect = true;
        else if (a == "--pad-test") pad_test = true;
        else if (a == "--pad-swap") pad_swap = true;
        else if (a == "--pace-off") pace_off = true;
        else if (a == "--rtc-test") rtc_test = true;
        else if (a == "--rtc-set") {
            unsigned v[8];
            if (sscanf(next(), "%x,%x,%x,%x,%x,%x,%x,%x", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7]) != 8) {
                fprintf(stderr, "tb_gba: --rtc-set needs 8 hex bytes, comma separated\n"); return 2;
            }
            for (int k = 0; k < 8; k++) rtc_bytes[k] = (uint8_t)v[k];
            rtc_set = true;
        }
        else if (a == "--save") {
            std::string s = next();
            if (s == "sram") { bk_type = 1; save_bytes = 32768; }
            else if (s == "flash64") { bk_type = 2; save_bytes = 65536; }
            else if (s == "flash128") { bk_type = 2; bk_size = 1; save_bytes = 131072; }
            else if (s == "eeprom") { bk_type = 3; bk_auto = 1; save_bytes = 8192; }
            else if (s == "eeprom512") { bk_type = 3; save_bytes = 512; }
            else if (s != "none") { fprintf(stderr, "tb_gba: --save %s?\n", s.c_str()); return 2; }
        } else if (a.rfind("+verilator", 0) == 0) {
        } else { fprintf(stderr, "tb_gba: unknown argument %s\n", a.c_str()); return 2; }
    }
    if (!bios_path || !rom_path) { fprintf(stderr, "tb_gba: --bios FILE and --rom FILE are required\n"); return 2; }
    std::vector<uint8_t> bios = load(bios_path), rom = load(rom_path);
    if (bios.size() != 16384) { fprintf(stderr, "tb_gba: the BIOS is %zu bytes, not 16384\n", bios.size()); return 2; }
    if (rom.empty() || rom.size() > (32u << 20)) { fprintf(stderr, "tb_gba: the image is %zu bytes\n", rom.size()); return 2; }

    Verilated::commandArgs(argc, argv);
    Vsim_gba* t = new Vsim_gba;
    FILE* audio = nullptr;
    if (audio_path && !(audio = fopen(audio_path, "wb"))) { fprintf(stderr, "tb_gba: cannot write %s\n", audio_path); return 2; }

    // the DDR2 from 0x01000000 to 0x03FFFFFF
    const uint32_t ddr_base = 0x01000000, ew_off = 0, save_off = 0x40000, fb_off = 0xC00000, rom_off = 0x1000000;
    std::vector<uint8_t> ddr(0x3000000, 0x00);
    memcpy(&ddr[rom_off], rom.data(), rom.size());
    memset(&ddr[save_off], 0xFF, 0x20000);
    if (save_in) {
        std::vector<uint8_t> s = load(save_in);
        // as the app: a cartridge the detection may turn into SRAM gets its file as far as the SRAM's size
        const uint32_t cap = detect && (bk_type == 3 || bk_type == 0) && save_bytes < 32768 ? 32768 : save_bytes;
        memcpy(&ddr[save_off], s.data(), s.size() < cap ? s.size() : cap);
    }

    t->run = 0; t->reset = 1; t->has_rtc = rtc; t->bk_type = bk_type; t->bk_size = bk_size; t->bk_auto = bk_auto; t->bk_detect = detect;
    t->rom_last = (uint32_t)rom.size() - 1;
    t->app_pad = 0; t->joy1 = 0; t->joy2 = 0; t->keys = 0; t->bios_we = 0; t->rtc_sel = 0; t->rtc_wr = 0; t->rtc_we = 0;
    t->ui_rst = 1; t->c_rdy = 1; t->c_rd_valid = 0; t->e_rdy = 1;

    struct Rd { uint64_t due; uint32_t addr; };
    std::vector<Rd> rq;
    uint64_t ui_cycle = 0, ddr_reads = 0, ddr_writes = 0, fb_writes = 0, cycle = 0, held = 0;
    uint32_t lcg = 12345;
    auto ddr_pre_edge = [&]() {
        t->eval();
        t->c_rd_valid = 0;
        if (!rq.empty() && ui_cycle >= rq.front().due) {
            uint32_t off = rq.front().addr * 2 - ddr_base;
            for (int i = 0; i < 4; i++) {
                uint32_t w = 0;
                for (int j = 0; j < 4; j++) w |= (uint32_t)(off + i * 4 + j < ddr.size() ? ddr[off + i * 4 + j] : 0xFF) << (8 * j);
                t->c_rd_data[i] = w;
            }
            t->c_rd_valid = 1;
            rq.erase(rq.begin());
        }
        // the e_ port: busy one clock in eight, as an arbiter would be; e_rdy is chosen for the coming edge first, so the model takes a
        // word exactly when the RTL sees it taken
        lcg = lcg * 1103515245u + 12345u;
        t->e_rdy = ((lcg >> 16) % 8) != 0;
        if (t->e_en && t->e_rdy) {
            uint32_t off = t->e_addr * 2 - ddr_base;
            for (int j = 0; j < 16; j++)
                if (!(t->e_wdf_mask >> j & 1) && off + j < ddr.size()) ddr[off + j] = (t->e_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
            fb_writes++;
        }
        if (t->c_en && t->c_rdy) {
            uint32_t a = t->c_addr;
            uint32_t off = a * 2 - ddr_base;
            if (off >= ddr.size()) { fprintf(stderr, "tb_gba: c_ port at 0x%08X, outside the DDR2 model\n", a * 2); exit(1); }
            if (t->c_cmd == 1) {
                lcg = lcg * 1103515245u + 12345u;
                uint64_t d = ui_cycle + 22 + (lcg >> 16) % 31;
                if (!rq.empty() && d <= rq.back().due) d = rq.back().due + 1;
                rq.push_back({d, a});
                ddr_reads++;
            } else {
                if ((t->save_found & 0x80) && save_bytes < 32768) save_bytes = 32768;   // the game switched to SRAM: the app's size
                if (off < 0x40000 + 0x20000 && off >= 0x40000 + save_bytes && save_bytes)
                    fprintf(stderr, "tb_gba: a save write at 0x%08X, past the save memory\n", a * 2);
                for (int j = 0; j < 16; j++)
                    if (!(t->c_wdf_mask >> j & 1)) ddr[off + j] = (t->c_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
                ddr_writes++;
            }
        }
    };
    // both clocks: the raw 18.44 MHz (rtl/gba_clk.v) and ui_clk's 75 MHz, in picoseconds
    const uint64_t m_half = 27115, ui_half = 6667;
    uint64_t t_m = 0, t_ui = 0;
#ifdef IDEAL
    // the ideal memories: before the machine's edge, an EWRAM or save access in its second clock is written or read; after it, the ROM
    // halfword asked in the clock before (past the image: its address's low 16 bits, as gba_mem reads it)
    const uint32_t rom_last = (uint32_t)rom.size() - 1;
    auto ideal_pre_edge = [&]() {
        t->eval();
        if (t->i_es) {
            uint32_t o = ew_off + 2 * t->i_ea;
            if (t->i_ewe) {
                if (t->i_est & 1) ddr[o] = t->i_ewd & 0xFF;
                if (t->i_est & 2) ddr[o + 1] = t->i_ewd >> 8;
            } else t->i_ew_rdata = ddr[o] | ddr[o + 1] << 8;
        }
        if (t->i_bs) {
            uint32_t o = save_off + t->i_ba;
            if (t->i_bwe) ddr[o] = t->i_bwd; else t->i_bk_rdata = ddr[o];
        }
    };
    auto ideal_post_edge = [&]() {
        uint32_t q = t->i_rom_q;
        t->i_rom_data = 2 * q > rom_last ? q & 0xFFFF : ddr[rom_off + 2 * q] | ddr[rom_off + 2 * q + 1] << 8;
        t->eval();
    };
#else
    auto ideal_pre_edge = []() {};
    auto ideal_post_edge = []() {};
#endif
    auto tick = [&]() {
        for (;;) {
            uint64_t tn = t_m < t_ui ? t_m : t_ui;
            bool m_rise = t_m == tn && !t->clock, ui_rise = t_ui == tn && !t->ui_clk;
            if (ui_rise) ddr_pre_edge();
            if (m_rise) ideal_pre_edge();
            if (t_ui == tn) { t->ui_clk = !t->ui_clk; t_ui += ui_half; if (t->ui_clk) ui_cycle++; }
            if (t_m == tn) { t->clock = !t->clock; t_m += m_half; }
            t->eval();
            if (m_rise) { ideal_post_edge(); cycle++; return; }
        }
    };
    for (int i = 0; i < 4; i++) tick();
    t->ui_rst = 0;
    for (int i = 0; i < 300; i++) tick();
    // the BIOS, a byte a clock, as the app writes it through gba_regs
    for (size_t i = 0; i < bios.size(); i++) { t->bios_we = 1; t->bios_waddr = (uint32_t)i; t->bios_wdata = bios[i]; tick(); }
    t->bios_we = 0;
    for (int i = 0; i < 16; i++) tick();
    if (t->cache_busy) { for (int i = 0; i < 20000 && t->cache_busy; i++) tick(); }
    t->pace_off = pace_off;
    t->reset = 0; t->run = 1;
    uint64_t rtc_at = 0;
    if (rtc_set) {
        // as the app does through gba_regs: select 0 date, select 1 time, each word with one write pulse
        for (int sel = 0; sel < 2; sel++) {
            t->rtc_sel = sel;
            t->rtc_wr = rtc_bytes[4 * sel] | rtc_bytes[4 * sel + 1] << 8 | rtc_bytes[4 * sel + 2] << 16 | (uint32_t)rtc_bytes[4 * sel + 3] << 24;
            t->rtc_we = 1; tick(); t->rtc_we = 0; tick();
        }
        rtc_at = cycle;
    }

    int frame_no = 0;
    bool last_vb = false, last_au = false, fb_wait = false;
    uint64_t au_samples = 0, pace_ticks = 0, m_clocks = 0, au_pulses = 0, pace_cycles = 0;
    uint8_t fb_latest0 = 0;
    uint64_t save_writes = 0;
    const uint64_t limit = (uint64_t)(frames + 30 + (pad_test ? 4 * 30 : 0)) * 280896 * 3;
    std::vector<uint8_t> frame(240 * 160 * 3, 0);
    bool done = false;
    // the pad cases: the source, and the KEYINPUT bit it must clear (b0 A, b1 B, b2 Select, b3 Start, b4 Right, b5 Left, b6 Up, b7 Down,
    // b8 R, b9 L); joystick lines: b0 up, b1 down, b2 left, b3 right, b4 fire; keys: the C64 matrix index col * 8 + row
    struct PadCase { const char* name; int app, joy1, joy2, key, bit; };
    std::vector<PadCase> pads = {
        { "app A", 1 << 0, 0, 0, -1, 0 }, { "app B", 1 << 1, 0, 0, -1, 1 }, { "app Select", 1 << 2, 0, 0, -1, 2 },
        { "app Start", 1 << 3, 0, 0, -1, 3 }, { "app Up", 1 << 4, 0, 0, -1, 6 }, { "app Down", 1 << 5, 0, 0, -1, 7 },
        { "app Left", 1 << 6, 0, 0, -1, 5 }, { "app Right", 1 << 7, 0, 0, -1, 4 }, { "app L", 1 << 8, 0, 0, -1, 9 },
        { "app R", 1 << 9, 0, 0, -1, 8 },
        { "joy1 up", 0, 1, 0, -1, 6 }, { "joy1 down", 0, 2, 0, -1, 7 }, { "joy1 left", 0, 4, 0, -1, 5 }, { "joy1 right", 0, 8, 0, -1, 4 },
        { "joy1 fire", 0, 16, 0, -1, 0 },
        { "joy2 up", 0, 0, 1, -1, 6 }, { "joy2 down", 0, 0, 2, -1, 7 }, { "joy2 left", 0, 0, 4, -1, 5 }, { "joy2 right", 0, 0, 8, -1, 4 },
        { "joy2 fire", 0, 0, 16, -1, 0 },
        { "Space", 0, 0, 0, 60, 1 }, { "key A", 0, 0, 0, 10, 9 }, { "key S", 0, 0, 0, 13, 8 }, { "F3", 0, 0, 0, 5, 2 },
        { "F1", 0, 0, 0, 4, 3 }, { "nothing", 0, 0, 0, -1, -1 },
    };
    if (pad_swap) std::swap(pads[0].bit, pads[1].bit);
    size_t pad_i = 0;
    int pad_wait = 0, pad_bad = 0;
    auto pad_set = [&](const PadCase& c) {
        t->app_pad = c.app; t->joy1 = c.joy1; t->joy2 = c.joy2;
        t->keys = c.key < 0 ? 0 : (uint64_t)1 << c.key;
    };
    while (cycle < limit && !done) {
        tick();
        if (t->stalled) held++;
        pace_cycles++;
        if (t->pace_tick) pace_ticks++;
        if (t->enable) m_clocks++;
        if (t->au_valid && !last_au) au_pulses++;
        if (t->bk_write) save_writes++;
        if (audio && t->au_valid && !last_au) {
            int16_t s[2] = { (int16_t)t->au_l, (int16_t)t->au_r };
            fwrite(s, 2, 2, audio);
            au_samples++;
        }
        last_au = t->au_valid;
        if (t->ppu_vblank && !last_vb) {
            frame_no++;
            if (pad_test && frame_no >= frames) {
                if (frame_no == frames) { pad_set(pads[0]); pad_wait = 4; }
                else if (--pad_wait == 0) {
                    const uint8_t* b = &ddr[fb_off + (t->fb_latest & 3) * 0x100000];
                    uint16_t c = b[0] | b[1] << 8;
                    unsigned got = ((c >> 11) | ((c >> 6) & 31) << 5) & 0x3FF;
                    unsigned want = pads[pad_i].bit < 0 ? 0x3FF : 0x3FF & ~(1u << pads[pad_i].bit);
                    bool ok = got == want;
                    if (!ok) pad_bad++;
                    printf("%s pad %-10s KEYINPUT %03X (expected %03X)\n", ok ? "pass" : "FAIL", pads[pad_i].name, got, want);
                    if (++pad_i == pads.size()) done = true;
                    else { pad_set(pads[pad_i]); pad_wait = 4; }
                }
            } else if (frame_no == frames && rtc_test) {
                const uint8_t* b = &ddr[fb_off + (t->fb_latest & 3) * 0x100000];
                uint8_t prog[7], reg[8];
                for (int k = 0; k < 7; k++) {
                    uint16_t c = b[2 * k] | b[2 * k + 1] << 8;
                    prog[k] = (uint8_t)((c >> 11) | ((c >> 6) & 31) << 5);
                }
                const uint64_t elapsed = cycle - rtc_at;
                for (int sel = 0; sel < 2; sel++) {
                    t->rtc_sel = sel; tick();
                    for (int k = 0; k < 4; k++) reg[4 * sel + k] = (uint8_t)(t->rtc_rd >> (8 * k));
                }
                printf("rtc set");
                for (int k = 0; k < 8; k++) printf(" %02x", rtc_bytes[k]);
                printf(" clocks %llu register", (unsigned long long)elapsed);
                for (int k = 0; k < 8; k++) printf(" %02x", reg[k]);
                printf(" program");
                for (int k = 0; k < 7; k++) printf(" %02x", prog[k]);
                printf("\n");
                done = true;
            } else if (frame_no == frames) {
                if (!out) done = true;
                else { fb_wait = true; fb_latest0 = t->fb_latest; }
            }
        }
        last_vb = t->ppu_vblank;
        if (fb_wait && t->fb_latest != fb_latest0 && (t->fb_latest & 0x80)) {
            const uint8_t* b = &ddr[fb_off + (t->fb_latest & 3) * 0x100000];
            for (int y = 0; y < 160; y++)
                for (int x = 0; x < 240; x++) {
                    uint16_t c = b[y * 480 + x * 2] | b[y * 480 + x * 2 + 1] << 8;
                    uint8_t* p = &frame[(y * 240 + x) * 3];
                    int r = c >> 11, g = (c >> 6) & 31, bl = c & 31;
                    p[0] = (r << 3) | (r >> 2); p[1] = (g << 3) | (g >> 2); p[2] = (bl << 3) | (bl >> 2);
                }
            FILE* f = fopen(out, "wb");
            if (!f) { fprintf(stderr, "tb_gba: cannot write %s\n", out); return 2; }
            fprintf(f, "P6\n240 160\n255\n");
            fwrite(frame.data(), 1, frame.size(), f);
            fclose(f);
            done = true;
        }
    }
    if (audio) {
        fclose(audio);
        fprintf(stderr, "tb_gba: audio %llu samples in %llu machine clocks\n", (unsigned long long)au_samples, (unsigned long long)m_clocks);
    }
    // the pacing (spec G13; run.sh pace judges it): raw clocks, the clocks it granted, the machine's clocks, the filter's samples, the debt
    fprintf(stderr, "tb_gba: pace raw %llu granted %llu machine %llu samples %llu lag_max %u held %llu\n", (unsigned long long)pace_cycles,
            (unsigned long long)pace_ticks, (unsigned long long)m_clocks, (unsigned long long)au_pulses, (unsigned)t->lag_max,
            (unsigned long long)held);
    const uint8_t save_found = t->save_found;           // before the idle below: run = 0 resets the machine, and the detection with it
    if ((save_found & 0x80) && save_bytes < 32768) save_bytes = 32768;
    if ((save_out && save_bytes) || dump) {
        // the save memory as the app's writer reads it, EWRAM as the DDR2 holds it: after the cache's writes, so idle a while first
        t->run = 0;
        for (int i = 0; i < 20000; i++) tick();
    }
    if (dump) {
        FILE* f = fopen(dump, "wb");
        if (!f) { fprintf(stderr, "tb_gba: cannot write %s\n", dump); return 2; }
        fwrite(&ddr[ew_off], 1, 0x40000, f);
        fwrite(&ddr[save_off], 1, 0x20000, f);
        fwrite(frame.data(), 1, frame.size(), f);
        fclose(f);
    }
    if (save_out && save_bytes) {
        FILE* f = fopen(save_out, "wb");
        if (!f) { fprintf(stderr, "tb_gba: cannot write %s\n", save_out); return 2; }
        fwrite(&ddr[save_off], 1, save_bytes, f);
        fclose(f);
    }
    if (stats)
        fprintf(stderr, "tb_gba: clocks %llu, frames %d, held %llu (%.2f%%), ROM line misses %u, EWRAM line misses %u, DDR2 reads %llu writes %llu, "
                "save writes %llu, save type 0x%02X, frame buffer lines overrun %u\n", (unsigned long long)cycle, frame_no, (unsigned long long)held,
                cycle ? 100.0 * held / cycle : 0.0, t->rom_misses, t->ew_misses, (unsigned long long)ddr_reads, (unsigned long long)ddr_writes,
                (unsigned long long)save_writes, save_found, t->fb_over);
    if (!done) { fprintf(stderr, "tb_gba: %d of %d frames in the clock limit\n", frame_no, frames); return 1; }
    if (pad_test && pad_bad) { printf("tb_gba: %d pad case(s) failed\n", pad_bad); return 1; }
    delete t;
    return 0;
}
