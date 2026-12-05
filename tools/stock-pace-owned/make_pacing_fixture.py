#!/usr/bin/env python3
"""Author texture-free two-depth playback fixtures; no project or media input."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import struct

LABEL = "DTD Pace Grid"
N = (8, 128)
FRAMES = (0, 450, 900, 1350, 1800)

def p(fmt, *xs):
    return struct.pack("<" + fmt, *xs)

def txt(s):
    b = s.encode("utf-16-le")
    return p("I", len(b)) + b

def grid(n):
    if n not in N:
        raise ValueError("only fixed small/deep tessellations")
    b = bytearray(b"PMX " + p("fB", 2.0, 8) + bytes([0,0,4,4,4,4,4,4]))
    for t in (LABEL, LABEL, "Owned pacing grid", "Owned pacing grid"):
        b += txt(t)
    b += p("I", n*n)
    for y in range(n):
        for x in range(n):
            u, v = x/(n-1), y/(n-1)
            b += p("8fBif",-5+10*u, 5+10*v, 0, 0, 0, -1, u, v, 0, 0, 1)
    index_count = 6*(n-1)*(n-1)
    b += p("I", index_count)
    for y in range(n-1):
        for x in range(n-1):
            a = y*n+x
            b += p("6i", a, a+n+1, a+1, a, a+n, a+n+1)
    b += p("II",0,1)
    b += txt("Pace Flat")*2 + p("11fB",.05,.92,.54,1,0,0,0,1,.02,.2,.1,1)
    b += p("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)
    b += txt("") + p("II",index_count,1)
    b += txt("Root")*2 + p("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    b += p("IIII",0,0,0,0)
    return bytes(b)

def motion():
    b = bytearray(b"Vocaloid Motion Data 0002".ljust(30,b"\0"))
    b += LABEL.encode("ascii").ljust(20,b"\0") + p("I",len(FRAMES))
    # Standard diagonal Bezier: x and y control points identical.
    interp = bytes([20]*8+[107]*8)*4
    for j, frame in enumerate(FRAMES):
        b += b"Root".ljust(15,b"\0") + p("I7f",frame,.5*j,0,0,0,0,0,1) + interp
    b += p("IIIII",0,0,0,0,0)
    return bytes(b)

def manifest(files):
    return {
        "schema":"DTD-owned-stock-pacing-fixture/1",
        "fps_limit_bits": 0x42700000,
        "model":LABEL,
        "root_keys":FRAMES,
        "play_range":[0,1800],
        "sidecars":"none",
        "bounds":[-5,5,0,5,15,0],
        "roles":{
            f"{role}.pmx":{"vertices":n*n,"indices":6*(n-1)*(n-1),
                           "triangles":2*(n-1)*(n-1),"exact_bone": "Root"}
            for role,n in zip(("small","deep"),N,strict=True)
        },
        "files":{name:{"sha256":hashlib.sha256(b).hexdigest(),"bytes":len(b)}
                 for name,b in files.items()},
    }

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("output",type=Path)
    out=ap.parse_args().output
    out.mkdir(exist_ok=False)
    files={"small.pmx":grid(N[0]),"deep.pmx":grid(N[1]),"motion.vmd":motion()}
    files["manifest.json"]=(json.dumps(manifest(files),indent=2)+"\n").encode("ascii")
    for name,b in files.items():
        with (out/name).open("xb") as fd:
            fd.write(b)

if __name__=="__main__":
    main()
