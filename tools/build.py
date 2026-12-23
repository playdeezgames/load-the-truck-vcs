#!/usr/bin/env python3
"""Builds build/load-the-truck.a26 (16K, M Network E7) and build/names.txt. Uses the VCS Emulator's assembler."""
import math, pathlib, sys

HERE = pathlib.Path(__file__).resolve().parent.parent
sys.path[:0] = [str(HERE.parent / "vcs-emulator" / "tools"), str(HERE / "tools")]
from asm import Assembler
import cards, shapes


def palette():
    """The emulator's NTSC colours (vcs/video.odin)."""
    out = []
    for i in range(128):
        hue, luma = i >> 3, i & 7
        y, u, v = .02 + luma * .13, 0, 0
        if hue:
            a = math.radians(180 - (hue - 1) * 26.2)
            y, u, v = .16 + luma * .105, .2 * math.cos(a), .2 * math.sin(a)
        elif not luma: y = 0
        out.append([min(1, max(0, c)) * 255 for c in (y + 1.14 * v, y - .395 * u - .581 * v, y + 2.032 * u)])
    return out


PALETTE = palette()
def color(rgb, hued=True):
    want = rgb >> 16, rgb >> 8 & 255, rgb & 255
    return 2 * min(range(8 if hued else 0, 128), key=lambda i: sum((a - b) ** 2 for a, b in zip(PALETTE[i], want)))


def table(name, values):
    values = list(values)
    return f"{name}:\n" + "".join("\t.byte " + ", ".join(map(str, values[i:i + 16])) + "\n" for i in range(0, len(values), 16))


def box_banks():
    """Packs the pictures into banks 2 up. Returns the banks and, by picture, (bank, address)."""
    banks, where = [bytearray()], []
    for row in shapes.shapes():
        for pair in row:
            for data in pair:
                if data is None:
                    where.append((0, 0))
                    continue
                if len(banks[-1]) + len(data) > 2048: banks.append(bytearray())
                where.append((len(banks) + 1, 0xF000 + len(banks[-1])))
                banks[-1] += data
    return banks, where


def tables(where):
    lengths = [len(r) for r in shapes.shapes()]
    zero = table("LMAX", [n - 1 for n in lengths]) + table("DBASE", [sum(lengths[:d]) for d in range(13)])
    zero += table("SHAPE_LOW", [a & 255 for _, a in where]) + table("SHAPE_HIGH", [a >> 8 for _, a in where])
    zero += table("SHAPE_BANK", [b for b, _ in where])

    clamp = lambda v, lo, hi: max(lo, min(hi, v))
    bottom = [clamp(shapes.wall_row(n, 0), 0, 40) for n in range(1, 14)]
    corner = []
    for n in range(1, 14):
        for k in range(9):
            if bottom[n - 1] < 40: corner.append(shapes.edge(k, 0, bottom[n - 1]))
            else: corner.append(clamp(math.floor(shapes.spot(k + .5, 1, n - .5 + shapes.BACK)[0]), 0, 20))
    first = min(bottom)
    one = table("BOTTOM", [0] + bottom)
    tops = {}
    for name, h in ("TOP_HOUSE", 3), ("TOP_TRUCK", 2):
        tops[h] = [clamp(shapes.wall_row(n, h) + 1, 0, 40) for n in range(1, 14)]
        one += table(name, [0] + tops[h])
    one += table("CORNER", corner)
    places = [shapes.place(c) for c in range(40)]
    one += table("COLBYTE", [b for b, _ in places]) + table("COLBIT", [b for _, b in places])
    wide = 40 - first
    one += table("FLOOR", [shapes.edge(k, 0, r) for k in range(9) for r in range(first, 40)])
    one += "FLOOR_AT:\n" + "".join(f"\t.byte <(FLOOR+{k * wide - first})\n" for k in range(9))
    one += "FLOOR_AT_HIGH:\n" + "".join(f"\t.byte >(FLOOR+{k * wide - first})\n" for k in range(9))
    for name, h in ("ROOF3", 3), ("ROOF2", 2):
        rows = max(tops[h])
        one += f"{name}_AT:\n" + "".join(f"\t.byte <({name}+{k * rows})\n" for k in range(9))
        one += f"{name}_AT_HIGH:\n" + "".join(f"\t.byte >({name}+{k * rows})\n" for k in range(9))
        one += table(name, [shapes.edge(k, h, r) for k in range(9) for r in range(rows)])
    # wall, floor, lines, unused: the warehouse, then the truck
    one += table("ROOM_COLORS", [HOUSE_WALL, HOUSE_FLOOR, GREEN, 0, TRUCK_WALL, TRUCK_FLOOR, CYAN, 0])

    title_pf = [WHITE if r < cards.TITLE_ROWS["THE"] - 1 else GREEN if r < cards.TITLE_ROWS["TRUCK"] - 1 else AMBER if r < cards.TITLE_ROWS["picture"] else CYAN for r in range(40)]
    title_bk = [HOUSE_FLOOR if r >= 38 else 0 for r in range(40)]
    card_pf = [(WHITE, AMBER, GREEN, CYAN)[min(3, r // 10)] for r in range(40)]
    five = table("TITLE", shapes.encode(cards.title())) + table("RESULTS", shapes.encode(cards.results()))
    five += table("TITLE_PF", title_pf) + table("TITLE_BK", title_bk) + table("CARD_PF", card_pf)
    five += table("CARD_BYTE", [b for b, _ in places]) + table("CARD_BIT", [b for _, b in places])
    five += table("BIG_DIGITS", [cards.bits(line, True) for d in cards.DIGITS7 for line in d.split()])
    # bottom row first: the screen counts down
    seven = table("DIGIT", [cards.bits(line) << 1 for d in cards.DIGITS5 for line in d.split()[::-1]])
    seven += table("DIGIT_BACK", [cards.bits(line, True) << 1 for d in cards.DIGITS5 for line in d.split()[::-1]])
    seven += table("LETTERS", [cards.bits(line, True) << 1 for d in cards.FACING for line in d.split()[::-1]] + [0] * 5)
    return zero, one, five, seven


AMBER, CYAN, GREEN = color(0xf2c14e), color(0x5ac8fa), color(0x3fa866)
WHITE, GREY = 14, 4
HOUSE_WALL, HOUSE_FLOOR = 2, color(0x144623)
TRUCK_WALL, TRUCK_FLOOR = color(0x102a60), color(0x1d4a5e)
HELD = color(0xd06030)


def main():
    banks, where = box_banks()
    zero, one, five, seven = tables(where)
    names = f"AMBER = {AMBER}\nCYAN = {CYAN}\nGREEN = {GREEN}\nWHITE = {WHITE}\nGREY = {GREY}\nHELD_COLOR = {HELD}\nP0_MOVE = $00\nP1_MOVE = $00\n"
    text = names + (HERE / "src/cart.asm").read_text().replace(";TABLES0", zero).replace(";TABLES1", one).replace(";TABLES5", five).replace(";TABLES7", seven)
    a = Assembler(text)
    image = a.run()
    ends = {}
    rom = bytearray(b"\xff" * 16384)
    for pc, b in image.items():
        at = pc - 0xF000 if 0xF000 <= pc < 0xF800 else 2048 + pc - 0xD000 if 0xD000 <= pc < 0xD800 else 5 * 2048 + pc - 0xB000 if 0xB000 <= pc < 0xB800 else 7 * 2048 + pc - 0xF800 if pc >= 0xFA00 else None
        if at is None or 0xFFE0 <= pc < 0xFFEC: sys.exit(f"${pc:04X} is not a place for code")
        rom[at] = b
        if pc < 0xFFFC: ends[pc >> 11] = max(ends.get(pc >> 11, 0), pc)
    if len(banks) > 3: sys.exit("too many box pictures")
    for i, b in enumerate(banks): rom[(2 + i) * 2048:(2 + i) * 2048 + len(b)] = b
    (HERE / "build").mkdir(exist_ok=True)
    (HERE / "build/load-the-truck.a26").write_bytes(rom)
    (HERE / "build/names.txt").write_text("".join(f"{k} {v}\n" for k, v in a.names.items()))
    print("game ends", hex(ends[0xF000 >> 11]), "of 0xf7ff; walls", hex(ends[0xD000 >> 11]), "of 0xd7ff; cards", hex(ends[0xB000 >> 11]), "of 0xb7ff; always", hex(ends[0xFA00 >> 11]),
          "of 0xffdf; box pictures", sum(map(len, banks)), "bytes in", len(banks), "banks")


main()
