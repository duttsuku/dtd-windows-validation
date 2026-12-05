"""Generate DTD's nine flat/two-band fallback toon ramps from color values."""
import argparse
from pathlib import Path
import struct
import zlib

SIZE = 32
WHITE = (255, 255, 255)
FLAT = {0, 7, 8, 9, 10}
SHADOW = {
    1: (205, 205, 205),
    2: (245, 225, 225),
    3: (154, 154, 154),
    4: (248, 239, 235),
}


def rgb_rows(index):
    """Return rows from the image's top edge. Refuse unsupported ramps."""
    if index in FLAT:
        return [bytes(WHITE) * SIZE] * SIZE
    if index in SHADOW:
        return [bytes(WHITE) * SIZE] * 16 + [bytes(SHADOW[index]) * SIZE] * 16
    raise ValueError("This toon index needs a separately implemented ramp")


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png_from_rows(rows, index):
    # Use RGB8. Slot 10 declares standard sRGB; preserve that display metadata.
    # The other eight reference ramps omit color-space and transparency chunks.
    raw = b"".join(b"\0" + row for row in rows)
    color_space = b""
    if index == 10:
        color_space = (png_chunk(b"sRGB", bytes((0,)))
                       + png_chunk(b"gAMA", struct.pack(">I", 45455))
                       + png_chunk(b"cHRM", struct.pack(">8I", 31270, 32900, 64000, 33000,
                                                      30000, 60000, 15000, 6000)))
    return (b"\x89PNG\r\n\x1a\n"
            + png_chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
            + color_space
            + png_chunk(b"IDAT", zlib.compress(raw, level=9))
            + png_chunk(b"IEND", b""))


def png_bytes(index):
    return png_from_rows(rgb_rows(index), index)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("new_output_dir", type=Path)
    args = p.parse_args()
    args.new_output_dir.mkdir(exist_ok=False)
    for index in sorted(FLAT | SHADOW.keys()):
        path = args.new_output_dir / f"toon{index:02}.png"
        with path.open("xb") as output:
            output.write(png_bytes(index))
