#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The sound bench (spec docs/specs/gameboy.md S8): reads tb_gb's recording (s16le stereo, 48 kHz) of make_sound.py's image and checks
# every part: the period of a tone part by autocorrelation (within 2 %), on both sides; silence where the sound is off.
#
#   check_sound.py RECORDING.raw
import array
import sys

sys.path.insert(0, __import__("os").path.dirname(__file__))
from make_sound import PARTS, WAIT  # noqa: E402

RATE = 48000
PART = int(WAIT * 0.4375 * RATE)


def period(x):
    m = sum(x) / len(x)
    x = [v - m for v in x]
    e = sum(v * v for v in x)
    if e == 0:
        return None, 0.0
    ac = {}
    for lag in range(20, 400):
        ac[lag] = sum(x[i] * x[i + lag] for i in range(0, len(x) - lag, 2)) / e * 2
    top = max(ac.values())
    for lag in range(21, 399):                           # the first local peak near the top: the period, not a multiple of it
        if ac[lag] >= 0.85 * top and ac[lag] >= ac[lag - 1] and ac[lag] >= ac[lag + 1]:
            # parabolic refinement
            a, b, c = ac[lag - 1], ac[lag], ac[lag + 1]
            d = a - 2 * b + c
            return lag + (0.5 * (a - c) / d if d else 0), top
    return None, top


def main():
    s = array.array("h")
    s.frombytes(open(sys.argv[1], "rb").read())
    left, right = s[0::2], s[1::2]
    thr = 64
    quiet = int(0.6 * RATE)
    run = 0
    t0 = None
    for i, v in enumerate(left):                        # the first sound after 0.6 s of silence: square 1 starts
        if abs(v) < thr:
            run += 1
        else:
            if run >= quiet:
                t0 = i
                break
            run = 0
    if t0 is None:
        print("FAIL sound: no start found (no tone after a silence)")
        return 1
    fails = 0
    ref_rms = None
    for k, (name, want) in enumerate(PARTS):
        a = t0 + k * PART + int(0.15 * RATE)
        b = a + int(0.5 * RATE)
        if b > len(left):
            print(f"FAIL sound {name}: the recording ends at {len(left) / RATE:.2f} s")
            return 1
        for side, ch in (("left", left), ("right", right)):
            seg = list(ch[a:b])
            m = sum(seg) / len(seg)
            rms = (sum((v - m) ** 2 for v in seg) / len(seg)) ** 0.5
            if want is None:
                ok = ref_rms is not None and rms < 0.01 * ref_rms
                print(f"{'pass' if ok else 'FAIL'} sound {name} {side}: rms {rms:.1f} (a tone had {ref_rms:.1f})")
            else:
                p, _ = period(seg[:8000])
                ok = p is not None and abs(p - want) / want < 0.02 and rms > 200
                ref_rms = rms if ref_rms is None else min(ref_rms, rms)
                got = f"{RATE / p:.1f} Hz" if p else "no period"
                print(f"{'pass' if ok else 'FAIL'} sound {name} {side}: {got}, want {RATE / want:.1f} Hz, rms {rms:.1f}")
            fails += not ok
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
