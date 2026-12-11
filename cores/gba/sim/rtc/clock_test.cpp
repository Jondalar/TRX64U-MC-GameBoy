// SPDX-License-Identifier: CERN-OHL-S-2.0
// The app's clock arithmetic (app/lib/gba_clock.h) on the host, driven by check_clock.py, which knows the answers from Python's datetime.
// One request per line on stdin, one answer per line on stdout (bytes in hex):
//   F t wd                        rtc_from_unix(t, wd)                       -> 8 bytes
//   T b0 .. b7                    rtc_to_unix                                -> "t wd" or "no"
//   L have b0 .. b7 stamp now     rtc_at_load(have, saved, stamp, now)       -> from (0 saved, 1 saved still, 2 wall, 3 default) and 8 bytes
#include <cstdio>
#include <cstring>
#include "../../app/lib/gba_clock.h"

using namespace gba_clock;

int main()
{
    char op[4];
    while (scanf("%3s", op) == 1) {
        uint8_t r[8], o[8];
        unsigned v[8];
        if (!strcmp(op, "F")) {
            unsigned long long t;
            unsigned wd;
            if (scanf("%llu %u", &t, &wd) != 2) return 2;
            rtc_from_unix(t, wd, o);
        } else if (!strcmp(op, "T")) {
            for (int i = 0; i < 8; i++) { if (scanf("%x", &v[i]) != 1) return 2; r[i] = (uint8_t)v[i]; }
            uint64_t t;
            unsigned wd;
            if (rtc_to_unix(r, t, wd)) printf("%llu %u\n", (unsigned long long)t, wd);
            else printf("no\n");
            continue;
        } else if (!strcmp(op, "L")) {
            unsigned have;
            unsigned long long stamp, now;
            if (scanf("%u", &have) != 1) return 2;
            for (int i = 0; i < 8; i++) { if (scanf("%x", &v[i]) != 1) return 2; r[i] = (uint8_t)v[i]; }
            if (scanf("%llu %llu", &stamp, &now) != 2) return 2;
            printf("%d ", (int)rtc_at_load(have != 0, r, stamp, now, o));
        } else return 2;
        for (int i = 0; i < 8; i++) printf("%02x%s", o[i], i < 7 ? " " : "\n");
    }
    return 0;
}
