# SPDX-License-Identifier: GPL-3.0-or-later
# In the place of a cartridge's boot code, where that is for another CIC than the 6102 (tools/boot_rom.py, which sets ORIG and
# SEED before this): it puts the game's own boot code, from behind the game, where the PIF would have, and starts it with the seed
# that it expects. pif.s, which is in the FPGA, always gives the 6102's. The game finds its header and boot code in DMEM as they were,
# and on the cartridge too: Banjo-Tooie reads its boot code there, and makes no picture if it is another. rsp.c puts it back (own_boot),
# for which the RSP is started once from here.
    .set noreorder
    .set noat
    .text
    .space 0x40
start:
    lui   $8, 0xa400
    ori   $9, $8, 0x1800            # from here it works in the RSP's IMEM, as DMEM is written over
    addiu $8, $8, mover - 0xa4000000
    li    $10, (end - mover) / 4
1:  lw    $11, 0($8)
    addiu $8, $8, 4
    sw    $11, 0($9)
    addiu $10, $10, -1
    bnez  $10, 1b
    addiu $9, $9, 4
    lui   $9, 0xa400
    ori   $9, $9, 0x1800
    jr    $9
    nop
mover:
    lui   $8, ORIG >> 16            # the game's boot code, behind the game
    lui   $9, 0xa400
    li    $10, 0xfc0 / 4
1:  lw    $11, 0($8)
    addiu $8, $8, 4
    sw    $11, 0x40($9)
    addiu $10, $10, -1
    bnez  $10, 1b
    addiu $9, $9, 4
    lui   $9, 0xa400                # what the 6105's looks for in IMEM; the list is mupen64plus-core's
    .irp  w, 0x3c0dbfc0, 0x8da807fc, 0x25ad07c0, 0x31080080, 0x5500fffc, 0x3c0dbfc0, 0x8da80024, 0x3c0bb000
    lui   $10, \w >> 16
    ori   $10, $10, \w & 0xffff
    sw    $10, 0x1000($9)
    addiu $9, $9, 4
    .endr
    lui   $9, 0xa404                # the RSP, until it is over: no interrupt, and as it was
    li    $10, 0x8d
    sw    $10, 0x10($9)
2:  lw    $10, 0x10($9)
    andi  $10, $10, 1
    beqz  $10, 2b
    li    $10, 4
    sw    $10, 0x10($9)
    li    $22, SEED
    lui   $11, 0xa400
    ori   $11, $11, 0x40
    lui   $29, 0xa400
    ori   $29, $29, 0x1ff0
    lui   $31, 0xa400
    ori   $31, $31, 0x1550
    jr    $11
    nop
end:
