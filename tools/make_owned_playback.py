"""Authored steady-playback sources. No external model, motion, FX or image."""
from pathlib import Path
import argparse
import hashlib
import json
import struct


def p(fmt, *args):
    return struct.pack("<" + fmt, *args)


def string(s):
    out = s.encode("utf-16-le")
    return p("i", len(out)) + out


def fixed(s, n):
    raw = s.encode("ascii")
    if len(raw) >= n:
        raise ValueError("Name too long")
    return raw.ljust(n, b"\0")


NAMES = tuple(f"Arm{i:03d}" for i in range(256))
LABEL = "DTD Pose Lab"
FRAMES = (0, 450, 900)
POSITIONS = ((-.125, 0., .0625), (.25, -.125, 0.), (0., .125, -.0625))
IDENTITY = (0., 0., 0., 1.)
TILTED = (0., 0., .6, .8)

# The actual loader retains offsets 0,4,...,60. For rotation channel,
# on-disk fields 12,28,44,60 are (20,49,100,115), strictly nonlinear.
CURVE = bytearray(64)
CURVE[::4] = bytes((20,20,20,20, 20,50,20,49, 100,100,100,100, 100,120,100,115))
CURVE = bytes(CURVE)


def pmx(n):
    o = bytearray(b"PMX " + p("fB", 2., 8) + bytes((0,0,4,4,4,4,4,4)))
    o += string(LABEL) * 2 + string("DTD-owned pose fixture") * 2
    o += p("i", n*4)
    for i in range(n):
        x = (i % 16 - 7.5)*.55
        y = (i // 16)*.55 + 7
        for a,b,u,v in ((-.22,-.22,0,0),(.22,-.22,1,0),(-.22,.22,0,1),(.22,.22,1,1)):
            o += p("8fBif", x+a,y+b,0, 0,0,-1, u,v, 0,i+1,1)
    o += p("i", n*6)
    for i in range(n):
        j = i*4
        o += p("6i", j,j+3,j+1,j,j+2,j+3)
    o += p("ii", 0,1) + string("Tiles") * 2
    o += p("11fB", .10,.73,.46,1, 0,0,0,1, .06,.15,.08, 1)
    o += p("5fiiBBB",0,0,0,1,0, -1,-1, 0,1,0)
    o += string("") + p("ii", n*6, n+1)
    o += string("Root")*2 + p("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    for i in range(n):
        x = (i % 16 - 7.5)*.55
        y = (i // 16)*.55 + 7
        o += string(NAMES[i])*2 + p("3fiiH3f",x,y,0,0,0,30,0,.3,0)
    return bytes(o + p("4i", 0,0,0,0))


def vmd(n, mode):
    if mode not in ("parallel","mixed","nonparallel"):
        raise ValueError(mode)
    o = bytearray(fixed("Vocaloid Motion Data 0002",30)+fixed(LABEL,20)+p("I", len(FRAMES)*n))
    for t, (frame, pos) in enumerate(zip(FRAMES, POSITIONS)):
        for i in range(n):
            rotating = mode == "nonparallel" or (mode == "mixed" and i % 4 != 0)
            quat = TILTED if rotating and (t & 1) else IDENTITY
            o += fixed(NAMES[i],15) + p("I7f",frame,*pos,*quat) + CURVE
    return bytes(o + p("5I", 0,0,0,0,0))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--bones", type=int, choices=(32,128,256), default=128)
    args = parser.parse_args()
    n = args.bones
    args.destination.mkdir()
    files = {"pose-tiles.pmx": pmx(n)}
    files.update({f"pose-{tag}.vmd":vmd(n,tag) for tag in ("parallel","mixed","nonparallel")})
    for name, data in files.items():
        with (args.destination/name).open("xb") as f:
            f.write(data)
    manifest = {
        "schema":1, "bone_tracks":n, "frames":FRAMES, "expected_parallel_tracks":{
            "parallel":n,"mixed":n//4,"nonparallel":0},
        "post_import_scope":"same owned pose tiles PMX and duplicated VMD motion controls; count admission on direct native advance, not seek helper",
        "files":{k:{"size":len(v),"sha256":hashlib.sha256(v).hexdigest()} for k,v in files.items()}
    }
    (args.destination/"manifest.json").write_text(json.dumps(manifest,sort_keys=True,indent=2)+"\n", encoding="ascii")

if __name__=="__main__":
    main()
