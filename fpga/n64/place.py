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
# Two of three images with the regions alone read a lane wrong at every single read, so the
# DDR3's logic also goes exactly where an image that works has it (ddr3_lock.py). A changed
# DDR3 has cells the list does not know: those are placed freely in the region, and counted;
# LOCK=0 leaves the list out, to find new places.
import gzip, os
lock, missed = {}, 0
if os.environ.get("LOCK", "1") != "0":
    with gzip.open(os.path.join(os.environ["PLACE_DIR"], "ddr3_place.txt.gz"), "rt") as f:
        lock = {c: (t, b) for c, t, b in (l.rstrip("\n").split("\t") for l in f)}
locked = 0
def where(name, kind):
    """A cell's type and place in the list. The packer keeps the slots beside an adder or a RAM
    empty with cells an image does not name (nextpnr's pack_luts.cc): they go with their owner."""
    if not kind.startswith("BLOCKER_"):
        return lock.get(name, (None, None))
    owner, _, i = name.rpartition("_" + kind)
    tile, _, bel = lock.get(owner, (None, ""))[1].partition("/")
    if not tile:
        return None, None
    return kind, tile + ("/LUT" if kind == "BLOCKER_LUT" else "/DFF") + (i[1:] or bel[len("ALU"):])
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
    if box != "console" and lock:
        t, b = where(name, cell.type)
        if t == cell.type:
            cell.setAttr("BEL", b)
            locked += 1
            continue
        missed += 1
    ctx.constrainCellToRegion(name, box)
    n[box] += 1
print("place.py:", n, "locked", locked, "not in the list", missed)
