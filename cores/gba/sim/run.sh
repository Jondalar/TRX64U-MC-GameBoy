#!/usr/bin/env bash
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The benches of the Game Boy Advance core (spec docs/specs/gba.md G4-G10), on a laptop: Verilator and python3. The machine runs on the
# board's path only (rtl/gba_mem.v against a DDR2 model, rtl/gba_video.v and rtl/gba_fbw.v into the frame buffers). The test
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
#   GBA_BIOS=... cores/gba/sim/run.sh mem     only the memories behind the caches (mem/, G4): two programs of our own (the ROM walked in order, with
#                                             conflicting strides and past its end; a routine running in EWRAM writing and reading back) and
#                                             three of jsmolka's leave the same dump (EWRAM, save memory, picture) through the caches as through
#                                             an ideal memory (sim_gba.v IDEAL), and our two programs' results are the computed ones; the
#                                             control, the caches with a write that hits leaving the line stale (GBA_MEM_STALE_TEST), must differ
#   GBA_BIOS=... cores/gba/sim/run.sh pic     only the pictures (pic/, obj/, G7): the video modes 0-5, windows, the colour effects and 34
#                                             sprites, drawn and hashed against the hashes of pictures checked on the board (pic/pic.expect;
#                                             none yet); every picture must have colours and must hash otherwise with red and blue swapped;
#                                             a contact sheet in .cache/pic/sheet.png, the programs in .cache/pic/*.gba for the board
#   GBA_BIOS=... cores/gba/sim/run.sh sound   only the sound (sound/): each PSG channel and direct sound A from DMA alone shows its
#                                             frequency, everything off is silent
#   GBA_BIOS=... cores/gba/sim/run.sh rtc     only the cartridge clock (rtc/): the app's clock arithmetic against Python's datetime, then
#                                             the clock written at the start, read by a program through the GPIO port after some seconds,
#                                             across a leap day and a year end; the controls (a frozen clock expected) must fail
#   GBA_BIOS=... cores/gba/sim/run.sh pace    only the pacing (pace/, G13): the machine takes the clocks the pacing grants at the Game Boy
#                                             Advance's rate, catches up after its memories held it, the filter gives 48 kHz of machine
#                                             time; the controls (the pacing off, the filter on the raw clock) must fail
#   GBA_BIOS=... cores/gba/sim/run.sh l2      only the layer2 bench (../../gameboy/sim/l2/): layer2_gba.v as tools/build_core.sh stages it,
#                                             with the host's side as top.v gives it on the board, loaded as the app loads; it must run,
#                                             count frames, publish a frame, hold on Freeze and run on; the control (app_pause in the halt
#                                             line, the black board of 2026-12-11) must fail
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
# the machine bench (every target but l2, which builds the board top itself)
if [ "$what" != l2 ] && { [ ! -x "$obj/Vsim_gba" ] || [ -n "$(find "$HERE/sim_gba.v" "$HERE/tb_gba.cpp" "$CORE/rtl" -newer "$obj/Vsim_gba" 2>/dev/null)" ]; }; then
  verilator --cc --exe --build -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style --top-module sim_gba \
    -Mdir "$obj" "$HERE/sim_gba.v" "$CORE/rtl/gba_pad.v" "$CORE/rtl/gba_bios.v" "$CORE/rtl/gamebub_gba.sv" "$CORE/rtl/gba_mem.v" \
    "$CORE/rtl/gba_video.v" "$CORE/rtl/gba_fbw.v" "$HERE/tb_gba.cpp" \
    -CFLAGS -O2 -j "$JOBS" > "$obj.log" 2>&1 || { tail -20 "$obj.log"; echo "run.sh: the bench does not build"; exit 2; }
fi

# one program: run.sh's line of tests.expect is "<program> <frames> <save type>[+detect] <expected: pass|fail>"
one() {
  local name="$1" frames="$2" save="${3%+detect}" want="$4" got out det=
  [ "$save" = "$3" ] || det=--save-detect
  out="$CACHE/$(echo "$name" | tr / _)"
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/gba-tests/$name.gba" --frames "$frames" --save "$save" $det --out "$out.ppm" --stats \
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
  # with the app's save detection on: the BIOS and an EEPROM game never select the SRAM window, the first EEPROM write locks the type
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_w.gba" --save eeprom --save-detect --frames 290 --save-out "$CACHE/eeprom.sav" \
    --out "$CACHE/eeprom_w.ppm" --stats > "$CACHE/eeprom_w.log" 2>&1
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_r.gba" --save eeprom --save-detect --frames 290 --save-in "$CACHE/eeprom.sav" \
    --out "$CACHE/eeprom_r.ppm" > /dev/null 2>&1
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/eeprom_r.gba" --save eeprom --frames 290 --out "$CACHE/eeprom_c.ppm" > /dev/null 2>&1
  w=$(pixel0 "$CACHE/eeprom_w.ppm"); r=$(pixel0 "$CACHE/eeprom_r.ppm"); c=$(pixel0 "$CACHE/eeprom_c.ppm")
  [ "$w" = 111 ] && [ "$r" = 155 ] && echo "ok   eeprom: written, kept, read back on a fresh machine" \
    || { echo "FAIL eeprom: write $w (want 111), read $r (want 155)"; bad=1; }
  st=$(sed -n 's/.*save type 0x\(..\).*/\1/p' "$CACHE/eeprom_w.log")
  [ "$st" = 6C ] && echo "ok   eeprom: its first write locked the EEPROM (save type 0x$st)" \
    || { echo "FAIL eeprom: save type 0x$st (want 6C: EEPROM 8 KiB, size found, locked by the game's write)"; bad=1; }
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
variant() {                                              # variant NAME DEFINE: a second bench binary in .cache/obj_NAME
  local o="$CACHE/obj_$1"
  if [ ! -x "$o/Vsim_gba" ] || [ -n "$(find "$HERE/sim_gba.v" "$HERE/tb_gba.cpp" "$CORE/rtl" "$CORE/rtl/gba_fbw.v" -newer "$o/Vsim_gba" 2>/dev/null)" ]; then
    verilator --cc --exe --build -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style --top-module sim_gba "-D$2" \
      -Mdir "$o" "$HERE/sim_gba.v" "$CORE/rtl/gba_pad.v" "$CORE/rtl/gba_bios.v" "$CORE/rtl/gamebub_gba.sv" "$CORE/rtl/gba_mem.v" \
      "$CORE/rtl/gba_video.v" "$CORE/rtl/gba_fbw.v" "$HERE/tb_gba.cpp" \
      -CFLAGS "-O2 -D$2" -j "$JOBS" > "$o.log" 2>&1 || { tail -20 "$o.log"; echo "run.sh: the $1 bench does not build"; exit 2; }
  fi
}
if [ "$what" = all ] || [ "$what" = mem ]; then
  # G4: the same programs through the caches and through the ideal memory must leave the same dumps; the stale-line build must not
  variant ideal IDEAL
  variant stale GBA_MEM_STALE_TEST
  same() {                                               # same NAME IMAGE FRAMES SAVE: cached and ideal dumps equal
    local n="$1" img="$2" fr="$3" sv="$4" c
    c="$CACHE/mem_$(echo "$1" | tr / _)"
    "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$img" --frames "$fr" --save "$sv" --out "$c.ppm" --dump "$c.dump" --stats 2> "$c.log" \
      || { echo "FAIL mem $n: the bench stopped"; return 1; }
    "$CACHE/obj_ideal/Vsim_gba" --bios "$GBA_BIOS" --rom "$img" --frames "$fr" --save "$sv" --out "$c.ideal.ppm" --dump "$c.ideal.dump" \
      2> /dev/null || { echo "FAIL mem $n: the ideal bench stopped"; return 1; }
    if cmp -s "$c.dump" "$c.ideal.dump"; then echo "ok   mem $n: as with an ideal memory | $(tail -1 "$c.log" | sed 's/^tb_gba: //')"
    else echo "FAIL mem $n: the dump differs from the ideal memory's ($(cmp "$c.dump" "$c.ideal.dump" | head -1))"; return 1; fi
  }
  for p in romwalk ewrun; do
    python3 -I "$HERE/mem/make_mem.py" "$p" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/$p.gba" || exit 2
    same "$p" "$CACHE/$p.gba" 330 none || bad=1
    python3 -I "$HERE/mem/check_mem.py" "$p" "$CACHE/mem_$p.ppm" || bad=1
  done
  for p in arm/arm thumb/thumb memory/memory; do
    same "$p" "$CACHE/gba-tests/$p.gba" 400 none || bad=1
  done
  "$CACHE/obj_stale/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/ewrun.gba" --frames 330 --out "$CACHE/mem_stale.ppm" \
    --dump "$CACHE/mem_stale.dump" 2> /dev/null || true
  if cmp -s "$CACHE/mem_stale.dump" "$CACHE/mem_ewrun.ideal.dump"; then echo "FAIL mem (control): a stale cache line left the dump as it was"; bad=1
  else echo "ok   mem (control): a stale cache line changes the dump"; fi
fi
if [ "$what" = all ] || [ "$what" = pic ]; then
  # G7: the picture programs (pic/, obj/) drawn, hashed against the board's references (pic/pic.expect), a contact sheet for the eye;
  # the .gba files stay in .cache/pic/ for the board (a stick in the C64U)
  mkdir -p "$CACHE/pic"
  items=()
  for p in mode0 mode1 mode2 mode3 mode4 mode5 window alpha bright dark obj; do
    if [ "$p" = obj ]; then python3 -I "$HERE/obj/make_obj.py" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/pic/obj.gba" || exit 2
    else python3 -I "$HERE/pic/make_pic.py" "$p" "$CACHE/gba-tests/arm/arm.gba" "$CACHE/pic/$p.gba" || exit 2; fi
    "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/pic/$p.gba" --frames 300 --out "$CACHE/pic/$p.ppm" 2> "$CACHE/pic/$p.log" \
      || { echo "FAIL pic $p: the bench stopped"; bad=1; continue; }
    items+=("$p=$CACHE/pic/$p.ppm")
  done
  python3 -I "$HERE/pic/check_pic.py" "$HERE/pic/pic.expect" "$CACHE/pic/sheet.png" "${items[@]}" || bad=1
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
if [ "$what" = all ] || [ "$what" = pace ]; then
  # G13: the pacing and the filter's time (pace/check_pace.py); the controls, the pacing off and the filter on the raw clock, must fail
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/gba-tests/arm/arm.gba" --frames 12 > "$CACHE/pace.log" 2>&1
  python3 -I "$HERE/pace/check_pace.py" "$CACHE/pace.log" || bad=1
  "$obj/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/gba-tests/arm/arm.gba" --frames 12 --pace-off > "$CACHE/pace_off.log" 2>&1
  if python3 -I "$HERE/pace/check_pace.py" "$CACHE/pace_off.log" > /dev/null; then echo "FAIL pace (control): the pacing off passes"; bad=1
  else echo "ok   pace (control): the pacing off fails"; fi
  variant audraw GBA_AUD_RAW_TEST
  "$CACHE/obj_audraw/Vsim_gba" --bios "$GBA_BIOS" --rom "$CACHE/gba-tests/arm/arm.gba" --frames 12 > "$CACHE/pace_audraw.log" 2>&1
  if python3 -I "$HERE/pace/check_pace.py" "$CACHE/pace_audraw.log" > /dev/null; then echo "FAIL pace (control): the filter on the raw clock passes"; bad=1
  else echo "ok   pace (control): the filter on the raw clock fails"; fi
fi
if [ "$what" = all ] || [ "$what" = l2 ]; then
  "$HERE/../../gameboy/sim/l2/l2.sh" gba "$CACHE" "$CACHE/gba-tests/arm/arm.gba" "$GBA_BIOS" || bad=1
fi
[ $bad = 0 ] && echo "run.sh: all as expected" || { echo "run.sh: not as expected"; exit 1; }
