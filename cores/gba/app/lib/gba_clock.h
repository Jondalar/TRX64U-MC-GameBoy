// SPDX-License-Identifier: CERN-OHL-S-2.0
// The cartridge clock's arithmetic (spec docs/specs/gba.md D4, G10): civil dates, the clock's 8 bytes {year, month, day, weekday, hour,
// minute, second, status} in BCD, and the clock a cartridge gets at load. No SDK call: sim/rtc/clock_test.cpp checks these functions on
// the host against Python's datetime.
#pragma once
#include <stdint.h>

namespace gba_clock {

// days since 1970-01-01 of a civil date, and back (Howard Hinnant's algorithms, proleptic Gregorian)
inline int64_t days_from_civil(int y, unsigned m, unsigned d)
{
    y -= m <= 2;
    const int64_t era = (y >= 0 ? y : y - 399) / 400;
    const unsigned yoe = (unsigned)(y - era * 400);
    const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + (int64_t)doe - 719468;
}
inline void civil_from_days(int64_t z, int &y, unsigned &m, unsigned &d)
{
    z += 719468;
    const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    const unsigned doe = (unsigned)(z - era * 146097);
    const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const unsigned mp = (5 * doy + 2) / 153;
    d = doy - (153 * mp + 2) / 5 + 1;
    m = mp < 10 ? mp + 3 : mp - 9;
    y = (int)(yoe + era * 400) + (m <= 2);
}

inline uint8_t bcd(unsigned v) { return (uint8_t)((v / 10) << 4 | v % 10); }
inline unsigned unbcd(uint8_t v) { return (v >> 4) * 10 + (v & 15); }
const uint8_t STATUS_24H = 0x40;
// the clock at Unix time `t`; `wd_off` is the game's own weekday minus the real one (a game may count weekdays from another day)
inline void rtc_from_unix(uint64_t t, unsigned wd_off, uint8_t r[8])
{
    const int64_t days = (int64_t)(t / 86400);
    int y;
    unsigned m, d;
    civil_from_days(days, y, m, d);
    const unsigned secs = (unsigned)(t % 86400);
    r[0] = bcd((unsigned)(y % 100));
    r[1] = bcd(m);
    r[2] = bcd(d);
    r[3] = bcd((unsigned)((days + 4) % 7 + wd_off) % 7);   // 1970-01-01 was a Thursday; Sunday is 0
    r[4] = bcd(secs / 3600);
    r[5] = bcd(secs / 60 % 60);
    r[6] = bcd(secs % 60);
    r[7] = STATUS_24H;
}
// the Unix time of a clock and its weekday offset; false: not a date
inline bool rtc_to_unix(const uint8_t r[8], uint64_t &t, unsigned &wd_off)
{
    const unsigned y = unbcd(r[0]), m = unbcd(r[1]), d = unbcd(r[2]), h = unbcd(r[4] & 0x3F), mi = unbcd(r[5]), s = unbcd(r[6]);
    if (y > 99 || m < 1 || m > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59) return false;
    const int64_t days = days_from_civil(2000 + (int)y, m, d);
    t = (uint64_t)(days * 86400 + h * 3600 + mi * 60 + s);
    wd_off = (unbcd(r[3]) % 7 + 7 - (unsigned)((days + 4) % 7)) % 7;
    return true;
}

enum class ClockFrom { Saved, SavedStill, Wall, Default };
// the clock a cartridge gets at load: the saved one (`have`, `saved`, written at Unix time `stamp`) advanced by the time off, when the wall
// clock (`now`, 0: none) says how long that was; otherwise the wall clock; otherwise 2000-01-01 0:00:00
inline ClockFrom rtc_at_load(bool have, const uint8_t saved[8], uint64_t stamp, uint64_t now, uint8_t out[8])
{
    uint64_t t;
    unsigned wd = 0;
    if (have && rtc_to_unix(saved, t, wd)) {
        if (now && stamp && now >= stamp) {
            rtc_from_unix(t + (now - stamp), wd, out);
            return ClockFrom::Saved;
        }
        for (int i = 0; i < 8; i++) out[i] = saved[i];
        return ClockFrom::SavedStill;
    }
    rtc_from_unix(now ? now : (uint64_t)days_from_civil(2000, 1, 1) * 86400, 0, out);
    return now ? ClockFrom::Wall : ClockFrom::Default;
}

}  // namespace gba_clock
