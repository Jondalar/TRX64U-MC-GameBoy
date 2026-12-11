#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G8, the sound bench (spec docs/specs/gba.md): reads tb_gba's recording (s16le stereo at RATE) of make_sound.py's program and checks every
# part: a tone part's period by autocorrelation (within 2 %) on both sides, silence where everything is off. The start is the first sound
# after a long silence (the program's own, after the BIOS's).
#   check_sound.py RECORDING.raw RATE
import array
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sound import PART, PARTS  # noqa: E402

FRAME = 280896 / 2 ** 24                                 # seconds a frame


def ac_rms(x):
    m = sum(x) / len(x)
    return (sum((v - m) ** 2 for v in x) / len(x)) ** 0.5


def period(x):
    m = sum(x) / len(x)
    x = [v - m for v in x]
    e = sum(v * v for v in x)
    if e == 0:
        return None
    ac = {}
    for lag in range(20, 400):
        ac[lag] = sum(x[i] * x[i + lag] for i in range(0, len(x) - lag, 2)) / e * 2
    top = max(ac.values())
    for lag in range(21, 399):                           # the first local peak near the top: the period, not a multiple of it
        if ac[lag] >= 0.85 * top and ac[lag] >= ac[lag - 1] and ac[lag] >= ac[lag + 1]:
            a, b, c = ac[lag - 1], ac[lag], ac[lag + 1]
            d = a - 2 * b + c
            return lag + (0.5 * (a - c) / d if d else 0)
    return None


def main():
    rate = float(sys.argv[2])
    s = array.array("h")
    s.frombytes(open(sys.argv[1], "rb").read())
    left, right = s[0::2], s[1::2]
    win = int(0.01 * rate)
    quiet_need = int(0.6 / 0.01)
    quiet, t0 = 0, None
    for w in range(0, len(left) - win, win):             # 10 ms windows: the first loud one after 0.6 s of quiet ones
        if ac_rms(left[w:w + win]) < 30:
            quiet += 1
        else:
            if quiet >= quiet_need:
                t0 = w
                break
            quiet = 0
    if t0 is None:
        print("FAIL sound: no start found (no tone after a silence)")
        return 1
    part = PART * FRAME * rate
    fails, ref = 0, None
    for k, (name, want) in enumerate(PARTS):
        a = int(t0 + k * part + 0.1 * rate)
        b = a + int(0.3 * rate)
        if b > len(left):
            print(f"FAIL sound {name}: the recording ends at {len(left) / rate:.2f} s")
            return 1
        for side, ch in (("left", left), ("right", right)):
            seg = list(ch[a:b])
            rms = ac_rms(seg)
            if want is None:
                ok = ref is not None and rms < 0.01 * ref
                print(f"{'pass' if ok else 'FAIL'} sound {name} {side}: rms {rms:.1f} (a tone had {ref:.1f})")
            else:
                p = period(seg[:6000])
                ok = p is not None and abs(rate / p - want) / want < 0.02 and rms > 200
                ref = rms if ref is None else min(ref, rms)
                got = f"{rate / p:.1f} Hz" if p else "no period"
                print(f"{'pass' if ok else 'FAIL'} sound {name} {side}: {got}, want {want:.1f} Hz, rms {rms:.1f}")
            fails += not ok
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
