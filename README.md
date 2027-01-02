# EspressoN64

A Nintendo 64 in the FPGA of the Sipeed Tang Console 138K, built with open tools.

![Mario, Peach and two Toads in the ending of Super Mario 64](docs/mario64_ending.png)

*The ending of Super Mario 64 (Japan), captured from the Tang's HDMI output.*

**It works: Super Mario 64 runs from power-on to its ending at full speed, with picture and sound over
HDMI.** It got there by playing TASVideos' recorded ["1 Key"](https://tasvideos.org/7161S) speedrun by
itself, glitches and all, three times out of three. The recording gives inputs for exact frames, so
an error in the CPU that moved Mario would most likely have ended it. The longest run was eleven minutes.

## What works, and what does not yet

| | |
| --- | --- |
| Super Mario 64 | the Japanese version from power-on to the ending, on the speedrun's way, which leaves out most levels, and ten minutes played by hand; the American one's title and demos |
| Speed | a median of 29 new pictures a second, of the 30 the game makes; the console's clock is within 0.004% of a real one's |
| Picture | 640x480 over HDMI, with dithering and interlaced modes |
| Sound | 48 kHz stereo over HDMI |
| Test programs | six of [PeterLemon's](https://github.com/PeterLemon/N64), as they are |
| Other games | see the [compatibility chart](docs/COMPATIBILITY.md): 30 games tried, 26 of them played by hand without a fault found |
| Controller | a Wii Classic Controller, as the first of the N64's; the other three ports are empty. `tools/play.py`, for the PC's keyboard, has not been tried |
| Menu, loading without a PC | by [EspressoTang](https://github.com/aquasock/EspressoTang)'s launcher, from its SD card, which the core reads the game from by itself |
| Saves | EEPROM, SRAM and Flash, kept on that card, and all three saved and loaded again on the board; Flash needs the BL616 firmware of EspressoTang's log 75 or later; no Controller Pak |

### The controller

A Wii Classic Controller on the dock's USB-A port, by an adapter that puts its two I2C lines on the port's data
lines (SDA on D+, SCL on D-). It is not USB: a USB gamepad does not work there. The stick's middle is where it is when the controller is
found, so leave it alone while plugging in.

| Classic Controller | N64 |
| --- | --- |
| left stick, cross | stick, cross |
| A, B, + | A, B, Start |
| L or ZR | Z |
| ZL | L |
| R | R |
| right stick | the four C buttons |
| Y, -, X | C left, C down, C right |

Home and - together leave a game started from EspressoTang's launcher. Which button is which can be changed in the launcher's
settings, but for the sticks; the table is what the core starts with (`study/rdp/wii_pad.v`).

### Saves

EEPROM, SRAM and Flash are MiSTer's, moved over the serial port by `study/rdp/n64_save.v`: in before the game starts, and out while it runs, whenever it has
written something. What a game saves in is in `tools/saves.txt`, by the cartridge's number. EspressoTang keeps the saves on its SD card, laid out as
MiSTer's are: SRAM and Flash have the four bytes of each word in reverse. The Controller Pak is not there.

## How it is made

It starts from [MiSTer's N64 core](https://github.com/MiSTer-devel/N64_MiSTer), whose video, sound
and RDP it keeps, changed for this FPGA. What differs:

- **CPU:** a new one in the FPGA, with floating point and a 256 KiB second cache, at 68.2 MHz (`study/cpu/`).
- **RSP:** its work is done by the AE350, the RISC-V processor inside the Tang's chip, at 750 MHz.
  `study/ae350/rsp.c` does the geometry; the sound is
  [mupen64plus-rsp-hle](https://github.com/mupen64plus/mupen64plus-rsp-hle)'s. A game whose own RSP
  program neither knows will not work.
- **RDP:** MiSTer's, reading far ahead because the DDR3 answers late (`study/rdp/`).
- **Memory:** the N64's memory, the cartridge and the picture are in the board's DDR3 at 312.5 MHz, behind
  TinyVCMI's controller; the RDRAM's ninth bits are in one of the board's SDRAM chips.

It fills 79% of the FPGA's slots. The working console is in `study/ae350/`: it began as a study and has not
been moved. `fpga/n64/` holds an older image, all MiSTer's, that is too slow to play.

## Building and running it

You need these beside this repository: [Tang-Build](https://github.com/aquasock/Tang-Build) (the toolchain),
[TinyVCMI](https://github.com/aquasock/TinyVCMI) and [EspressoTang](https://github.com/aquasock/EspressoTang),
which must be on the board and in the PC's network, since it loads the core.
EspressoTang's repository is not public yet, so for now others can build an image but not load it this way. Beyond them: MIPS binutils
(Ubuntu's `binutils-mips64-linux-gnuabi64`), mupen64plus-rsp-hle, a nextpnr with
`fpga/nextpnr/`'s patches and an [Apicula](https://github.com/aquasock/apicula/tree/epic/gw5ast138c) with
`fpga/apicula/`'s, both described under "The toolchain's changes". You bring your own game, as a `.z64`.

    # once: MiSTer's core, at the commit used here
    bash measure/setup.sh

    # the FPGA's image: the netlist takes two minutes, six seeds at once an hour and a half to two hours
    export NEXTPNR_HIMBAECHEL=.../nextpnr-himbaechel APICULA_FORK=.../apicula    # if they are not build/npnr2 and build/apicula
    ONLY=netlist bash study/ae350/build.sh
    ONLY=pnr bash study/ae350/build.sh 1 2 3 4 5 6 7 8

Use a seed whose lines at the end show no negative slack. Of the last three that were finished one did, by 0.33 ns. About 20 minutes in, each seed's `nextpnr.log` must say that `clk1x`, `clk93`, `pclk`, `mclk` and `pix` were "routed using global resources only"; `build.sh` stops a seed that does not, as it would never end. `NAME=` builds in another folder of `build/`. `HD=1` makes the picture 1280x720 instead; that has passed its simulations, but no seed has met its clocks yet and it has not run on the board. `fpga/sta.py` by hand is to be run as
`build/study_ae350/t/fpga/sta.py`: the one in `fpga/` has an older image's clocks. Each image's DDR3
settings are also compared with those of an image by Gowin's own tool, `build/ddr3_ctrl/vendor/impl/pnr/probe.fs` in
TinyVCMI, which is not in its repository; without it a seed says "FAIL DDR3 settings", though its `n64.fs` is written.

    # the core as EspressoTang loads it
    ../EspressoTang/tools/core_file.py n64.fs n64.core

    # the game with the AE350's program behind it, and made to start here if its cartridge has not the usual lockout chip
    HLE=.../mupen64plus-rsp-hle/src bash study/ae350/rsp.sh GAME.z64 GAME_ae350.z64

    # load both over USB and run for 60 seconds; BOARD_ADDRESS is the Tang's address in the network
    BOARD_ADDRESS=... tools/run_test.py --seconds 60 --rom GAME_ae350.z64 n64.core said.txt

The FPGA's flash is not touched, and EspressoTang comes back by itself at the end.

The DDR3's read delay is set eight taps lower than its training would, in the source; `study/ae350/early.py` changes it in an image that is routed already.

## Tools and tests

- `tools/tas_rom.py GAME.z64 RUN.m64 OUT.z64` puts a recording of Mupen64's behind Super Mario 64
  (Japan), which then plays it by itself, frame for frame: a long test of the CPU. `study/ae350/rsp.sh`
  makes the result ready for the board. Neither game nor recording is here. The one it was tried with is
  ["1 Key"](https://tasvideos.org/7161S) by Tyler Kehne, MKDasher, sonicpacker, Snark, SilentSlayers,
  Gaehne D, Eru, ToT, Plush, sm64expert, dar gos, Superdavo0001, IsaacA and Dabs, from TASVideos.
- `tools/boot_rom.py GAME.z64 OUT.z64` makes a game for the lockout chips 6103, 6105 and 6106 start on this console, which
  knows only the 6102's: `boot/start.s` goes before the game's own boot code, and `rsp.c` puts that back where it was before the game looks (Banjo-Tooie does). `study/ae350/rsp.sh` does it by itself.
- `tools/launcher_file.py n64.program` makes the file with which [EspressoTang](https://github.com/aquasock/EspressoTang)'s `n64` prepares
  games on the board itself, from its launcher's N64 page
- `tools/run_test.py --rom CART.z64 FILE.core TEXT` loads both through EspressoTang and keeps what
  the cartridge prints; `--save KIND:FILE` gives it a save and keeps what it wrote. `tools/play.py FILE.core CART.z64` plays with the PC's keyboard: arrows
  for the stick, X and C for A and B, Z, Enter for start, Q to end. It has not been tried on the board.
- `study/ae350/sim.sh` simulates the whole console, and `study/ae350/vi_test.sh` after it checks every pixel
  of pictures 320, 440 and 640 wide, and `yield_test.sh` that graphics interrupted for the sound still draw the same, also with little room for the RDP's list, `share_test.sh` that nothing is lost which the game writes beside the sound's in the same 32 bytes, `aside_test.sh` the same on the PC with random writes, `threads_test.sh` the list of a stopped game's threads, `chip_test.sh` the 6105's answers and the cartridge's speed, `card_test.sh` that the core loads a game from a simulated SD card, and over the serial port when the card is missing, slow or wrong (`study/rdp/n64_card.v`), `boot_test.sh` that a game finds its own boot code on the cartridge, and `mend_test.sh` that a word of the AE350's program or variables that came wrong from the DDR3 is fetched again, while real damage stops it;
  `study/rsp/fog_test.sh` checks the fog of ground that goes on behind the camera, `near_test.sh` there what is too near to it, `light_test.sh` lights, reflections and matrices written over, `point_test.sh` Acclaim's and Conker's Bad Fur Day's lights that stand somewhere, `s2d_test.sh` the 2D program's backgrounds and sprites, against what the games' own programs make of them, `cmd_test.sh` commands that few games use, for eight games' programs, and `own_test.sh` that triangles made by a game itself come through whole; `study/cpu/check.sh` checks the CPU against an interpreter with
  random programs; `study/rdp/pic_test.sh` and `snd_test.sh` check the picture and the sound, with `HD=1` those of 1280x720.
  `study/rdp/wii_test.sh` checks the controller's reader against a simulated controller and finds four wrong readers;
  `study/ae350/pad_test.sh`, after `sim.sh`, has a cartridge ask the simulated console for it, and `save_test.sh` there has one
  read and change what it finds in each kind of save memory, with faults on the way in and out.
- `fpga/dsp_test/` tests the FPGA's multipliers: `build.sh [SEED]`, then
  `tools/run_test.py FILE.core TEXT` loads it through EspressoTang, and
  `tools/dsp_line.py < TEXT` judges what it said.
- `measure/` synthesises and places MiSTer's units one at a time for this FPGA
  and lists their slowest paths; `measure/setup.sh` says how. `measure/proof/run.sh`
  checks that the changed units do what the originals do.

## Where things are

- `study/` holds the working console and the steps to it, below.
- `rtl/hdmi/` sends the picture with sound over HDMI; `hdmi_sound.sv` there ties
  [hdl-util's transmitter](https://github.com/hdl-util/hdmi) to the console's picture.
- `rtl/gowin/` joins MiSTer's console to the board, `rtl/ddr3/` is the DDR3 controller, the rest of `rtl/`
  MiSTer's units changed here, `boot/` the boot ROM and a small cartridge, `sim/` the simulations:
  `sys_build.sh` makes the board's system, `build.sh` MiSTer's console alone.
- `.ai/core.db` is the project's memory, an SQLite file: a log of every step, and the measured facts.

### The study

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
  picture, and every four seconds by turns what each of the game's threads waits for and which has made a fault
  (`threads.h` says how to read it); it watches its own program and variables, says on which side of the bridge's store a wrong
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

## The toolchain's changes

`NEXTPNR_HIMBAECHEL` must name a nextpnr with `fpga/nextpnr/`'s two patches:
`router.patch` lets router2 work at this density, and `timing.patch`, for
`gowin_arch_gen.py`, adds the multipliers' delays and mends those of a block RAM's port B.
They go on nextpnr as TinyVCMI patches it, after its `tools/nextpnr_reuse.patch` and
`tools/nextpnr_arcs.patch`.

`fpga/apicula/pll_clocks.patch`, for `apycula/chipdb.py`, links seven more PLL outputs to
the global clock networks, so that six clocks from two PLLs reach them at once. The
database, and nextpnr's from it, are to be built again after it.
Packing multipliers needs [Apicula](https://github.com/aquasock/apicula/tree/epic/gw5ast138c) from `4128ace` on.

## The older image, MiSTer's console alone

It boots Super Mario 64 to its title screen, too slow to play. The whole console fills 84% of the slots, which the usual flow does not route.

- `fpga/n64/` is the console's image. After `measure/setup.sh`, `build.sh` makes the
  netlist and `pnr.sh NETLIST OUT SEED...` places and routes it; the settings are below; `fpga/sta.py OUT/sN/sta.json` is the timing, which nextpnr's own does not
  cover whole. `place.py` keeps the DDR3's logic where an image that works has it;
  after a change to that logic, `LOCK=0` places it afresh and `ddr3_lock.py` keeps the
  places of an image that passed on the board. `ddr3_only.sh` builds its DDR3 alone, which says how it trained:
  `tools/ddr3_line.py`.

The image that runs has its placement in `fpga/n64/image_place.txt.gz`, put together from two others:

    bash fpga/n64/build.sh
    PLACED=$PWD/fpga/n64/image_place.txt.gz LOCK=all CONSOLE_X=30 SDC=$PWD/fpga/n64/image.sdc \
    R2_FILE=$PWD/fpga/n64/image_router.cfg \
    NEXTPNR_EXTRA="--router router2 --router2-tmg-ripup" \
        bash fpga/n64/pnr.sh build/syn/top.json build/image 42
    python3 fpga/sta.py build/image/s42/sta.json

`image.sdc` asks more of the router than the clocks need; `sta.py` holds the result to
the clocks.

### Found with it

On the board: [nemu64-test](https://github.com/thelemmy/nemu64-test) starts 618 of its
tests and prints the same 89 failure lines as the simulation as far as that went. The
next, "Privilege: kernel->user via ERET and trap return", stops MiSTer's CPU, which takes
an exception handler for user code; `rtl/cpu_cop0.vhd` mends that. Of the tests from there
on it now stops at the 28th, "Reserved integer/COP0 encodings raise RI".

Six of six images with the DDR3's logic locked in place pass its memory test; without the
lock one of three did.

Texture filtering is on in both images;
dithering (which only `study/ae350/`'s has), texture level of detail and the picture's filters are off, for their size.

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

## Licence

GPL-3.0-or-later, but for the parts `THIRD_PARTY.md` names and the program for the AE350 in the RSP's place: its own files are
GPL-2.0-or-later, and as it has code of GLideN64's (`study/rsp/s2d.c`) the whole program, `n64.program`, is GPL-2.0-only; an FPGA image holds GPL-3.0-only code. This is a
hobby project with no ties to Nintendo. Super Mario 64, its characters and its pictures, the one above included,
belong to Nintendo and are not under this licence. No game, recording or other firmware is in this repository.
