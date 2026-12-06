#!/usr/bin/env python3
"""Check source-owned FHD-ish viewport stills. No ownership, FPS or timing claim."""
import argparse
import json
import struct
from pathlib import Path

from make_coverage import FAR, NEAR


def require(test, reason):
    if not test:
        raise ValueError(reason)


def pixels(blob):
    require(len(blob) >= 54 and blob[:2] == b"BM", "BMP signature")
    length, a, b, src = struct.unpack_from("<IHHI", blob, 2)
    head, w, h, planes, bits, compression = struct.unpack_from("<IiiHHI", blob, 14)
    require(length == len(blob) and a == b == 0 and head in (40, 108, 124) and
            src == 14+head and planes == 1 and bits in (24,32) and compression == 0,
            "only unpacked truecolor BMP")
    require(320 <= w <= 3840 and 175 <= abs(h) <= 2160 and 1 <= w/abs(h) <= 2.4,
            "viewport extent not qualified")
    rows = abs(h)
    bytesp = bits//8
    stride = (w*bytesp+3)&~3
    require(src+rows*stride == len(blob), "BMP byte extent")
    return w, rows, (
        memoryview(blob)[src + (rows-y-1 if h>0 else y)*stride:][:w*bytesp]
        for y in range(rows)
    ), bytesp


def bounds(blob):
    w,h,rows,p = pixels(blob)
    n, xmin,xmax,ymin,ymax = 0,w,-1,h,-1
    for y,row in enumerate(rows):
        for x in range(w):
            b,g,r = row[p*x:p*x+3]
            if r >= 80 and b >= 70 and r-g >= 42 and b-g >= 35:
                n += 1
                xmin,xmax = min(xmin,x),max(xmax,x)
                ymin,ymax = min(ymin,y),max(ymax,y)
    require(n >= 1000, "no positive model coverage")
    bw,bh = xmax-xmin+1,ymax-ymin+1
    require(min(xmin,w-xmax-1,ymin,h-ymax-1) >= max(12,int(min(w,h)*.035)),
            "geometry at the viewport edge")
    require(n / (bw*bh) >= .94, "not the complete dense rectangle")
    return dict(w=w,h=h,area=n,bw=bw,bh=bh,cx=(xmin+xmax)/2,cy=(ymin+ymax)/2)


def assess(stills, order):
    require(len(stills)==3 and order in ("far-near-far","near-far-near"), "three exact arms")
    rows = [bounds(b) for b in stills]
    w,h = rows[0]["w"],rows[0]["h"]
    require(all(r["w"]==w and r["h"]==h for r in rows), "viewport mismatch")
    for row,role in zip(rows,order.split("-")):
        distance=abs(NEAR if role=="near" else FAR)
        ew, eh = (8*w)/distance,(6*w)/distance
        require(abs(row["bw"]-ew) <= max(3,.075*ew) and abs(row["bh"]-eh) <= max(3,.075*eh),
                "wrong projected scale or partial geometry")
        require(abs(row["cx"]-(w-1)/2) <= max(3,.025*w) and
                abs(row["cy"]-(h-1)/2) <= max(3,.025*h), "not the centered fixed pose")
    a,b,c = rows
    require(abs(a["area"]-c["area"])/max(a["area"],c["area"]) <= .04 and
            abs(a["cx"]-c["cx"]) <= 2 and abs(a["cy"]-c["cy"]) <= 2,
            "return arm does not match")
    ratios=([b["area"]/a["area"],b["area"]/c["area"]] if order.startswith("far")
            else [a["area"]/b["area"],c["area"]/b["area"]])
    require(all(2.65 <= r <= 3.45 for r in ratios), "near/far shaded area mismatch")
    return {"scope":"owned_orthographic_still_only", "actualDisplayedFpsMeasured":False,
            "nativeTimingQualified":False, "w":w,"h":h, "order":order,
            "near_to_far_area_ratio":[round(r,5) for r in ratios],
            "area":[r["area"] for r in rows]}


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("bmp", type=Path, nargs=3)
    cli.add_argument("--order", choices=("far-near-far","near-far-near"), default="far-near-far")
    a = cli.parse_args()
    try:
        require(len({p.resolve() for p in a.bmp})==3, "three distinct capture files")
        require(all(54 <= p.stat().st_size<=3840*2160*4+138 for p in a.bmp),"file bounds")
        print(json.dumps(assess([p.read_bytes() for p in a.bmp],a.order),separators=(",",":")))
    except (ValueError,OSError,struct.error) as e:
        # No file names, image data, paths, host identifiers, or raw logs.
        reason = str(e) if type(e) is ValueError else "BMP unreadable or malformed"
        print(json.dumps({"status":"coverage_unqualified","reason":reason}))
        raise SystemExit(2)


if __name__ == "__main__":
    main()
