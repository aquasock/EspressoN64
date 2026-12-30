# SPDX-License-Identifier: GPL-3.0-or-later
# nextpnr --pre-place script, after EspressoTang's fpga/core/tools/ae350_place.py: the
# DDR3's logic by its pins on the chip's left edge, and the console beside it. nextpnr has
# no timing for the pins' serializers and strobe blocks, so nothing else draws the
# registers that drive them there: with the console all over the chip some were 91 columns
# away, and lane 3 never trained, at any start, where the same DDR3 alone always did.
import os
import re
Y_LAST = max(ctx.getBelLocation(b).y for b in ctx.getBels())
BOXES = {"pins": (0, 12), "ddr3": (0, int(os.environ.get("DDR3_X", 54))), "console": (int(os.environ.get("CONSOLE_X", 46)), 180)}
# RAM_X: the console's block RAMs may go further left than its logic, when there are too few beside it
BOXES["rams"] = (int(os.environ.get("RAM_X", BOXES["console"][0])), 180)
for name, (x0, x1) in BOXES.items():
    ctx.createRectangularRegion(name, x0, 0, x1, Y_LAST)
# the AE350 stands in the top right corner, X159 Y0: its bus beside it, its window's handshake, which goes through it in one
# clock, closest (study/ae350/). Its bridge's other half goes with the console: that part's name is also given to the DDR3
# controller's 256 registers of what was read, and in a box of its own no seed of eight found room for them. AE_BOX=0: all of
# it goes with the console
AE = {"ae": (105, 0, 180, 50), "ae.win": (145, 0, 180, 26)} if os.environ.get("AE_BOX", "1") != "0" else {}
for name, box in AE.items():
    ctx.createRectangularRegion(name, *box)
FIXED = ("PLL", "IOB", "IBUF", "OBUF", "TBUF", "IOBUF", "GSR", "BUFG", "PINCFG", "GND", "VCC", "GOWIN_GND", "GOWIN_VCC",
         "DQS", "DDRDLL", "AE350_SOC", "CLKDIV", "OSER8", "OSER8_MEM", "IDES8_MEM", "IODELAY", "ELVDS_OBUF", "ELVDS_IOBUF")
n = {k: 0 for k in [*BOXES, *AE]}
# Two of three images with the regions alone read a lane wrong at every single read, so the
# DDR3's logic also goes exactly where an image that works has it (ddr3_lock.py). A changed
# DDR3 has cells the list does not know: those are placed freely in the region, and counted;
# LOCK=0 leaves the list out, to find new places.
import gzip
lock, missed = {}, 0
if os.environ.get("LOCK", "1") != "0":
    # PLACED: another list, of a whole image, to route its placement again (LOCK=all)
    with gzip.open(os.environ.get("PLACED") or os.path.join(os.environ["PLACE_DIR"], "ddr3_place.txt.gz"), "rt") as f:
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
# LOCK=regs: for a design whose DDR3 is the same but whose LUTs came out otherwise (they are
# mapped with all that is around them). The registers, their own LUTs and the RAMs go where the
# list has them; adders, wide multiplexers and the other LUTs are placed freely in the region.
def registers():
    regs = {}
    cells = {n: c for n, c in ctx.cells}
    def net(c, p):
        try:
            return c.ports[p].net
        except (KeyError, IndexError):
            return None
    slices = {}
    for n, c in cells.items():
        t, b = lock.get(n, (None, None))
        if t != c.type or not (t.startswith("DFF") or t.startswith("RAM16")):
            continue
        if t.startswith("RAM16"):
            regs[n] = b
            continue
        d = net(c, "D")
        l = d.driver.cell if d is not None else None
        if l is None or not l.type.startswith("LUT") or l.name in regs:
            continue
        o = net(l, "F")
        if any(u.cell.type.startswith("MUX2") for u in o.users):
            continue
        tile, i = b.split("/DFF")
        ctl = {q: x.name for q, x in ((q, net(c, q)) for q in ("CLK", "CE", "SET", "RESET", "PRESET", "CLEAR")) if x is not None}
        ctl = (ctl.get("CLK"), ctl.get("CE"), ctl.get("SET") or ctl.get("RESET") or ctl.get("PRESET") or ctl.get("CLEAR"))
        slices.setdefault((tile, min(int(i) // 2, 2)), []).append((n, l.name, b, f"{tile}/LUT{i}", ctl))
        regs[l.name] = None                                  # taken: one register to a LUT
    for f in slices.values():                                # the registers that share their control wires (4 to 7 all do)
        if len({x[4] for x in f}) == 1:
            for n, l, b, lb, _ in f:
                regs[n], regs[l] = b, lb
    regs = {n: b for n, b in regs.items() if b}
    return {n: (cells[n].type, b) for n, b in regs.items()}
regs = os.environ.get("LOCK") == "regs"
if regs:
    lock = registers()
def box_of(name):
    if name.startswith("ae."):
        return "console" if not AE or name.startswith(("ae.px.", "ae.rq.", "ae.a_")) else "ae.win" if name.startswith("ae.win.") else "ae"
    if AE and name.startswith(("n64.h_dat_", "n64.h_adr_")):          # the window's registers, by the names of their wires
        return "ae.win"
    if name.startswith(("bnd_lo", "bnd_hi")):
        return "pins"
    if name.startswith(("core.", "glue.", "n64.mem.")):
        return "ddr3"
    return "console" if name.startswith("n64.") else None
def with_register(name, cell):
    """A LUT's box: that of the register it feeds, whose slot it shares, whatever its own name says."""
    if cell.type.startswith("LUT"):
        net = cell.ports["F"].net if "F" in [p for p, _ in cell.ports] else None
        if net is not None:
            to = {box_of(u.cell.name) for u in net.users if u.port == "D" and u.cell.type.startswith("DFF")} - {None}
            if to and box_of(name) not in to:
                return to.pop()
    return box_of(name)
moved = 0
for name, cell in ctx.cells:
    if cell.bel is not None or cell.type in FIXED:
        continue
    box = with_register(name, cell)
    if box is None:
        continue
    moved += box != box_of(name)
    if (box != "console" and box not in AE or os.environ.get("LOCK") == "all") and (lock or regs):
        t, b = where(name, cell.type)
        if t == cell.type:
            cell.setAttr("BEL", b)
            locked += 1
            continue
        missed += 1
    if box == "console" and re.match(r"(SDP|DP|SP|p?ROM)", cell.type):
        box = "rams"
    ctx.constrainCellToRegion(name, box)
    n[box] += 1
print("place.py:", n, "locked", locked, "not in the list", missed, "with their register", moved)
# more than there are would be tried for ever
sites = sum(ctx.getBelType(b) == "BSRAM" and ctx.getBelLocation(b).x >= BOXES["rams"][0] for b in ctx.getBels())
assert n["rams"] <= sites, f"{n['rams']} block RAMs for {sites} places: RAM_X"
