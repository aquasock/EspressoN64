# SPDX-License-Identifier: GPL-3.0-or-later
# What stands in for the N64's PIF ROM: no code of Nintendo's. It does what a
# cartridge's own boot code (at 0x40 of the ROM) relies on:
#
#   - the CPU's status and configuration as after a power-up;
#   - the cartridge's bus timing set from the ROM's first word;
#   - 0x40 to 0xFFF of the ROM in the RSP's DMEM, with the PIF ROM locked
#     before it runs, and a jump to it;
#   - s3 to s7: from a disk, the television's standard, a warm start, the CIC's
#     seed and version, as the PIF leaves them in its RAM; t3 and sp.
#
# The part that locks the ROM cannot run from the ROM, so it runs from IMEM.
# Boot code that checks what the PIF ROM left in IMEM will not find it.
    .set noreorder
    .set noat
    .equ TV, 1                          # NTSC
    .globl _start
_start:
    li      $8, 0x34000000              # CU0, CU1, FR; no BEV, no interrupts
    mtc0    $8, $12
    li      $8, 0x0006e463
    mtc0    $8, $16
    mtc0    $0, $13
    mtc0    $0, $9
    mtc0    $0, $11
    lui     $8, 0xa404                  # the RSP halted, no interrupt
    li      $9, 0x000a
    sw      $9, 0x10($8)
1:  lw      $9, 0x18($8)                # its DMA at rest
    bnez    $9, 1b
    nop
    lui     $8, 0xa460                  # the cartridge port reset
    li      $9, 3
    sw      $9, 0x10($8)
    lui     $8, 0xa440                  # no picture
    li      $9, 0x3ff
    sw      $9, 0x0c($8)
    sw      $0, 0x24($8)
    sw      $0, 0x10($8)
    lui     $8, 0xa450                  # no sound
    sw      $0, 0x00($8)
    sw      $0, 0x04($8)

    lui     $8, %hi(inner)              # the rest into IMEM
    addiu   $8, $8, %lo(inner)
    lui     $9, %hi(inner_end)
    addiu   $9, $9, %lo(inner_end)
    lui     $10, 0xa400
    ori     $10, $10, 0x1000
1:  lw      $11, 0($8)
    addiu   $8, $8, 4
    sw      $11, 0($10)
    bne     $8, $9, 1b
    addiu   $10, $10, 4
    lui     $10, 0xa400
    ori     $10, $10, 0x1000
    jr      $10
    nop

inner:
    lui     $12, 0xbfc0
1:  lw      $9, 0x7fc($12)              # the PIF has set its RAM up
    andi    $9, $9, 0x80
    bnez    $9, 1b
    nop
    lw      $13, 0x7e4($12)
    li      $9, 0x10                    # lock the ROM
    sw      $9, 0x7fc($12)

    lui     $8, 0xb000                  # the cartridge's timing
    lui     $10, 0xa460
    lw      $9, 0($8)
    sw      $9, 0x14($10)
    srl     $11, $9, 8
    sw      $11, 0x18($10)
    srl     $11, $9, 16
    sw      $11, 0x1c($10)
    srl     $11, $9, 20
    sw      $11, 0x20($10)

    lui     $11, 0xa400                 # its boot code
    li      $14, 0xfc0
1:  lw      $9, 0x40($8)
    addiu   $8, $8, 4
    addiu   $14, $14, -4
    sw      $9, 0x40($11)
    bnez    $14, 1b
    addiu   $11, $11, 4

    srl     $19, $13, 19                # s3: from a disk
    andi    $19, $19, 1
    srl     $23, $13, 18                # s7: the CIC's version
    andi    $23, $23, 1
    srl     $21, $13, 17                # s5: a warm start
    andi    $21, $21, 1
    srl     $22, $13, 8                 # s6: its seed
    andi    $22, $22, 0xff
    li      $20, TV                     # s4
    lui     $11, 0xa400                 # t3
    addiu   $11, $11, 0x40
    lui     $29, 0xa400
    addiu   $29, $29, 0x1ff0
    jr      $11
    move    $31, $0
inner_end:
