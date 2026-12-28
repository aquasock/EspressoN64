# EspressoN64

Can a Nintendo 64 run on the Sipeed Tang Console 138K, built with open tools?
A feasibility study so far: there is no console here yet. GPL-3.0-or-later.

It starts from [MiSTer's N64 core](https://github.com/MiSTer-devel/N64_MiSTer)
(GPL-3.0), of which `rtl/` holds the units changed here.

- `fpga/dsp_test/` tests the FPGA's multipliers: `build.sh [SEED]`, then
  `tools/run_test.py FILE.core TEXT` loads it through EspressoTang, and
  `tools/dsp_line.py < TEXT` judges what it said.
- `measure/` synthesises and places MiSTer's units one at a time for this FPGA
  and lists their slowest paths; `measure/setup.sh` says how. `measure/proof/run.sh`
  checks that the changed units do what the originals do.

The toolchain is Tang-Build's, beside this repository, with TinyVCMI's and
EspressoTang's tools. Packing multipliers needs the change to
`apycula/gowin_pack.py` that puts the GW5A's multiplier methods in the class all
its chips share.

## Found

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
