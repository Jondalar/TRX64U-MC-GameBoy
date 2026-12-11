#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G10, the app's half (spec docs/specs/gba.md): the clock arithmetic of app/lib/gba_clock.h against Python's datetime. Edges (leap days,
# month and year ends, 2000 and 2099), random times, weekday offsets, the round trip, and the clock at load: saved + time off, saved when
# there is no wall clock, the wall clock when nothing is saved.
#   check_clock.py CLOCK_TEST [--frozen]      --frozen: the control, which expects the saved clock unchanged after time off; must fail
import datetime as dt
import random
import subprocess
import sys

EPOCH = dt.datetime(1970, 1, 1)
STATUS_24H = 0x40


def bcd(v):
    return (v // 10) << 4 | v % 10


def clock(t, wd_off):
    """The 8 bytes of the clock at Unix time t; the weekday counts from Sunday = 0, plus the game's offset."""
    d = EPOCH + dt.timedelta(seconds=t)
    wd = ((d.weekday() + 1) % 7 + wd_off) % 7
    return [bcd(d.year % 100), bcd(d.month), bcd(d.day), bcd(wd), bcd(d.hour), bcd(d.minute), bcd(d.second), STATUS_24H]


def unix(y, mo, d, h=0, mi=0, s=0):
    return int((dt.datetime(y, mo, d, h, mi, s) - EPOCH).total_seconds())


def main():
    frozen = "--frozen" in sys.argv
    exe = [a for a in sys.argv[1:] if a != "--frozen"][0]
    rng = random.Random(10)
    times = [unix(2000, 1, 1), unix(2000, 2, 28, 23, 59, 59), unix(2000, 2, 29, 12), unix(2000, 3, 1), unix(2023, 2, 28, 23, 59, 59),
             unix(2024, 2, 29, 23, 59, 59), unix(2024, 12, 31, 23, 59, 59), unix(2099, 12, 31, 23, 59, 59), unix(2026, 12, 11, 3, 4, 5)]
    times += [rng.randrange(unix(2000, 1, 1), unix(2099, 12, 31, 23, 59, 59)) for _ in range(300)]
    reqs, want = [], []
    for t in times:
        wd = rng.randrange(7)
        reqs.append(f"F {t} {wd}")
        want.append(" ".join(f"{b:02x}" for b in clock(t, wd)))
        reqs.append("T " + " ".join(f"{b:x}" for b in clock(t, wd)))
        want.append(f"{t} {wd}")
    for bad in ([0x99, 0x13, 1, 0, 0, 0, 0, 0x40], [0x24, 2, 0x32, 0, 0, 0, 0, 0x40], [0x24, 2, 1, 0, 0x24, 0, 0, 0x40], [0x24, 0, 1, 0, 0, 0, 0, 0x40]):
        reqs.append("T " + " ".join(f"{b:x}" for b in bad))
        want.append("no")
    # the clock at load
    for i in range(60):
        t = rng.randrange(unix(2000, 1, 1), unix(2090, 1, 1))
        wd = rng.randrange(7)
        stamp = rng.randrange(unix(2020, 1, 1), unix(2030, 1, 1))
        off = rng.choice([0, 1, 59, 3600, 86399, 86400, 40 * 86400 + 7, rng.randrange(10 ** 8)])
        saved = clock(t, wd)
        b = " ".join(f"{x:x}" for x in saved)
        reqs.append(f"L 1 {b} {stamp} {stamp + off}")
        want.append("0 " + " ".join(f"{x:02x}" for x in (saved if frozen else clock(t + off, wd))))
    saved = clock(unix(2024, 2, 28, 23, 59, 58), 3)
    b = " ".join(f"{x:x}" for x in saved)
    reqs.append(f"L 1 {b} {unix(2026, 1, 1)} 0")                                    # no wall clock: the saved clock stands
    want.append("1 " + " ".join(f"{x:02x}" for x in saved))
    reqs.append(f"L 1 {b} 0 {unix(2026, 1, 1)}")                                    # no stamp saved: it stands too
    want.append("1 " + " ".join(f"{x:02x}" for x in saved))
    now = unix(2026, 12, 11, 3, 4, 5)
    reqs.append(f"L 0 {b} 0 {now}")                                                  # nothing saved: the wall clock
    want.append("2 " + " ".join(f"{x:02x}" for x in clock(now, 0)))
    reqs.append(f"L 1 99 13 1 0 0 0 0 40 0 {now}")                                   # a saved clock that is no date: the wall clock
    want.append("2 " + " ".join(f"{x:02x}" for x in clock(now, 0)))
    reqs.append(f"L 0 {b} 0 0")                                                      # neither: 2000-01-01
    want.append("3 " + " ".join(f"{x:02x}" for x in clock(unix(2000, 1, 1), 0)))
    out = subprocess.run([exe], input="\n".join(reqs) + "\n", capture_output=True, text=True).stdout.splitlines()
    bad = 0
    for q, w, g in zip(reqs, want, out + [""] * (len(want) - len(out))):
        if g != w:
            bad += 1
            if bad <= 8:
                print(f"FAIL clock {q}: got {g!r}, want {w!r}")
    print(f"{'ok  ' if not bad else 'FAIL'} clock arithmetic: {len(want) - bad} of {len(want)} as Python's datetime says")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
