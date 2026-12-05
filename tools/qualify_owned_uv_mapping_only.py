#!/usr/bin/env python3
"""Read three owned, locally exported PNGs; emit only aggregate proof or rejection."""
import json, sys
from pathlib import Path
from PIL import Image
PIXELS_MAX = 2073600
# Quantized shader output at no UV edits, exact generated single material.
PALETTES = ((64,159,64), (159,64,191))
COLOR_TOLERANCE = 3
DIFF_REQUIRED = 24
TILE = 8
MIN_CHANGED_PER_SIGNATURE = 128

class Reject(Exception):pass

def decode(p):
    if p.is_symlink() or not p.is_file() or not 32<p.stat().st_size<16*1024*1024:
        raise Reject("unexpected-file")
    with Image.open(p) as im:
        if im.format!="PNG" or getattr(im,"n_frames",1)!=1 or im.width*im.height>PIXELS_MAX:
            raise Reject("unexpected-raster")
        if im.width<TILE*2 or im.height<TILE:
            raise Reject("invalid-dimensions")
        return im.size, im.convert("RGB").tobytes()

def robust_tile_and_area(mask,w,h):
    # Integral column counts in an exact TILE-row moving band; avoid choosing ROI from A.
    sums=[0]*w
    lo=w; hi=-1
    hits=sum(mask)
    for y in range(h):
        off=y*w
        old=(y-TILE)*w
        for x in range(w):
            sums[x]+=mask[off+x]-(mask[old+x] if y>=TILE else 0)
        if y+1<TILE:continue
        run=0
        for x,v in enumerate(sums):
            run=(run+1) if v==TILE else 0
            if run>=TILE:
                lo=min(lo,x-TILE+1)
                hi=max(hi,x)
    return hits,lo,hi

def qualify(size,a,b,c):
    w,h=size
    if w<TILE*2 or h<TILE or w*h>PIXELS_MAX or any(len(r)!=3*w*h for r in (a,b,c)):
        raise Reject("raster-shape")
    if a!=c:
        raise Reject("stock-bookends-rgb-mismatch")
    masks=[bytearray(w*h),bytearray(w*h)]
    changed=0
    for px in range(w*h):
        off=px*3
        ar,ag,ab=a[off:off+3]; br,bg,bb=b[off:off+3]
        dr,dg,db=abs(ar-br),abs(ag-bg),abs(ab-bb)
        if max(dr,dg,db)<DIFF_REQUIRED:
            continue
        changed+=1
        for m,(r,g,b0) in zip(masks,PALETTES):
            if max(abs(br-r),abs(bg-g),abs(bb-b0))<=COLOR_TOLERANCE:
                m[px]=1
    left,right=(robust_tile_and_area(m,w,h) for m in masks)
    if any(count<MIN_CHANGED_PER_SIGNATURE or hi<lo for count,lo,hi in (left,right)):
        raise Reject("missing-authored-solid-change")
    if left[2]>=right[1]:
        raise Reject("ambiguous-authored-signature-order")
    return {"status":"owned-mapping-visual-positive","rgb_restore_exact":True,
            "changed_pixels_some_channel_delta_at_least_24":changed,
            "authored_left_pixels":left[0],"authored_right_pixels":right[0],
            "scope":"Frame-zero mock-free visual mapping and removal only; no saved-project, EMM, timing or UV morph proof."}

def main():
    root=Path(sys.argv[1])
    if root.is_symlink() or not root.is_dir():
        raise Reject("unexpected-root")
    (size,a),(sb,b),(sc,c)=(decode(root/(label+".png")) for label in ("unmapped","mapped","removed"))
    if size!=sb or size!=sc:
        raise Reject("raster-dimensions-changed")
    print(json.dumps(qualify(size,a,b,c),separators=(',',':')))

if __name__=="__main__":
    try: main()
    except Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}))
        raise SystemExit(1)
    except (OSError,ValueError,IndexError,Image.DecompressionBombError):
        print('{"status":"held","reason":"cannot-decode-owned-rasters"}')
        raise SystemExit(1)
