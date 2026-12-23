"""Box pictures and wall tables for the cartridge, projected with Load the Truck's own camera.

The view is 40 by 40 playfield blocks. A box stack's picture depends only on where it stands relative to the
player (depth d, sideways l) and its height, so every one is drawn here, ahead of time. The left side is the right
side mirrored: with the playfield in reflect mode, the byte for column block c on the left is the same byte for
block 5 - c on the right.
"""
import math

F, PITCH = 160 / math.tan(math.radians(35)), math.radians(14)
CP, SP = math.cos(PITCH), math.sin(PITCH)
EYE, BACK = 1.5, 0.45
ROWS = 40
GAP, BOX_H = 0.06, 0.9


def ray(i, j):
    sx, sy = ((i + .5) * 8 - 160) / F, (100 - (j + .5) * 5) / F
    return sx, sy * CP - SP, CP + sy * SP


RAYS = [[ray(i, j) for i in range(40)] for j in range(ROWS)]


def picture(d, l, height):
    """Face id seen through each block, or None."""
    boxes = [((l - .5 + GAP, n * BOX_H - EYE, d + BACK - .5 + GAP),
              (l + .5 - GAP, n * BOX_H + BOX_H - GAP / 2 - EYE, d + BACK + .5 - GAP)) for n in range(height)]
    out = [[None] * 40 for _ in range(ROWS)]
    for j in range(ROWS):
        for i in range(40):
            best = 1e9
            for n, (lo, hi) in enumerate(boxes):
                near, far, face = 0.02, 1e9, None
                for a in range(3):
                    v = RAYS[j][i][a]
                    if abs(v) < 1e-9:
                        if not lo[a] <= 0 <= hi[a]: far = -1
                        continue
                    t0, t1 = sorted((lo[a] / v, hi[a] / v))
                    if t0 > near: near, face = t0, (n, a, v > 0)
                    far = min(far, t1)
                if near < far and face and near < best:
                    best, out[j][i] = near, face
    return out


def place(c):
    """Column 0..39 to (byte 0..5, bit)."""
    if c >= 20:
        b, bit = place(39 - c)
        return 5 - b, bit
    if c < 4: return 0, 1 << 4 + c
    if c < 12: return 1, 1 << 11 - c
    return 2, 1 << c - 12


def encode(pic):
    """Runs of rows by column of bytes: bits to clear, then bits to light. None if nothing shows."""
    seen = [j for j in range(ROWS) if any(pic[j])]
    if not seen: return None
    clear, light = [[0] * ROWS for _ in range(6)], [[0] * ROWS for _ in range(6)]
    for j in range(ROWS):
        for i in range(40):
            b, bit = place(i)
            me = pic[j][i]
            if me:
                clear[b][j] |= bit
                right = pic[j][i + 1] if i < 39 else me
                below = pic[j + 1][i] if j < ROWS - 1 else me
                if right in (None, me) and below in (None, me): light[b][j] |= bit
            elif any(pic[y][x] for y, x in ((j, i - 1), (j, i + 1), (j + 1, i)) if 0 <= x < 40 and y < ROWS):
                clear[b][j] |= bit  # a dark edge, so boxes do not run together
    data = [seen[0], seen[-1] + 1]
    for b in range(6):
        if not any(clear[b]): continue
        data.append(0x40 | b)
        whole = 0xF0 if b in (0, 5) else 0xFF
        j = 0
        while j < ROWS:
            pair = clear[b][j], light[b][j]
            n = 1
            while j + n < ROWS and (clear[b][j + n], light[b][j + n]) == pair: n += 1
            if pair[0] == whole: data += [0x80 | j, n, pair[1]]
            elif pair[0]: data += [j, n, pair[1], pair[0] ^ 0xFF]
            j += n
    return bytes(data + [0xFF])


def shapes():
    """[depth][sideways][height - 1], as far sideways as anything shows."""
    out = []
    for d in range(13):
        row = []
        for l in range(9):
            pair = [encode(picture(d, l, h)) for h in (1, 2)] if (d, l) != (0, 0) else [None, None]
            if l and not any(pair): break
            row.append(pair)
        out.append(row)
    return out


def spot(side, height, depth):
    """Block coordinates of a point `side` right of the camera, `height` off the floor, `depth` ahead of it."""
    y = height - EYE
    z = depth * CP - y * SP
    return side / z * F / 8, (100 - (y * CP + depth * SP) / z * F) / 5


def wall_row(n, height):
    """The row where a wall whose face is n cells on (1 is right in front) meets `height`."""
    return math.floor(spot(0, height, n - .5 + BACK)[1])


def edge(k, height, row):
    """Blocks from the centre to where a side wall k + .5 to the side meets `height` in this row; 20 is off."""
    a, b = spot(k + .5, height, 2), spot(k + .5, height, 6)  # straight lines stay straight
    x = a[0] + (row + .5 - a[1]) * (b[0] - a[0]) / (b[1] - a[1])
    return min(20, max(0, math.floor(x)))
