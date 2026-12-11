#!/usr/bin/env bash
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The benches of the Game Boy machine (spec docs/specs/gameboy.md S2, S4, S5, S6, S7, S8, S9), on a laptop: Verilator, wla-dx for Mooneye, rgbds for
# the mapper bench, python3 with Pillow (the boot ROMs are in boot/). The test programs are fetched at pinned versions into sim/.cache/ (not committed).
#
#   cores/gameboy/sim/run.sh            all: acid2 (DMG, CGB) on the ideal memory and on the board's path (the cache, gb_video and ddt_pixw
#                                       against a DDR2 model, the picture read back from the frame buffer), the colour correction, Mooneye
#                                       against sim/mooneye.expect
#   cores/gameboy/sim/run.sh acid2      only acid2
#   cores/gameboy/sim/run.sh mooneye    only Mooneye
#   cores/gameboy/sim/run.sh banks      only the mapper bench (banks/): MBC1/2/3/5 images, every bank holding its number, on the ideal
#                                       memory and through the cache; the MBC3 clock; two of them again as Game Boy Color programs at
#                                       double speed; the control (an MBC5 image with an MBC1 header) must fail
#   cores/gameboy/sim/run.sh sound      only the sound bench (sound/): each channel alone shows its frequency at the 48 kHz output, then silence;
#                                       again as a Game Boy Color program at double speed (the sound must not change)
#   cores/gameboy/sim/run.sh pad        only the button bench (pad/): every source of gb_pad alone reaches its bit of P1; the control (two
#                                       expectations swapped) must fail
#   cores/gameboy/sim/run.sh l2         only the layer2 bench (l2/): layer2_gameboy.v as tools/build_core.sh stages it, with the host's side as
#                                       top.v gives it on the board, loaded as the app loads; it must run, count frames, publish a frame,
#                                       hold on Freeze and run on; the control (app_pause in the halt line, the black board of 2026-12-11)
#                                       must fail
#   BOOT_DMG=... BOOT_CGB=...           the user's own boot ROM files instead of SameBoy's (never committed)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/.." && pwd)"
CACHE="$HERE/.cache"
JOBS="${JOBS:-2}"
what="${1:-all}"
mkdir -p "$CACHE"

ACID_DMG_TAG=v1.0; ACID_CGB_TAG=v1.1
ACID_DMG_SHA=464e14b7d42e7feea0b7ede42be7071dc88913f75b9ffa444299424b63d1dff1
ACID_CGB_SHA=197fb0bcec544f0400527fc707e0a94f55435974986e6986b424ace5de81720e
MOONEYE_COMMIT=31510e12eea6286d36eea060a6adde755e1067aa

need() { command -v "$1" >/dev/null || { echo "run.sh: $1 is missing ($2)"; exit 2; }; }
need verilator "brew install verilator"
need python3 "python3 with Pillow"
python3 -c "import PIL" 2>/dev/null || { echo "run.sh: python3 needs Pillow (pip install pillow)"; exit 2; }

fetch() {
  if [ ! -f "$CACHE/dmg-acid2.gb" ]; then
    curl -fsSL -o "$CACHE/dmg-acid2.gb" "https://github.com/mattcurrie/dmg-acid2/releases/download/$ACID_DMG_TAG/dmg-acid2.gb"
    curl -fsSL -o "$CACHE/cgb-acid2.gbc" "https://github.com/mattcurrie/cgb-acid2/releases/download/$ACID_CGB_TAG/cgb-acid2.gbc"
    curl -fsSL -o "$CACHE/reference-dmg.png" "https://raw.githubusercontent.com/mattcurrie/dmg-acid2/$ACID_DMG_TAG/img/reference-dmg.png"
    curl -fsSL -o "$CACHE/reference-cgb.png" "https://raw.githubusercontent.com/mattcurrie/cgb-acid2/$ACID_CGB_TAG/img/reference.png"
  fi
  echo "$ACID_DMG_SHA  $CACHE/dmg-acid2.gb" | shasum -a 256 -c --quiet - && echo "$ACID_CGB_SHA  $CACHE/cgb-acid2.gbc" | shasum -a 256 -c --quiet - \
    || { echo "run.sh: the acid2 programs in $CACHE are not the pinned ones (delete them and run again)"; exit 2; }
  if [ ! -d "$CACHE/mooneye/build" ]; then
    need wla-gb "brew install wla-dx"
    rm -rf "$CACHE/mooneye"
    git clone -q https://github.com/Gekkio/mooneye-test-suite.git "$CACHE/mooneye"
    git -C "$CACHE/mooneye" checkout -q "$MOONEYE_COMMIT"
    make -s -C "$CACHE/mooneye" -j"$JOBS" > /dev/null
  fi
}

build() {   # build <obj dir> [-DCARTMEM]
  local obj="$1"; shift
  verilator --cc --exe --build -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style "$@" --top-module sim_gb \
    -Mdir "$obj" "$HERE/sim_gb.v" "$CORE/rtl/gb_pad.v" "$CORE/rtl/gb_bootrom.v" "$CORE/rtl/gamebub_gb.sv" "$CORE/rtl/gb_cartmem.v" "$CORE/rtl/gb_video.v" \
    "$CORE/../../blocks/ddt/ddt_pixw.v" "$HERE/tb_gb.cpp" \
    -CFLAGS -O2 -j "$JOBS" > "$obj.log" 2>&1 || { tail -20 "$obj.log"; echo "run.sh: the bench does not build"; exit 2; }
}

boot_args=()
[ -n "${BOOT_DMG:-}" ] && boot_args+=(--boot-dmg "$BOOT_DMG")
[ -n "${BOOT_CGB:-}" ] && boot_args+=(--boot-cgb "$BOOT_CGB")

fails=0
acid2() {   # acid2 <obj dir> <label>
  local tb="$1/Vsim_gb" label="$2"
  for g in dmg cgb; do
    local rom="$CACHE/$g-acid2.gb"; [ $g = cgb ] && rom="$CACHE/cgb-acid2.gbc"
    "$tb" --rom "$rom" --frames 400 --dump-frame 300 --out "$CACHE/$g-acid2-$label.ppm" "${boot_args[@]+"${boot_args[@]}"}" --stats 2> "$CACHE/$g-acid2-$label.log" || true
    local d
    d=$(python3 -I -c "
from PIL import Image
import sys
a = Image.open(sys.argv[1]).convert('RGB'); b = Image.open(sys.argv[2]).convert('RGB')
print(sum(1 for p, q in zip(a.getdata(), b.getdata()) if p != q))" "$CACHE/$g-acid2-$label.ppm" "$CACHE/reference-$g.png")
    if [ "$d" = 0 ]; then echo "pass $g-acid2 ($label): equal to the reference | $(tail -1 "$CACHE/$g-acid2-$label.log")"
    else echo "FAIL $g-acid2 ($label): $d pixels differ from the reference"; fails=$((fails + 1)); fi
  done
}

mooneye() {   # mooneye <obj dir>: every test of sim/mooneye.expect, its result against the expected one
  local tb="$1/Vsim_gb"
  export TB="$tb" M="$CACHE/mooneye/build"
  grep -vE '^\s*(#|$)' "$HERE/mooneye.expect" | xargs -P "$JOBS" -L 1 bash -c '
    want="$0" mode="$1" rom="$2"
    "$TB" --rom "$M/$rom" --mode "$mode" --frames 900 --mooneye >/dev/null 2>&1 && got=pass || { [ $? = 1 ] && got=fail || got=timeout; }
    if [ "$got" = "$want" ]; then echo "ok   $want $mode $rom"; else echo "DIFF want $want got $got $mode $rom"; fi
  ' > "$CACHE/mooneye.out"
  sort -k3 "$CACHE/mooneye.out"
  local n; n=$(grep -c '^DIFF' "$CACHE/mooneye.out" || true)
  echo "mooneye: $(grep -c '^ok' "$CACHE/mooneye.out") as expected, $n not"
  fails=$((fails + n))
}

banks() {   # banks <obj dir> <label>
  local tb="$1/Vsim_gb" label="$2" b="$CACHE/banks"
  if [ ! -f "$b/control.gb" ] || [ "$HERE/banks/make_banks.py" -nt "$b/control.gb" ] || [ "$HERE/banks/banks.asm" -nt "$b/control.gb" ]; then
    need rgbasm "brew install rgbds"
    rm -f "$b"/*.gb; interp
    python3 -I "$HERE/banks/make_banks.py" "$b/banks.bin" "$b" || { echo "run.sh: make_banks.py failed"; exit 2; }
    for f in "$b"/*.gb; do rgbfix -v -t BANKS "$f" || exit 2; done
  fi
  for f in "$b"/*.gb; do
    local n want=pass got; n=$(basename "$f" .gb)
    [ "$n" = control ] && want=fail
    local mode=dmg; case "$n" in *_2x) mode=cgb ;; esac
    "$tb" --rom "$f" --mode $mode --frames 600 --mooneye > /dev/null 2>&1 && got=pass || { [ $? = 1 ] && got=fail || got=timeout; }
    if [ "$got" = "$want" ]; then echo "pass banks $n ($label): $got as expected"
    else echo "FAIL banks $n ($label): $got, expected $want"; fails=$((fails + 1)); fi
  done
}

interp() {   # the table interpreter of banks/, assembled once
  need rgbasm "brew install rgbds"
  mkdir -p "$CACHE/banks"
  [ -f "$CACHE/banks/banks.bin" ] && [ "$CACHE/banks/banks.bin" -nt "$HERE/banks/banks.asm" ] && return 0
  # called inside && lists, where set -e does not hold: a failure ends the run here
  rgbasm -o "$CACHE/banks/banks.o" "$HERE/banks/banks.asm" && rgblink -o "$CACHE/banks/banks.bin" "$CACHE/banks/banks.o" \
    || { echo "run.sh: banks.asm does not assemble"; exit 2; }
}

sound() {   # sound <obj dir>
  interp
  python3 -I "$HERE/sound/make_sound.py" "$CACHE/banks/banks.bin" "$CACHE/sound.gb" && rgbfix -v -t SOUND "$CACHE/sound.gb" || exit 2
  python3 -I "$HERE/sound/make_sound.py" "$CACHE/banks/banks.bin" "$CACHE/sound_2x.gb" --double && rgbfix -v -t SOUND "$CACHE/sound_2x.gb" || exit 2
  "$1/Vsim_gb" --rom "$CACHE/sound.gb" --mode dmg --frames 420 --audio "$CACHE/sound.raw" > /dev/null 2>&1 || true
  python3 -I "$HERE/sound/check_sound.py" "$CACHE/sound.raw" || fails=$((fails + 1))
  # SameBoy's fast colour boot: the animated one plays its own sound and outlasts the window
  "$1/Vsim_gb" --rom "$CACHE/sound_2x.gb" --mode cgb --frames 600 --boot-cgb "$CORE/boot/cgb_boot_fast.bin" --audio "$CACHE/sound_2x.raw" \
    > /dev/null 2>&1 || true
  echo "sound at double speed (Game Boy Color):"
  python3 -I "$HERE/sound/check_sound.py" "$CACHE/sound_2x.raw" || fails=$((fails + 1))
}

pad() {   # pad <obj dir>
  need rgbasm "brew install rgbds"
  rgbasm -o "$CACHE/pad.o" "$HERE/pad/pad.asm" && rgblink -o "$CACHE/pad.gb" "$CACHE/pad.o" && rgbfix -v -p 0 -t PAD "$CACHE/pad.gb" || exit 2
  "$1/Vsim_gb" --rom "$CACHE/pad.gb" --mode dmg --frames 900 --pad-test 2>&1 | grep -E '^(pass|FAIL) pad' || true
  "$1/Vsim_gb" --rom "$CACHE/pad.gb" --mode dmg --frames 900 --pad-test > /dev/null 2>&1 || { echo "FAIL pad: not every source as expected"; fails=$((fails + 1)); }
  if "$1/Vsim_gb" --rom "$CACHE/pad.gb" --mode dmg --frames 900 --pad-test --pad-swap > /dev/null 2>&1; then
    echo "FAIL pad (control): two swapped expectations pass"; fails=$((fails + 1))
  else echo "pass pad (control): two swapped expectations fail"; fi
}

fetch
case "$what" in
  all|acid2|mooneye|banks|sound|pad|l2) ;;
  *) echo "usage: run.sh [all|acid2|mooneye|banks|sound|pad|l2]"; exit 2 ;;
esac
[ "$what" = l2 ] || build "$CACHE/obj"
{ [ "$what" = all ] || [ "$what" = acid2 ]; } && acid2 "$CACHE/obj" ideal
{ [ "$what" = all ] || [ "$what" = banks ]; } && banks "$CACHE/obj" ideal
{ [ "$what" = all ] || [ "$what" = sound ]; } && sound "$CACHE/obj"
{ [ "$what" = all ] || [ "$what" = pad ]; } && pad "$CACHE/obj"
{ [ "$what" = all ] || [ "$what" = acid2 ] || [ "$what" = banks ]; } && build "$CACHE/obj_ddr" -DCARTMEM -CFLAGS -DCARTMEM
{ [ "$what" = all ] || [ "$what" = banks ]; } && banks "$CACHE/obj_ddr" ddr2
if [ "$what" = all ] || [ "$what" = acid2 ]; then
  acid2 "$CACHE/obj_ddr" ddr2
  # S7: the colour correction changes the Game Boy Color picture
  "$CACHE/obj_ddr/Vsim_gb" --rom "$CACHE/cgb-acid2.gbc" --frames 400 --dump-frame 300 --correct --out "$CACHE/cgb-acid2-correct.ppm" \
    "${boot_args[@]+"${boot_args[@]}"}" 2> /dev/null || true
  if cmp -s "$CACHE/cgb-acid2-correct.ppm" "$CACHE/cgb-acid2-ddr2.ppm" || [ ! -s "$CACHE/cgb-acid2-correct.ppm" ]; then
    echo "FAIL cgb-acid2 (corrected): the colour correction does not change the picture"; fails=$((fails + 1))
  else echo "pass cgb-acid2 (corrected): the picture differs from the raw colours"; fi
fi
{ [ "$what" = all ] || [ "$what" = mooneye ]; } && mooneye "$CACHE/obj"
{ [ "$what" = all ] || [ "$what" = l2 ]; } && { "$HERE/l2/l2.sh" gameboy "$CACHE" "$CACHE/dmg-acid2.gb" || fails=$((fails + 1)); }
[ $fails = 0 ] && echo "run.sh: all as expected" || { echo "run.sh: $fails not as expected"; exit 1; }
