// SPDX-License-Identifier: CERN-OHL-S-2.0
// The bench of the Game Boy machine (sim_gb.v): a cartridge image, its memory with a latency in machine clocks, the picture as PPM
// files, the Mooneye registers. Built and run by sim/run.sh.
//
//   tb_gb --rom FILE [--mode auto|dmg|cgb] [--latency N] [--frames N] [--dump-frame N --out FILE.ppm] [--mooneye]
//         [--boot-dmg FILE] [--boot-cgb FILE] [--stats] [--pad-test [--pad-swap]] [--audio FILE (s16le stereo at 48 kHz, the filter chain's output)]
//
// Exit: 0 pass (Mooneye registers 3/5/8/13/21/34) or done, 1 fail (registers 0x42), 2 timeout or error.
#include "Vsim_gb.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

static std::vector<uint8_t> load(const char* path) {
    FILE* f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "tb_gb: cannot open %s\n", path); exit(2); }
    std::vector<uint8_t> v;
    uint8_t buf[65536];
    size_t n;
    while ((n = fread(buf, 1, sizeof buf, f)) > 0) v.insert(v.end(), buf, buf + n);
    fclose(f);
    return v;
}

struct Cart {
    int mbc = 0;            // MbcType: 0 none, 1 MBC1, 2 MBC2, 3 MBC3, 4 MBC5
    bool ram = false, rtc = false, cgb = false;
    std::vector<uint8_t> rom, sram;
};

// The cartridge header (0x0143 CGB flag, 0x0147 type, 0x0149 RAM size): the same table as the app's (app/lib/gameboy.cc).
static Cart header(std::vector<uint8_t> rom) {
    Cart c;
    if (rom.size() < 0x150) { fprintf(stderr, "tb_gb: the image is shorter than its header\n"); exit(2); }
    uint8_t t = rom[0x147];
    switch (t) {
        case 0x00: break;
        case 0x01: c.mbc = 1; break;
        case 0x02: case 0x03: c.mbc = 1; c.ram = true; break;
        case 0x05: case 0x06: c.mbc = 2; c.ram = true; break;
        case 0x08: case 0x09: c.ram = true; break;
        case 0x0F: c.mbc = 3; c.rtc = true; break;
        case 0x10: c.mbc = 3; c.rtc = true; c.ram = true; break;
        case 0x11: c.mbc = 3; break;
        case 0x12: case 0x13: c.mbc = 3; c.ram = true; break;
        case 0x19: case 0x1C: c.mbc = 4; break;
        case 0x1A: case 0x1B: case 0x1D: case 0x1E: c.mbc = 4; c.ram = true; break;
        default: fprintf(stderr, "tb_gb: cartridge type 0x%02X is not one of MBC1, MBC2, MBC3, MBC5\n", t); exit(2);
    }
    static const size_t ram_sizes[] = {0, 2048, 8192, 32768, 131072, 65536};
    size_t rs = rom[0x149] < 6 ? ram_sizes[rom[0x149]] : 0;
    if (c.mbc == 2) rs = 512;
    if (c.ram && rs == 0) c.ram = false;
    c.cgb = (rom[0x143] & 0x80) != 0;
    size_t p = 32768;
    while (p < rom.size()) p <<= 1;
    rom.resize(p, 0xFF);
    c.rom = rom;
    c.sram.assign(rs ? rs : 1, 0xFF);
    return c;
}

int main(int argc, char** argv) {
    const char *rom_path = nullptr, *out = nullptr, *boot_dmg = nullptr, *boot_cgb = nullptr;
    std::string mode = "auto";
    int latency = 1, frames = 600, dump_frame = -1;
    bool mooneye = false, stats = false, correct = false;
    const char* audio_path = nullptr;
    bool pad_test = false, pad_swap = false;
    FILE* audio = nullptr;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        auto next = [&]() -> const char* { if (i + 1 >= argc) { fprintf(stderr, "tb_gb: %s needs a value\n", a.c_str()); exit(2); } return argv[++i]; };
        if (a == "--rom") rom_path = next();
        else if (a == "--mode") mode = next();
        else if (a == "--latency") latency = atoi(next());
        else if (a == "--frames") frames = atoi(next());
        else if (a == "--dump-frame") dump_frame = atoi(next());
        else if (a == "--out") out = next();
        else if (a == "--mooneye") mooneye = true;
        else if (a == "--boot-dmg") boot_dmg = next();
        else if (a == "--boot-cgb") boot_cgb = next();
        else if (a == "--stats") stats = true;
        else if (a == "--correct") correct = true;
        else if (a == "--audio") audio_path = next();
        else if (a == "--pad-test") pad_test = true;
        else if (a == "--pad-swap") pad_swap = true;
        else if (a[0] == '+') {}
        else { fprintf(stderr, "tb_gb: unknown argument %s\n", a.c_str()); return 2; }
    }
    if (!rom_path || latency < 0) { fprintf(stderr, "tb_gb: --rom FILE is required, --latency 0 or more\n"); return 2; }
    Cart cart = header(load(rom_path));
    bool cgb = mode == "cgb" || (mode == "auto" && cart.cgb);
    size_t rom_mask = cart.rom.size() - 1, ram_mask = cart.sram.size() - 1;

    Verilated::commandArgs(argc, argv);
    Vsim_gb* t = new Vsim_gb;
    if (audio_path && !(audio = fopen(audio_path, "wb"))) { fprintf(stderr, "tb_gb: cannot write %s\n", audio_path); return 2; }
    bool last_au = false;
    t->is_cgb = cgb; t->has_rtc = cart.rtc; t->has_ram = cart.ram; t->mbc_type = cart.mbc;
    t->app_pad = 0; t->joy1 = 0; t->joy2 = 0; t->keys = 0; t->run = 0; t->reset = 1; t->mem_valid = 0; t->mem_rdata = 0xFF; t->boot_we = 0;
    t->rom_mask = cart.rom.size() - 1; t->ram_mask = cart.sram.size() - 1;
    uint64_t cycle = 0;
#ifdef CARTMEM
    // the DDR2: a flat image of 0x01000000..0x0181FFFF (ROM at 0x01000000, cartridge RAM at 0x01800000), as the app lays it out
    const uint32_t ddr_base = 0x01000000, rom_off = 0, ram_off = 0x800000;
    std::vector<uint8_t> ddr(0x820000, 0xFF);
    memcpy(&ddr[rom_off], cart.rom.data(), cart.rom.size());
    memcpy(&ddr[ram_off], cart.sram.data(), cart.sram.size());
    // the frame buffers: 0x01D00000, four of 1 MiB (gb_fbw from gb_video, as layer2_gameboy.v; rows of 320 bytes back to
    // back, as the host's layer reads them: w * 2, w of app/desc.toml [video])
    const uint32_t fb_base = 0x01D00000;
    std::vector<uint8_t> fb(0x400000, 0);
    uint64_t fb_writes = 0;
    t->ui_rst = 1; t->c_rdy = 1; t->c_rd_valid = 0; t->e_rdy = 1; t->correct = correct;
    struct Rd { uint64_t due; uint32_t addr; };
    std::vector<Rd> rq;                                   // reads in flight, in order
    uint64_t ui_cycle = 0, ddr_reads = 0, ddr_writes = 0;
    uint32_t lcg = 12345;
    // one ui_clk clock of the model: reads come back 22..52 clocks (293..693 ns) after the command, in order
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
        if (getenv("TB_DDR") && ui_cycle < (uint64_t)atoi(getenv("TB_DDR")) && (t->c_en || t->c_rd_valid))
            fprintf(stderr, "u%llu en%d cmd%d addr%07X rdv%d busy%d\n", (unsigned long long)ui_cycle, t->c_en, t->c_cmd, t->c_addr, t->c_rd_valid, t->cache_busy);
        // the e_ port: busy one clock in eight, as an arbiter would be; e_rdy is chosen for the coming edge first, so the model takes a
        // word exactly when the RTL sees it taken
        lcg = lcg * 1103515245u + 12345u;
        t->e_rdy = ((lcg >> 16) % 8) != 0;
        if (t->e_en && t->e_rdy) {
            uint32_t off = t->e_addr * 2 - fb_base;
            for (int j = 0; j < 16; j++)
                if (!(t->e_wdf_mask >> j & 1) && off + j < fb.size()) fb[off + j] = (t->e_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
            fb_writes++;
        }
        if (t->c_en && t->c_rdy) {
            uint32_t a = t->c_addr;
            if (t->c_cmd == 1) {
                lcg = lcg * 1103515245u + 12345u;
                uint64_t lat = 22 + (lcg >> 16) % 31;
                uint64_t d = ui_cycle + lat;
                if (!rq.empty() && d <= rq.back().due) d = rq.back().due + 1;
                rq.push_back({d, a});
                ddr_reads++;
            } else {
                uint32_t off = a * 2 - ddr_base;
                for (int j = 0; j < 16; j++)
                    if (!(t->c_wdf_mask >> j & 1)) ddr[off + j] = (t->c_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
                ddr_writes++;
            }
        }
    };
    // both clocks: the machine's 8.3886 MHz and ui_clk's 75 MHz, in picoseconds
    const uint64_t gb_half = 59605, ui_half = 6667;
    uint64_t t_gb = 0, t_ui = 0;
    auto step = [&](bool gb_edge_wanted) {   // advance to the next rising edge of the machine's clock, running ui_clk on the way
        for (;;) {
            uint64_t tn = t_gb < t_ui ? t_gb : t_ui;
            bool gb_rise = t_gb == tn && !t->clock, ui_rise = t_ui == tn && !t->ui_clk;
            if (ui_rise) ddr_pre_edge();
            if (t_ui == tn) { t->ui_clk = !t->ui_clk; t_ui += ui_half; if (t->ui_clk) ui_cycle++; }
            if (t_gb == tn) { t->clock = !t->clock; t_gb += gb_half; }
            t->eval();
            if (gb_rise) { cycle++; return; }
            (void)gb_edge_wanted;
        }
    };
    auto tick = [&]() { step(true); };
    // the cache clears its tags after ui_rst
    for (int i = 0; i < 4; i++) tick();
    t->ui_rst = 0;
    for (int i = 0; i < 300; i++) tick();
#else
    auto tick = [&]() { t->clock = 0; t->eval(); t->clock = 1; t->eval(); cycle++; };
#endif

    // the user's boot ROM files over SameBoy's (the app does the same through the write port)
    auto boot_write = [&](const char* path, int base, size_t want) {
        std::vector<uint8_t> b = load(path);
        if (b.size() != want) { fprintf(stderr, "tb_gb: %s is %zu bytes, not %zu\n", path, b.size(), want); exit(2); }
        for (size_t i = 0; i < b.size(); i++) { t->boot_we = 1; t->boot_waddr = base + i; t->boot_wdata = b[i]; tick(); }
        t->boot_we = 0;
    };
    if (boot_dmg) boot_write(boot_dmg, 0, 256);
    if (boot_cgb) boot_write(boot_cgb, 256, 2304);
    for (int i = 0; i < 16; i++) tick();
    t->reset = 0; t->run = 1;

    // the cartridge memory (without CARTMEM): a request seen in clock c is answered in clock c + latency
    bool pending = false; uint64_t due = 0; uint8_t answer = 0xFF;
    uint64_t requests = 0, stall_clocks = 0, enabled_clocks = 0;
    // the picture
    std::vector<uint8_t> frame(160 * 144 * 3, 0);
    int x = 0, y = 0, frame_no = 0; bool last_hb = false, last_vb = false;
    const uint64_t frame_clocks = 140448;                 // 70224 dots of 4 MHz on the 8 MHz clock
    const uint64_t limit = cycle + (uint64_t)frames * frame_clocks;
    int result = 2;
    // S9 (--pad-test, with sim/pad/pad.asm): every source of gb_pad alone, then nothing; the program keeps reading FF00 into B (D-pad
    // selected), C (buttons selected), D (none selected) and sets E = 0x5A once it runs. The expected bits come from spec D8 and the
    // Game Boy's P1 register (Pan Docs), written here, not from gb_pad.v. --pad-swap swaps two expectations: the control, must fail.
    struct PadCase { const char* name; int src, bit; int dpad, btn; };   // src 0 app, 1 joy1, 2 joy2, 3 keys; dpad/btn: the P1 bit (0-3) or -1
    std::vector<PadCase> pads = {
        {"app A", 0, 0, -1, 0}, {"app B", 0, 1, -1, 1}, {"app Select", 0, 2, -1, 2}, {"app Start", 0, 3, -1, 3},
        {"app Up", 0, 4, 2, -1}, {"app Down", 0, 5, 3, -1}, {"app Left", 0, 6, 1, -1}, {"app Right", 0, 7, 0, -1},
        {"joy1 up", 1, 0, 2, -1}, {"joy1 down", 1, 1, 3, -1}, {"joy1 left", 1, 2, 1, -1}, {"joy1 right", 1, 3, 0, -1}, {"joy1 fire", 1, 4, -1, 0},
        {"joy2 up", 2, 0, 2, -1}, {"joy2 down", 2, 1, 3, -1}, {"joy2 left", 2, 2, 1, -1}, {"joy2 right", 2, 3, 0, -1}, {"joy2 fire", 2, 4, -1, 0},
        {"Space", 3, 60, -1, 1}, {"F3", 3, 5, -1, 2}, {"F1", 3, 4, -1, 3},
        {"nothing", -1, 0, -1, -1},
    };
    if (pad_swap) std::swap(pads[0].btn, pads[1].btn);
    size_t pad_i = 0; uint64_t pad_due = 0; int pad_fails = 0; bool pad_running = false;

#ifdef CARTMEM
    bool fb_wait = false; uint8_t fb_latest0 = 0;
#endif
    auto dump = [&](const char* path) {
        FILE* f = fopen(path, "wb");
        if (!f) { fprintf(stderr, "tb_gb: cannot write %s\n", path); exit(2); }
        fprintf(f, "P6\n160 144\n255\n");
        fwrite(frame.data(), 1, frame.size(), f);
        fclose(f);
    };

    while (cycle < limit) {
        // inputs of this clock, then the values the next rising edge takes
#ifndef CARTMEM
        if (latency > 0) t->mem_valid = 0;
        if (pending && cycle >= due) { t->mem_valid = 1; t->mem_rdata = answer; pending = false; }
        t->clock = 0;
#endif
        t->eval();
        if (t->mem_enable) {
            requests++;
#ifndef CARTMEM
            uint32_t a = t->mem_addr;
            if (t->mem_rom) answer = cart.rom[a & rom_mask];
            else if (t->mem_write) { cart.sram[a & ram_mask] = t->mem_wdata; answer = t->mem_wdata; }
            else answer = cart.sram[a & ram_mask];
            pending = true; due = cycle + latency;
            if (latency == 0) {                  // Game Bub's own bench (fpga/sim/gb): the data in the clock of the request, valid held high
                t->mem_rdata = answer; t->mem_valid = 1; pending = false; t->eval();
            }
#endif
        }
        if (getenv("TB_TRACE") && cycle < (uint64_t)atoi(getenv("TB_TRACE")))
            fprintf(stderr, "c%llu en%d st%d req%d rom%d a%06X pc%04X\n", (unsigned long long)cycle, t->enable, t->stalled,
                    t->mem_enable, t->mem_rom, t->mem_addr, t->pc);
        if (audio && t->au_valid && !last_au) {              // one stereo sample per rising edge of the filter chain's strobe
            int16_t s[2] = {(int16_t)t->au_l, (int16_t)t->au_r};
            fwrite(s, sizeof s, 1, audio);
        }
        last_au = t->au_valid;
        if (t->stalled) stall_clocks++;
        if (t->enable) enabled_clocks++;
        // picture
        if (t->pixel_valid && t->enable && x < 160 && y < 144) {
            uint8_t* p = &frame[(y * 160 + x) * 3];
            if (cgb) {
                uint16_t c = t->pixel;
                int r = c & 31, g = (c >> 5) & 31, b = (c >> 10) & 31;
                p[0] = (r << 3) | (r >> 2); p[1] = (g << 3) | (g >> 2); p[2] = (b << 3) | (b >> 2);
            } else {
                static const uint8_t grey[4] = {0x00, 0x55, 0xAA, 0xFF};   // dmgColor.color is the inverted shade: 3 = white (Ppu.scala)
                p[0] = p[1] = p[2] = grey[t->dmg_color & 3];
            }
            x++;
        }
        bool hb = t->hblank, vb = t->vblank;
        if (hb && !last_hb && x > 0) { x = 0; y++; }
        if (vb && !last_vb) {
            frame_no++;
#ifdef CARTMEM
            // the board's picture: wait for the frame writer's next complete frame, then read that buffer from the DDR2 model
            if (frame_no == dump_frame && out) { fb_wait = true; fb_latest0 = t->fb_latest; }
#else
            if (frame_no == dump_frame && out) { dump(out); if (!mooneye) { result = 0; break; } }
#endif
            x = 0; y = 0;
        }
#ifdef CARTMEM
        if (fb_wait && t->fb_latest != fb_latest0 && (t->fb_latest & 0x80)) {
            const uint8_t* b = &fb[(t->fb_latest & 3) * 0x100000];
            for (int yy = 0; yy < 144; yy++)
                for (int xx = 0; xx < 160; xx++) {
                    uint16_t c = b[yy * 320 + xx * 2] | b[yy * 320 + xx * 2 + 1] << 8;
                    uint8_t* p = &frame[(yy * 160 + xx) * 3];
                    int r = c >> 11, g = (c >> 6) & 31, bl = c & 31;
                    p[0] = (r << 3) | (r >> 2); p[1] = (g << 3) | (g >> 2); p[2] = (bl << 3) | (bl >> 2);
                    if (!cgb && (c == 0x0000 || c == 0x52AA || c == 0xAD55 || c == 0xFFFF))   // the grey palette back to its bytes
                        p[0] = p[1] = p[2] = c == 0 ? 0x00 : c == 0x52AA ? 0x55 : c == 0xAD55 ? 0xAA : 0xFF;
                }
            dump(out);
            if (stats) fprintf(stderr, "tb_gb: frame buffer %d, %llu e_ writes, %u lines overrun\n", t->fb_latest & 3,
                               (unsigned long long)fb_writes, t->fb_over);
            if (!mooneye) { result = 0; break; }
            fb_wait = false;
        }
#endif
        last_hb = hb; last_vb = vb;
        if (pad_test && (cycle % 4096) == 0) {
            uint64_t r = t->regs;
            int B = r >> 56 & 255, C = r >> 48 & 255, D = r >> 40 & 255, E = r >> 32 & 255;
            if (!pad_running && E == 0x5A) { pad_running = true; pad_due = cycle + 200000; }
            if (pad_running && cycle >= pad_due) {
                if (pad_i > 0) {                          // check the case set 200000 clocks ago (8 frames of the program's loop and more)
                    const PadCase& c = pads[pad_i - 1];
                    int wb = 0x0F & ~(c.dpad >= 0 ? 1 << c.dpad : 0), wc = 0x0F & ~(c.btn >= 0 ? 1 << c.btn : 0);
                    bool ok = (B & 0x3F) == (0x20 | wb) && (C & 0x3F) == (0x10 | wc) && (D & 0x3F) == 0x3F;
                    fprintf(stderr, "%s pad %-11s B %02X C %02X D %02X\n", ok ? "pass" : "FAIL", c.name, B, C, D);
                    pad_fails += !ok;
                }
                t->app_pad = 0; t->joy1 = 0; t->joy2 = 0; t->keys = 0;
                if (pad_i == pads.size()) { result = pad_fails ? 1 : 0; break; }
                const PadCase& c = pads[pad_i++];
                if (c.src == 0) t->app_pad = 1 << c.bit;
                if (c.src == 1) t->joy1 = 1 << c.bit;
                if (c.src == 2) t->joy2 = 1 << c.bit;
                if (c.src == 3) t->keys = 1ULL << c.bit;
                pad_due = cycle + 200000;
            }
        }
        // Mooneye: B C D E H L = 3 5 8 13 21 34 (pass) or all 0x42 (fail)
        if (mooneye && (cycle % 4096) == 0) {
            uint64_t r = t->regs >> 16;          // B C D E H L
            if (r == 0x0305080D1522ULL) { result = 0; break; }
            if (r == 0x424242424242ULL) { result = 1; break; }
            if (getenv("TB_REGS") && (cycle % (4096 * 256)) == 0) fprintf(stderr, "c%llu pc %04X regs %016llX\n", (unsigned long long)cycle, t->pc, (unsigned long long)t->regs);
        }
#ifdef CARTMEM
        step(true);
#else
        t->clock = 1; t->eval(); cycle++;
#endif
    }
#ifdef CARTMEM
    if (stats || result == 2)
        fprintf(stderr, "tb_gb: DDR2 reads %llu, writes %llu, cache misses %u\n", (unsigned long long)ddr_reads,
                (unsigned long long)ddr_writes, t->cache_misses);
#endif
    if (stats || result == 2)
        fprintf(stderr, "tb_gb: %s clocks %llu, frames %d, requests %llu, held %llu (%.2f%%), pc %04X\n",
                result == 0 ? "pass" : result == 1 ? "FAIL" : "timeout", (unsigned long long)cycle, frame_no,
                (unsigned long long)requests, (unsigned long long)stall_clocks, cycle ? 100.0 * stall_clocks / cycle : 0.0, t->pc);
    t->final();
    if (audio) fclose(audio);
    delete t;
    return result;
}
