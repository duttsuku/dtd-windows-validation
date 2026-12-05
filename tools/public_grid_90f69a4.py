"""Generate owned, texture-free DTD CPU fixtures with matched screen coverage."""
import argparse
import struct
from pathlib import Path


def pack(fmt, *values):
    return struct.pack("<" + fmt, *values)


def text(value):
    data = value.encode("utf-16-le")
    return pack("i", len(data)) + data


def make_pmx(columns, rows=128):
    if columns not in (127, 128, 192) or rows != 128:
        raise ValueError("expected a preselected 128-row performance grid")
    label = "DTD CPU grid"
    note = "DTD-owned CPU fixture"
    b = bytearray(b"PMX " + pack("fB", 2.0, 8) + bytes((0, 0, 4, 4, 4, 4, 4, 4)))
    b += b"".join(map(text, (label, label, note, note)))
    b += pack("i", columns * rows)
    for y in range(rows):
        v = y / (rows - 1)
        for x in range(columns):
            u = x / (columns - 1)
            b += pack("8fBif", -5 + 10*u, 5 + 10*v, 0, 0, 0, -1, u, v, 0, 0, 1)
    index_count = 6 * (columns - 1) * (rows - 1)
    b += pack("i", index_count)
    for y in range(rows-1):
        for x in range(columns-1):
            a = y * columns + x
            b += pack("6i", a, a+columns+1, a+1, a, a+columns, a+columns+1)
    b += pack("ii", 0, 1) # texture count, material count
    b += text("Grid") * 2
    b += pack("11fB", .05, .92, .54, 1, 0, 0, 0, 1, .02, .2, .1, 1)
    b += pack("5fiiBBB", 0, 0, 0, 1, 0, -1, -1, 0, 1, 0)
    b += text("") + pack("ii", index_count, 1) # material indices, bone count
    b += text("Root") * 2 + pack("3fiiH3f", 0, 0, 0, -1, 0, 30, 0, 1, 0)
    b += pack("4i", 0, 0, 0, 0) # morph, display frame, rigid body, joint counts
    return bytes(b)


def make_vmd():
    # 900 frames keep the motion active for a 12-second observed phase.
    # A translation on the shared bone makes the two surfaces move identically.
    b = bytearray(b"Vocaloid Motion Data 0002".ljust(30, b"\0"))
    b += b"DTD CPU grid".ljust(20, b"\0") + pack("I", 3)
    interpolation = bytes([20]*8 + [107]*8) * 4
    for frame, x in [(0, 0), (450, 1), (900, 2)]:
        b += b"Root".ljust(15, b"\0")
        b += pack("I7f", frame, x, 0, 0, 0, 0, 0, 1) + interpolation
    b += pack("5I", 0, 0, 0, 0, 0) # morph, camera, light, shadow, IK sections
    return bytes(b)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("output", type=Path)
    target = p.parse_args().output
    target.mkdir(exist_ok=False)
    for name, data in {
        "grid-16256.pmx": make_pmx(127),
        "grid-16384.pmx": make_pmx(128),
        "grid-24576.pmx": make_pmx(192),
        "shared-loop.vmd": make_vmd(),
    }.items():
        with (target / name).open("xb") as f:
            f.write(data)


if __name__ == "__main__":
    main()
