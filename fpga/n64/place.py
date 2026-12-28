# SPDX-License-Identifier: GPL-3.0-or-later
# nextpnr --pre-place script, after EspressoTang's fpga/core/tools/ae350_place.py: the
# DDR3's logic by its pins on the chip's left edge, and the console beside it. nextpnr has
# no timing for the pins' serializers and strobe blocks, so nothing else draws the
# registers that drive them there: with the console all over the chip some were 91 columns
# away, and lane 3 never trained, at any start, where the same DDR3 alone always did.
Y_LAST = max(ctx.getBelLocation(b).y for b in ctx.getBels())
BOXES = {"pins": (0, 12), "ddr3": (0, 54), "console": (46, 180)}
for name, (x0, x1) in BOXES.items():
    ctx.createRectangularRegion(name, x0, 0, x1, Y_LAST)
FIXED = ("PLL", "IOB", "IBUF", "OBUF", "TBUF", "IOBUF", "GSR", "BUFG", "PINCFG", "GND", "VCC", "GOWIN_GND", "GOWIN_VCC",
         "DQS", "DDRDLL", "CLKDIV", "OSER8", "OSER8_MEM", "IDES8_MEM", "IODELAY", "ELVDS_OBUF", "ELVDS_IOBUF")
n = {k: 0 for k in BOXES}
for name, cell in ctx.cells:
    if cell.bel is not None or cell.type in FIXED:
        continue
    if name.startswith(("bnd_lo", "bnd_hi")):
        box = "pins"
    elif name.startswith(("core.", "glue.", "n64.mem.")):
        box = "ddr3"
    elif name.startswith("n64."):
        box = "console"
    else:
        continue
    ctx.constrainCellToRegion(name, box)
    n[box] += 1
print("place.py:", n)
