// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
// What this file fixes: a picture of W x H = 352 x 200 RGB565 pixels, rows of W x 2 bytes packed (the host's stride, the same numbers as app/desc.toml [video] w and h
// and the frame writer's COLS and LINES).
//
// The code of the example core (the library `example` of app/sdk.toml, the hooks desc.toml names): the core hooks, one operation and one state.
//   example.save     the picture on the screen as a BMP file shot_NNN.bmp in the core's folder (cores/example/ beside the .cor, on the USB stick
//                    or the SD card it was started from): file access through the base (svc fs), the frame buffer through the DDR2 window (svc io)
//   example.frames   the frame counter of the gateware (INFO, 0x0A8): it rises while the picture runs and stands while the menu has it frozen
// Both are reachable over the network as every operation of the app is (the base's REST service: GET /v1/state, POST /v1/ops).
// The registers are named by the driver table the SDK generates from gateware.toml (DRV_<block>_<property>_ADDR), relative to the core window.
#include <stddef.h>
#include <stdint.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "drvtab.h"
#include "bmp.h"

namespace {

const LibApi *g_api;

enum { W = 352, H = 200, ROW = W * 2, DDR_WINDOW = 0x01000000 };
uint8_t g_file[BMP565_HEADER + ROW * H];
char g_frames[16];

uint32_t reg(uint32_t addr) { return addr - DRV_ident_ADDR; }

uint32_t rd32(uint32_t addr)
{
    uint32_t v = 0;
    for (int i = 3; i >= 0; i--) {
        v = (v << 8) | g_api->io->rd(reg(addr) + (uint32_t)i);
    }
    return v;
}

int fail(OpOut &o, const char *why)
{
    int p = 0;
    str_add(o.msg, o.msglen, &p, why);
    return OPE_FAILED;
}

int save(CoreCtx *, const OpArgs &, OpOut &o)
{
    if (!g_api->io || !g_api->ctx || !g_api->fs) {
        return fail(o, "No register window or file service");
    }
    const uint8_t latest = g_api->io->rd(reg(DRV_video_fb_latest_ADDR));
    if (!(latest & 0x80)) {
        return fail(o, "No complete frame yet");
    }
    const uint32_t base = rd32(DRV_video_fb_base_ADDR), stride = rd32(DRV_video_fb_stride_ADDR);
    if (base < DDR_WINDOW) {
        return fail(o, "The frame buffer lies below the DDR2 window");
    }
    const uint32_t off = base - DDR_WINDOW + (latest & 3u) * stride;
    const uint32_t size = bmp565_header(g_file, W, H);
    for (int y = 0; y < H; y++) {
        g_api->io->ddr_read(off + (uint32_t)y * ROW, g_file + BMP565_HEADER + (H - 1 - y) * ROW, ROW);
    }
    char dir[200], path[240];
    if (!g_api->ctx->core_folder(nullptr, dir, sizeof dir)) {
        return fail(o, "Not started from a .cor: no core folder");
    }
    for (uint32_t n = 0; n < 1000; n++) {
        int p = 0;
        str_add(path, sizeof path, &p, dir);
        str_add(path, sizeof path, &p, "/shot_");
        str_num(path, sizeof path, &p, n, 3);
        str_add(path, sizeof path, &p, ".bmp");
        uint64_t sz;
        bool isdir;
        if (g_api->fs->stat(path, &sz, &isdir)) {
            continue;
        }
        if (!g_api->fs->save(path, g_file, size)) {
            return fail(o, "The medium refused the file");
        }
        int q = 0;
        str_add(o.msg, o.msglen, &q, "Saved ");
        str_add(o.msg, o.msglen, &q, path);
        return OPE_OK;
    }
    return fail(o, "shot_000.bmp to shot_999.bmp exist already");
}

const char *frames(CoreCtx *)
{
    int p = 0;
    str_num(g_frames, sizeof g_frames, &p, g_api && g_api->io ? rd32(DRV_machine_frames_ADDR) : 0, 1);
    return g_frames;
}

const LibOpDecl ops[] = { { "example.save", nullptr, 0, save } };
const LibStateDecl states[] = { { "example.frames", frames } };

// The machine runs from power-up and needs no setup: init and release leave it as it is. The members after media_pending are not in the table
// (`size` and the size of the export both end before start), so the base makes no such call (the SDK's example/example.cc does the same).
int hook_done(char *, int) { return 0; }
const CoreHooks hooks = { offsetof(CoreHooks, start), hook_done, hook_done, 0, 0, 0, 0 };
const LibExportDecl exports[] = { { "corehooks", 1, &hooks, (uint32_t)offsetof(CoreHooks, start) } };

}  // namespace

extern "C" int example_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) {
        return 1;
    }
    g_api = api;
    out->ops = ops;
    out->nops = 1;
    out->states = states;
    out->nstates = 1;
    out->export_list = exports;
    out->nexport_list = 1;
    return 0;
}
