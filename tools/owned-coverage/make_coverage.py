#!/usr/bin/env python3
"""Generate deterministic texture-free assets only. Never read user files."""
import argparse
import hashlib
import json
import struct
from pathlib import Path

LABEL = "DTD Coverage Rig"
N = 128
END = 1800
FAR, NEAR = -42.0, -24.0
RIG, MOTION = "CoverageRig.pmx", "CoverageMotion.vmd"
NEAR_FILE, FAR_FILE = "CoverageNear.vmd", "CoverageFar.vmd"


def p(fmt, *values):
    return struct.pack("<" + fmt, *values)


def txt(s):
    encoded = s.encode("utf-16le")
    return p("I", len(encoded)) + encoded


def rig():
    b = bytearray(b"PMX " + p("fB", 2.0, 8) + bytes([0, 0, 4, 4, 4, 4, 4, 4]))
    for text in (LABEL, LABEL, "Owned projection grid", "Owned projection grid"):
        b += txt(text)
    b += p("I", N*N)
    for y in range(N):
        for x in range(N):
            u, v = x/(N-1), y/(N-1)
            # x ±4, y [7,13], Z=0. All 32,258 triangles share the same plane.
            b += p("8fBif", -4+8*u, 7+6*v, 0, 0, 0, -1, u, v, 0, 0, 1)
    count = 6*(N-1)*(N-1)
    b += p("I", count)
    for y in range(N-1):
        for x in range(N-1):
            a = y*N+x
            b += p("6i", a, a+N+1, a+1, a, a+N, a+N+1)
    b += p("II", 0, 1)
    # saturated magenta witness, no transparency/sphere/edge, no external textures.
    b += txt("Coverage Matte")*2
    b += p("11fB", .96, .02, .84, 1, 0, 0, 0, 1, .48, .01, .42, 1)
    b += p("5fiiBBB", 0, 0, 0, 1, 0, -1, -1, 0, 1, 0)
    b += txt("") + p("II", count, 1)
    b += txt("Root")*2 + p("3fiiH3f", 0, 10, 0, -1, 0, 30, 0, 1, 0)
    b += p("IIII", 0, 0, 0, 0)  # morphs, display, rigid, joint
    return bytes(b)


def vmd_head(name):
    name_bytes = name if isinstance(name, bytes) else name.encode("ascii")
    if len(name_bytes) >= 20:
        raise ValueError("VMD 0002 model-name field must be NUL terminated")
    return b"Vocaloid Motion Data 0002".ljust(30, b"\0") + name_bytes.ljust(20, b"\0")


def motion():
    b = bytearray(vmd_head(LABEL) + p("I", 3))
    interp = bytes([20]*8+[107]*8)*4
    for frame, root in ((0, 0), (151, .9), (END, 1.5)):
        b += b"Root".ljust(15, b"\0") + p("I7f", frame, root, 0, 0, 0, 0, 0, 1) + interp
    b += p("IIIII", 0, 0, 0, 0, 0)
    return bytes(b)


def camera(distance):
    if distance not in (FAR, NEAR):
        raise ValueError("fixed coverage pair only")
    # Public DTD's v2 camera loader checks the first 13 bytes (including NUL).
    camera_name = bytes.fromhex("834a8381838981458fc696be")
    b = bytearray(vmd_head(camera_name) + p("III", 0, 0, 2))
    for frame in (0, END):
        # Public DTD v2 reads 24 interpolation bytes, 32-bit FoV, then perspective byte.
        # Flag one selects the orthographic branch. Pitch/yaw/roll and FoV are constant.
        b += p("If6f", frame, distance, 0, 10, 0, 0, 0, 0)
        b += bytes([20, 107, 20, 107])*6
        b += p("IB", 45, 1)
    b += p("III", 0, 0, 0)  # light, shadow, IK
    return bytes(b)


def manifest(inputs):
    return {
        "schema": "DTD-owned-orthographic-coverage/1",
        "scope": "native_app_synthetic_no_ray",
        "dimensions_world": [8, 6], "camera_target": [0, 10, 0],
        "vertices": N*N, "triangles": 2*(N-1)*(N-1),
        "orthographic_flag": 1, "fov": 45, "motion_end": END,
        "still_pose": 0, "recommended_arms": ["far", "near", "far"],
        "far_distance": FAR, "near_distance": NEAR, "area_ratio": (FAR/NEAR)**2,
        "files": {name: {"sha256": hashlib.sha256(b).hexdigest(), "bytes": len(b)}
                  for name, b in inputs.items()},
    }


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("output", type=Path)
    args = cli.parse_args()
    args.output.mkdir(exist_ok=False)
    inputs = {RIG: rig(), MOTION: motion(), NEAR_FILE: camera(NEAR), FAR_FILE: camera(FAR)}
    inputs["manifest.json"] = (json.dumps(manifest(inputs), indent=2) + "\n").encode("ascii")
    for name, data in inputs.items():
        with (args.output / name).open("xb") as f:
            f.write(data)


if __name__ == "__main__":
    main()
