# EspressoN64

A Nintendo 64 for the Sipeed Tang Console 138K, built with open tools. It boots
Super Mario 64 with its picture on HDMI, too slowly to play: the console's clock is at
39% of a real one's, the CPU's at 26%. There is no sound yet, and the controller is the
PC's keyboard, which has not been tried on the board.
GPL-3.0-or-later, but for the parts `THIRD_PARTY.md` names; an FPGA image holds
GPL-3.0-only code.

It starts from [MiSTer's N64 core](https://github.com/MiSTer-devel/N64_MiSTer)
(GPL-3.0), of which `rtl/` holds the units changed here.

- `fpga/n64/` is the console's image. After `measure/setup.sh`, `build.sh` makes the
  netlist and `pnr.sh NETLIST OUT SEED...` places and routes it; "The image" below has
  the settings; `fpga/sta.py OUT/sN/sta.json` is the timing, which nextpnr's own does not
  cover whole. `place.py` keeps the DDR3's logic where an image that works has it;
  after a change to that logic, `LOCK=0` places it afresh and `ddr3_lock.py` keeps the
  places of an image that passed on the board. `ddr3_only.sh` builds its DDR3 alone, which says how it trained:
  `tools/ddr3_line.py`.
- `tools/run_test.py --rom CART.z64 FILE.core TEXT` loads both through EspressoTang
  (whose `tools/core_file.py` makes the `.core`) and keeps what the cartridge prints.
- `tools/play.py FILE.core CART.z64` loads both and plays with the PC's keyboard: arrows
  for the stick, X and C for A and B, Z, Enter for start, Q to end.
- `rtl/gowin/` joins MiSTer's console to the board, `rtl/ddr3/` is the DDR3 controller,
  `boot/` the boot ROM and a small cartridge, `sim/` the simulations: `sys_build.sh`
  makes the board's system, `build.sh` MiSTer's console alone.
- `fpga/dsp_test/` tests the FPGA's multipliers: `build.sh [SEED]`, then
  `tools/run_test.py FILE.core TEXT` loads it through EspressoTang, and
  `tools/dsp_line.py < TEXT` judges what it said.
- `measure/` synthesises and places MiSTer's units one at a time for this FPGA
  and lists their slowest paths; `measure/setup.sh` says how. `measure/proof/run.sh`
  checks that the changed units do what the originals do.

The toolchain is Tang-Build's, beside this repository, with TinyVCMI's and
EspressoTang's tools. Packing multipliers needs
[Apicula](https://github.com/aquasock/apicula/tree/epic/gw5ast138c) from `4128ace` on.

## The image

The whole console fills 84% of the slots, which the usual flow does not route. The image
that runs has its placement in `fpga/n64/image_place.txt.gz`, put together from two others:

    bash fpga/n64/build.sh
    PLACED=$PWD/fpga/n64/image_place.txt.gz LOCK=all CONSOLE_X=30 SDC=$PWD/fpga/n64/image.sdc \
    R2_FILE=$PWD/fpga/n64/image_router.cfg \
    NEXTPNR_EXTRA="--router router2 --router2-tmg-ripup" \
        bash fpga/n64/pnr.sh build/syn/top.json build/image 42
    python3 fpga/sta.py build/image/s42/sta.json

`image.sdc` asks more of the router than the clocks need; `sta.py` holds the result to
the clocks. `NEXTPNR_HIMBAECHEL` must name a nextpnr with `fpga/nextpnr/`'s two patches:
`router.patch` lets router2 work at this density, and `timing.patch`, for
`gowin_arch_gen.py`, adds the multipliers' delays and mends those of a block RAM's port B.
They go on nextpnr as TinyVCMI patches it, after its `tools/nextpnr_reuse.patch` and
`tools/nextpnr_arcs.patch`.

## Found

On the board: [nemu64-test](https://github.com/thelemmy/nemu64-test) starts 618 of its
tests and prints the same 89 failure lines as the simulation as far as that went. The
next, "Privilege: kernel->user via ERET and trap return", stops MiSTer's CPU, which takes
an exception handler for user code; `rtl/cpu_cop0.vhd` mends that. Of the tests from there
on it now stops at the 28th, "Reserved integer/COP0 encodings raise RI".

Six of six images with the DDR3's logic locked in place pass its memory test; without the
lock one of three did.

Super Mario 64 runs to its title screen, drawn as it should be. Texture filtering is on;
dithering, texture level of detail and the picture's filters are off, for their size.

Clocks: the console on 24.5 MHz, which is also the picture's pixel clock (640x480 at
58.4 Hz), the DDR3 at 312.5 MHz.

Multipliers: 102 of them on 128 of the 298 sites were right in 4,785,156 rounds
on the board (seed 1), and as late as Gowin's model says.

Speed: worst path after placement, mean of three seeds, a multiplier counted as
4.54 ns. Routing has not made it much different where it was tried.

| Unit | Needs | MiSTer's | Changed here |
| --- | --- | --- | --- |
| CPU | 10.67 ns | 24.4 ns | 21.0 ns |
| RSP | 16.0 ns | 31.0 ns | 27.7 ns |

Size: the CPU, RSP, RDP and VI together take 67,332 of 138,240 LUT4, 79 of 340
block RAMs and 160 of 298 multiplier sites.
