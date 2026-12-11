#!/usr/bin/env bash
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The benches of the Game Boy Advance core (spec docs/specs/gba.md G4, G5, G9), on a laptop: Verilator and python3. The machine runs on the
# board's path only (rtl/gba_mem.v against a DDR2 model, rtl/gba_video.v and blocks/ddt/ddt_pixw.v into the frame buffers). The test
# programs are jsmolka/gba-tests (MIT), fetched at a pinned commit into sim/.cache/ (not committed); each draws "All tests passed" or
# "Failed test NNN", which check_text.py reads from the frame buffer.
# The machine needs the original BIOS (spec D2, D7): GBA_BIOS=<file> names the user's own; without it the benches are skipped and say so.
#
#   GBA_BIOS=... cores/gba/sim/run.sh         all: every program of tests.expect, its result against the expectation, then the buttons
#   GBA_BIOS=... cores/gba/sim/run.sh NAME    one program (e.g. arm/arm, save/sram)
#   GBA_BIOS=... cores/gba/sim/run.sh pad     only the buttons (pad/): every source of gba_pad alone reaches its KEYINPUT bit; the control
#                                             (two expectations swapped) must fail
#   GBA_BIOS=... cores/gba/sim/run.sh eeprom  only the EEPROM save (save/): a program writes four blocks, the save memory is kept and given to
#                                             a reading program on a fresh machine, which must find them; without it, it must not
#   GBA_BIOS=... cores/gba/sim/run.sh swi     only the BIOS calls (swi/): Div, Sqrt, ArcTan2, CpuSet, CpuFastSet, LZ77, RL, Huffman, BitUnPack,
#                                             the affine sets and VBlankIntrWait against values computed here; the control must fail
#   GBA_BIOS=... cores/gba/sim/run.sh sound   only the sound (sound/): each PSG channel and direct sound A from DMA alone shows its
#                                             frequency, everything off is silent
#   GBA_BIOS=... cores/gba/sim/run.sh rtc     only the cartridge clock (rtc/): the app's clock arithmetic against Python's datetime, then
#                                             the clock written at the start, read by a program through the GPIO port after some seconds,
#                                             across a leap day and a year end; the controls (a frozen clock expected) must fail
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/.." && pwd)"
CACHE="$HERE/.cache"
JOBS="${JOBS:-2}"
what="${1:-all}"
mkdir -p "$CACHE"
TESTS_COMMIT=a7113b67e63f83a9b321696ddd7042ccfad6c881

need() { command -v "$1" >/dev/null || { echo "run.sh: $1 is missing ($2)"; exit 2; }; }
need verilator "brew install verilator"
need python3 "python3"
if [ -z "${GBA_BIOS:-}" ] || [ ! -f "$GBA_BIOS" ]; then
  echo "run.sh: skipped: the machine needs the original BIOS; GBA_BIOS=<your 16 KiB gba_bios.bin> (never committed, spec D7)"
  exit 0
fi

if [ ! -d "$CACHE/gba-tests" ]; then
  git clone -q https://github.com/jsmolka/gba-tests.git "$CACHE/gba-tests"
fi
git -C "$CACHE/gba-tests" checkout -q "$TESTS_COMMIT" || { echo "run.sh: the test programs are not at $TESTS_COMMIT (delete $CACHE/gba-tests)"; exit 2; }

obj="$CACHE/obj"
if [ ! -x "$obj/Vsim_gba" ] || [ -n "$(find "$HERE/sim_gba.v" "$HERE/tb_gba.cpp" "$CORE/rtl" "$CORE/../../blocks/ddt/ddt_pixw.v" -newer "$obj/Vsim_gba" 2>/dev/null)" ]; then
  verilator --cc --exe --build -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style --top-module sim_gba \
    -Mdir "$obj" "$HERE/sim_gba.v" "$CORE/rtl/gba_pad.v" "$CORE/rtl/gba_bios.v" "$CORE/rtl/gamebub_gba.sv" "$CORE/rtl/gba_mem.v" \
    "$CORE/rtl/gba_video.v" "$CORE/../../blocks/ddt/ddt_pixw.v" "$HERE/tb_gba.cpp" \
    -CFLAGS -O2 -j "$JOBS" > "$obj.log" 2>&1 || { tail -20 "$obj.log"; echo "run.sh: the bench does not build"; exit 2; }
fi

# one program: run.sh's line of tests.expect is "<program> <frames> <save type> <expected: pass|fail>"
one() {
  local name="$1" frames="$2" save="$3" want="$4" got out
  out="$CACHE/$(echo "$name" | tr / _)"
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/gba-tests/$name.gba" --frames "$frames" --save "$save" --out "$out.ppm" --stats \
    2> "$out.log" || { echo "FAIL $name: the bench stopped ($(tail -1 "$out.log"))"; return 1; }
  if text="$(python3 -I "$HERE/check_text.py" "$out.ppm" "$CACHE/gba-tests/lib/glyphs.asm")"; then got=pass; else got=fail; fi
  if [ "$got" = "$want" ]; then echo "ok   $name: $text | $(tail -1 "$out.log" | sed 's/^tb_gba: //')"; return 0; fi
  echo "DIFF $name: expected $want, reads \"$text\""; return 1
}
bad=0
while read -r name frames save want; do
  case "$name" in ''|'#'*) continue ;; esac
  [ "$what" = all ] || [ "$what" = "$name" ] || continue
  one "$name" "$frames" "$save" "$want" || bad=1
done < "$HERE/tests.expect"
if [ "$what" = all ] || [ "$what" = pad ]; then
  python3 -I "$HERE/pad/make_pad.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/pad.gba" || exit 2
  if "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/pad.gba" --frames 300 --pad-test > "$CACHE/pad.log" 2>&1; then
    echo "ok   pad: $(grep -c '^pass' "$CACHE/pad.log") cases"
  else grep -v '^pass' "$CACHE/pad.log"; echo "FAIL pad"; bad=1; fi
  if "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/pad.gba" --frames 300 --pad-test --pad-swap > "$CACHE/pad-swap.log" 2>&1; then
    echo "FAIL pad (control): two swapped expectations passed"; bad=1
  else echo "ok   pad (control): two swapped expectations fail"; fi
fi
pixel0() {   # pixel0 PPM: the pixel at (0, 0) as the program wrote it (10 bits: the red and the green field)
  python3 -I -c 'import sys; d = open(sys.argv[1], "rb").read(); p = d[d.index(b"255\n") + 4:]; print("%03X" % ((p[0] >> 3) | (p[1] >> 3) << 5))' "$1"
}
if [ "$what" = all ] || [ "$what" = eeprom ]; then
  python3 -I "$HERE/save/make_eeprom.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/eeprom_w.gba" "$CACHE/eeprom_r.gba" || exit 2
  rm -f "$CACHE/eeprom.sav"
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_w.gba" --save eeprom --frames 290 --save-out "$CACHE/eeprom.sav" \
    --out "$CACHE/eeprom_w.ppm" > /dev/null 2>&1
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_r.gba" --save eeprom --frames 290 --save-in "$CACHE/eeprom.sav" \
    --out "$CACHE/eeprom_r.ppm" > /dev/null 2>&1
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_r.gba" --save eeprom --frames 290 --out "$CACHE/eeprom_c.ppm" > /dev/null 2>&1
  w=$(pixel0 "$CACHE/eeprom_w.ppm"); r=$(pixel0 "$CACHE/eeprom_r.ppm"); c=$(pixel0 "$CACHE/eeprom_c.ppm")
  [ "$w" = 111 ] && [ "$r" = 155 ] && echo "ok   eeprom: written, kept, read back on a fresh machine" \
    || { echo "FAIL eeprom: write $w (want 111), read $r (want 155)"; bad=1; }
  [ "$c" = 0AA ] && echo "ok   eeprom (control): without the save the reader fails" || { echo "FAIL eeprom (control): read $c (want 0AA)"; bad=1; }
  python3 -I "$HERE/save/check_eeprom.py" "$CACHE/eeprom.sav" || bad=1
fi
if [ "$what" = all ] || [ "$what" = swi ]; then
  python3 -I "$HERE/swi/make_swi.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/swi.gba" || exit 2
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/swi.gba" --frames 300 --out "$CACHE/swi.ppm" > /dev/null 2>&1
  python3 -I "$HERE/swi/check_swi.py" "$CACHE/swi.ppm" || bad=1
  if python3 -I "$HERE/swi/check_swi.py" "$CACHE/swi.ppm" --control > /dev/null; then echo "FAIL swi (control): passed"; bad=1
  else echo "ok   swi (control): one expected value changed fails"; fi
fi
if [ "$what" = all ] || [ "$what" = sound ]; then
  python3 -I "$HERE/sound/make_sound.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/sound.gba" || exit 2
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/sound.gba" --frames 560 --audio "$CACHE/sound.raw" > "$CACHE/sound.log" 2>&1
  rate=$(awk '/audio .* samples in/ { printf "%.3f", $3 * 16777216 / $6 }' "$CACHE/sound.log")
  [ -n "$rate" ] || { cat "$CACHE/sound.log"; echo "run.sh: no sound recorded"; exit 2; }
  echo "sound at $rate Hz:"
  python3 -I "$HERE/sound/check_sound.py" "$CACHE/sound.raw" "$rate" || bad=1
fi
if [ "$what" = all ] || [ "$what" = rtc ]; then
  c++ -std=c++11 -O1 -Wall -o "$CACHE/clock_test" "$HERE/rtc/clock_test.cpp" || exit 2
  python3 -I "$HERE/rtc/check_clock.py" "$CACHE/clock_test" || bad=1
  if python3 -I "$HERE/rtc/check_clock.py" "$CACHE/clock_test" --frozen > /dev/null; then echo "FAIL clock arithmetic (control): passed"; bad=1
  else echo "ok   clock arithmetic (control): a frozen clock fails"; fi
  python3 -I "$HERE/rtc/make_rtc.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/rtc.gba" || exit 2
  # 2024-02-28 (a Wednesday, 3) 23:59:56 and 2099-12-31 (a Thursday, 4) 23:59:56, 24-hour mode; the program runs after the BIOS's intro
  for set in 24,02,28,03,23,59,56,40 99,12,31,04,23,59,56,40; do
    "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/rtc.gba" --rtc --rtc-set $set --rtc-test --frames 360 > "$CACHE/rtc.log" 2>&1
    python3 -I "$HERE/rtc/check_rtc.py" "$CACHE/rtc.log" || bad=1
    if python3 -I "$HERE/rtc/check_rtc.py" "$CACHE/rtc.log" --frozen > /dev/null; then echo "FAIL clock (control): passed"; bad=1
    else echo "ok   clock (control): a frozen clock fails"; fi
  done
fi
[ $bad = 0 ] && echo "run.sh: all as expected" || { echo "run.sh: not as expected"; exit 1; }
