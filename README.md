# EspressoN64

A Nintendo 64 for the Sipeed Tang Console 138K, built with open tools. It boots
Super Mario 64 with its picture on HDMI. The image of `fpga/n64/` is too slow to play. That of
`study/ae350/`, where the board's AE350 processor does the RSP's work, runs the title and the
demos at full speed, 29 new pictures a second. It used to stop within 40 s on a wrong byte from the
DDR3; since the DDR3's training sets the read delay lower it has not, in a run of six minutes too.
It plays a recorded speedrun of the Japanese version from power-on to the ending. Six of [PeterLemon's test programs](https://github.com/PeterLemon/N64)
run on it as they are. Its sound comes over HDMI with the picture. The controller is the PC's
keyboard, which has not been tried on the board.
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
- `tools/tas_rom.py GAME.z64 RUN.m64 OUT.z64` puts a recording of Mupen64's behind Super Mario 64
  (Japan), which then plays it by itself, frame for frame: a long test of the CPU. `study/ae350/rsp.sh`
  makes the result ready for the board. Neither game nor recording is here. The one it was tried with is
  ["1 Key"](https://tasvideos.org/7161S) by Tyler Kehne, MKDasher, sonicpacker, Snark, SilentSlayers,
  Gaehne D, Eru, ToT, Plush, sm64expert, dar gos, Superdavo0001, IsaacA and Dabs, from TASVideos.
- `rtl/hdmi/` sends the picture with sound over HDMI; `hdmi_sound.sv` there ties
  [hdl-util's transmitter](https://github.com/hdl-util/hdmi) to the console's picture.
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

## The study: how to reach a real console's speed

`study/` holds what logs 4 to 20 measured. Nothing in it is part of the image that runs.

- `study/core/` is a small integer CPU of nine short steps with a second cache for code and
  data, to see what this FPGA can do: `check.sh` runs random programs on it beside an
  interpreter and says what misses cost, `speed.sh SEED...` routes it alone. It has no
  floating point, multiplier, divider or system registers.
- `study/cpu/`: the full CPU with floating point: `check.sh` runs random programs on it and on an
  interpreter and compares every register write and the memories, `speed.sh SEED...` routes it alone.
  `boot.sh` puts it into the simulated console in the place of MiSTer's, through `bridge.v`
  and `cpu_tang.vhd`: `build/cpu_boot/n64_sim ROM.z64 build/pif.hex --ppm FILE` then runs a
  cartridge, about six minutes for a second of the game, and keeps pictures of it.
- `study/full/` is the console of `study/rdp/` with that CPU in it, on a clock of its own and with its
  own way to the DDR3 (`cpu_port.v`). `sim.sh` simulates it on the board's clocks with the DDR3's
  delays; `build.sh SEED...` routes it without the RSP, for timing only. At 75% of the slots
  four of seven seeds passed with the CPU at 69.4 MHz and the RDP at 45 MHz.
- `study/rsp/` does the RSP's geometry (`geo.c`) and sound on the AE350 under EspressoOS: `build.sh`
  makes the program, `run.py ADDRESS` runs it once on the board, `console.py` works out from the
  memory's counters what the times become in the console. The sound is
  [mupen64plus-rsp-hle](https://github.com/mupen64plus/mupen64plus-rsp-hle)'s, not in this repository.
  `setup.v` is the FPGA's part: it makes the RDP's triangles from three corners. `setup.sh [PACK]`
  checks it against exact sums, `setup_speed.sh SEED...` routes it alone.
- `study/ae350/` is the console of `study/full/` with the AE350 in the place of the RSP and `study/rsp/setup.v`
  in front of the RDP. `ae350_rsp.v` says what the AE350 sees and where. `sim.sh` simulates it, with a
  bus master in the place of the AE350 and then with an RV32IMF processor (`soc_iss.cpp`) that runs the
  AE350's own program. `build.sh SEED...` routes it, at 78% of the slots; `hdmi.sh` makes `rtl/hdmi/` into plain
  Verilog for it with yosys-slang.
  `pack.py` puts a program for the AE350 behind a cartridge, where its boot ROM finds it. `test.sh OUT.z64`
  makes the test of all its ways into the console, which passes on the board; `test.py` reads what it says. `trim.py` leaves the diagnostics out of the DDR3's logic, and `trim_test.sh` compares
  the training with and without them. `speed.sh OUT.z64 JOBS.pak` makes a cartridge that
  times `geo.c` on recorded jobs inside the console, and `speed.py` reads what it says.
  `rsp.sh GAME.z64 OUT.z64` puts the RSP's program for games (`rsp.c`) behind a game: its graphics are
  `geo.c`'s, its sound mupen64plus-rsp-hle's as `study/rsp/port.py` changes it for this memory, which
  `study/rsp/port_test.sh JOBS.pak` checks. If it stops, it shows why in hexadecimal on the game's
  picture; it watches its own program and variables, says on which side of the bridge's store a wrong
  word arose, and `DEFS=-DCHECK=1` counts wrong reads too.
  `play.py GAME.z64 FILE.core...` runs a game on the board until that happens, for `SECONDS` (50) at most.
  In simulation `BADMEM=` (`study/full/sim.cpp`) and `BADBUS=` (`soc_iss.cpp`) plant such a wrong byte on either side.
  `ratio.sh SEED_DIR OUT_DIR N:M...` packs a routed design again with other clocks for the AE350's bus and
  the DDR3, for tests only. `mem.sh OUT.z64` makes a memory test of one minute for the AE350, `mem.py`
  reads what it says, and `wake.py` changes a cartridge's boot code so that the test runs beside it. `burst_test.sh` tries the AE350's bridge with the
  bursts its caches make, by TinyVCMI's testbench.
- `fpga/sta.py` judges a routed design, `fpga/path.py` shows its slowest paths cell by cell.
- `study/ddr3/latency.sh` measures how long a read waits in the DDR3 controller.
- `study/ddr3/storm.v` stands in the console's place and mixes reads and writes as several users would, checks every read
  and shows the DDR3's commands round each wrong one. `STORM=1 LOCK=regs DDR3_X=80 fpga/n64/ddr3_only.sh OUT 25 4 SEED...`
  builds it, `storm.py run` runs it on the board, where each lane's read delay can be changed meanwhile, and
  `storm_test.sh` simulates it with a planted fault.
- `study/console/build.sh SEED...` builds the console without its RSP and with the CPU on
  a clock of its own, from MiSTer's CPU and RDP cut into shorter steps. It is for timing
  only. The CPU there passed the parts of nemu64-test that the original does.
- `study/profile/pipe.c` counts the ticks a CPU loses in a game. It goes into the pure
  interpreter of [mupen64plus-core](https://github.com/mupen64plus/mupen64plus-core),
  with `prof_ins` called for each instruction and `prof_data` for each access;
  `sum.py` turns the counts into a share of a real CPU.
- `study/profile/fp.c` counts a game's floating point the same way, and what waiting for its
  results would cost.
- `study/rdp/` is an RDP that reads up to eight lines of the framebuffer or of a texture ahead
  and keeps its ninth bits in an SDRAM chip of their own (`RDP_fetch.vhd`, `n64_nine.v`).
  The picture for the HDMI port is in the DDR3, six fields of 640x240 with 16 bits a
  pixel, two of them woven when the game sends interlaced ones, with 12 lines on the chip
  (`n64_pic.v`; `pic_test.sh` tests it by itself, `shown.py` compares it with what was drawn).
  `n64_snd.v` brings the game's sound to the 48 kHz of HDMI on straight lines between its samples;
  `snd_test.sh` decodes what the HDMI port sends, picture and sound, and plants three faults.
  `play.sh new|old|mister FRAME.rdp...` counts the ticks it, the one before it and MiSTer's
  need for a frame, in simulation; `compare.py` says whether the first two leave the same
  memory. `record.c` keeps such frames from a cartridge of your own; none are here.
  With `TRACES=DIR` a CPU's reads and writes, kept by `cpu_trace.c`, compete with the RDP.
  `build.sh SEED...` routes the console with it, for timing only as `study/console/`;
  `check_test.sh` compares the DDR3's read checker changed there with the one in `rtl/ddr3/`.
  `train.patch` splits the DDR3 training's slowest steps; `train_test.sh` compares it the same way.

`fpga/apicula/pll_clocks.patch`, for `apycula/chipdb.py`, links seven more PLL outputs to
the global clock networks, so that six clocks from two PLLs reach them at once. The
database, and nextpnr's from it, are to be built again after it.

## Found

On the board: [nemu64-test](https://github.com/thelemmy/nemu64-test) starts 618 of its
tests and prints the same 89 failure lines as the simulation as far as that went. The
next, "Privilege: kernel->user via ERET and trap return", stops MiSTer's CPU, which takes
an exception handler for user code; `rtl/cpu_cop0.vhd` mends that. Of the tests from there
on it now stops at the 28th, "Reserved integer/COP0 encodings raise RI".

Six of six images with the DDR3's logic locked in place pass its memory test; without the
lock one of three did.

Super Mario 64 runs to its title screen, drawn as it should be. Texture filtering is on;
dithering (which `study/ae350/`'s image has), texture level of detail and the picture's filters are off, for their size.

Clocks: the console on 24.5 MHz, which is also the picture's pixel clock (640x480 at
58.4 Hz), the DDR3 at 312.5 MHz. In `study/ae350/` the console is on 48.684 MHz, 0.004% from a
real one's 48.682, so games and their music have the right speed; its CPU is on 68.2 MHz and the
picture on 25 MHz.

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
