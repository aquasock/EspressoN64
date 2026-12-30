/* SPDX-License-Identifier: GPL-3.0-or-later */
ENTRY(_start)
SECTIONS {
    . = 0x5c000000;
    .all : { *(.text.start) *(.text*) *(.rodata*) *(.srodata*) __data_start = ALIGN(4); *(.data*) *(.sdata*) . = ALIGN(8); }
    .bss : { __bss_start = .; *(.sbss*) *(.bss*) *(COMMON) . = ALIGN(8); __bss_end = .; }
}
