# Third-party parts

| Part | From | Licence |
| --- | --- | --- |
| `rtl/*.vhd`, `study/console/*.vhd`, `study/rdp/*.vhd` and the ports in `study/cpu/cpu_tang.vhd` and `study/full/cpu_tang.vhd`, changed for this FPGA, and what `measure/setup.sh` fetches | [N64_MiSTer](https://github.com/MiSTer-devel/N64_MiSTer) by Robert Peip, at the commit in `measure/upstream` | GPL-3.0 |
| `tools/saves.txt`, the lists' entries for what a game saves in | `N64-database.txt` of N64_MiSTer, and `mupen64plus.ini` of [mupen64plus-core](https://github.com/mupen64plus/mupen64plus-core) | GPL-3.0 and GPL-2.0-or-later |
| `rtl/ddr3/`, `fpga/n64/ddr3_boundary_check.py`, and the DDR3's pins, clocks and pads in `fpga/n64/top.v` and `top.cst` | [EspressoTang](https://github.com/aquasock/EspressoTang) at `e2d8907`, from [TinyVCMI](https://github.com/aquasock/TinyVCMI) | GPL-3.0-only |
| `study/ae350/ahb_*.v` and the ties of the AE350 in `study/ae350/ae350_rsp.v` | EspressoTang at `e2d8907`, from TinyVCMI and TinyNES, changed here | GPL-3.0-only |
| `rtl/gowin/dvi_tx.v` | TinyVCMI | GPL-3.0-only |
| `rtl/hdmi/` but for `hdmi_sound.sv`, which is made here | [hdl-util/hdmi](https://github.com/hdl-util/hdmi), Copyright (c) 2019 Sameer Puri, through EspressoTang at `e2d8907`, which changed `hdmi.sv` for the pixel clock's timing | MIT, `rtl/hdmi/LICENSE-MIT` |
| `study/rsp/s2d.c`, the 2D program's backgrounds | `src/uCodes/S2DEX.cpp` of [GLideN64](https://github.com/gonetz/GLideN64) at `a04081ad6a966a9413bea63a55f502e0dc98bb18`, by Sergey Lipskiy (gonetz) and its contributors, changed here | GPL-2.0-only, `LICENSES/GPL-2.0.txt` |
| `fpga/nextpnr/`, changes to [nextpnr](https://github.com/YosysHQ/nextpnr) | made here | ISC, as nextpnr |
| `fpga/apicula/`, a change to [Apicula](https://github.com/YosysHQ/apicula) | made here | MIT, as Apicula |

`docs/mario64_ending.png` shows Super Mario 64, whose characters and pictures are Nintendo's; it is not under this
repository's licence.

In `rtl/ddr3/`, `wr_core.v`, `ctrl_glue.v` and `ddr3_ctl.v` are changed; the changes name
EspressoN64.

Used but not in this repository: [nemu64-test](https://github.com/thelemmy/nemu64-test)
(MIT), whose cartridge starts with libdragon's IPL3,
[mupen64plus-rsp-hle](https://github.com/mupen64plus/mupen64plus-rsp-hle) (GPL-2.0-or-later), which
`study/ae350/rsp.sh` builds into the AE350's program from a copy of its own, the testbench of TinyVCMI's AE350
bridge, and the toolchain.
