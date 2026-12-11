; SPDX-License-Identifier: CERN-OHL-S-2.0
; The mapper bench (spec docs/specs/gameboy.md S5): a table interpreter. make_banks.py puts the table at TABLE in bank 0 and the bank's
; own number at offset 0 of every bank; the table says which mapper registers to write and which bytes to read back.
;
;   0                     end: the pass signature
;   1, addr lo, hi, v     write v to addr
;   2, addr lo, hi, v     read addr, it must be v (else the fail signature, with A = the low byte of the table position)
;   3, n                  wait n x 65536 loop rounds (7 M-cycles each: 0.4375 s, half that at double speed)
;   4                     switch to double speed (Game Boy Color: KEY1 and STOP); KEY1 b7 must then say double speed
;
; The signatures are Mooneye's: B C D E H L = 3 5 8 13 21 34 for pass, all 0x42 for fail (tb_gb --mooneye).

DEF TABLE EQU $0200

SECTION "entry", ROM0[$0100]
    nop
    jp start
    ds $150 - @, 0                ; the header: rgbfix and make_banks.py fill it

SECTION "main", ROM0[$0150]
start:
    di
    ld sp, $DFFE
    ld hl, TABLE
next:
    ld a, [hl+]
    or a
    jr z, on_pass
    dec a
    jr z, op_write
    dec a
    jr z, op_check
    dec a
    jr z, op_wait
    dec a
    jr z, op_speed
    jr on_fail
op_write:
    ld e, [hl]
    inc hl
    ld d, [hl]
    inc hl
    ld a, [hl+]
    ld [de], a
    jr next
op_check:
    ld e, [hl]
    inc hl
    ld d, [hl]
    inc hl
    ld a, [de]
    cp [hl]
    inc hl
    jr z, next
    jr on_fail
op_wait:
    ld c, [hl]
    inc hl
.outer:
    ld de, 0
.inner:
    dec de
    ld a, d
    or e
    jr nz, .inner
    dec c
    jr nz, .outer
    jr next
op_speed:
    ld a, $30
    ldh [$FF00], a                ; no button line selected: STOP switches the speed instead of waiting for a button
    ld a, 1
    ldh [$FF4D], a
    stop
    ldh a, [$FF4D]
    bit 7, a
    jr z, on_fail
    jr next
on_pass:
    ld b, 3
    ld c, 5
    ld d, 8
    ld e, 13
    ld h, 21
    ld l, 34
    ld b, b
.stop:
    jr .stop
on_fail:
    ld a, l
    ld b, $42
    ld c, b
    ld d, b
    ld e, b
    ld h, b
    ld l, b
    ld b, b
.stop:
    jr .stop
    ASSERT @ <= TABLE
