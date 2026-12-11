; SPDX-License-Identifier: CERN-OHL-S-2.0
; The button bench (spec docs/specs/gameboy.md S9, tb_gb --pad-test): reads P1 (FF00) without end, the D-pad selected into B, the buttons
; selected into C, nothing selected into D; E = 0x5A says it runs.
SECTION "entry", ROM0[$0100]
    nop
    jp start
    ds $150 - @, 0

SECTION "main", ROM0[$0150]
start:
    di
    ld e, $5A
.loop:
    ld a, $20                   ; P14 low: the D-pad
    ldh [$FF00], a
    REPT 4
    ldh a, [$FF00]
    ENDR
    ld b, a
    ld a, $10                   ; P15 low: the buttons
    ldh [$FF00], a
    REPT 4
    ldh a, [$FF00]
    ENDR
    ld c, a
    ld a, $30                   ; neither
    ldh [$FF00], a
    REPT 4
    ldh a, [$FF00]
    ENDR
    ld d, a
    jr .loop
