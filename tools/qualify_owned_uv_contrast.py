#!/usr/bin/env python3
"""Held UV contrast variant reducer; outputs aggregates, reads no weighted image to freeze ROIs."""
import json, sys
from pathlib import Path
from PIL import Image

BASE = ((191,96,64),(96,191,191))
TARGETS = {"uv1-weighted": (0,0,(128,96,64)), "uv2-weighted": (1,1,(96,128,191))}
MAPPED = ("uv1-base","uv1-weighted","uv1-restored","uv2-base","uv2-weighted","uv2-restored")
MAX_PIXELS=2073600
TILE=8

class Reject(Exception):pass
def need(ok,reason):
    if not ok:raise Reject(reason)

def decode(path):
    need(path.is_file() and not path.is_symlink() and 32<path.stat().st_size<16*1024*1024,"owned-file")
    with Image.open(path) as im:
        need(im.format=="PNG" and im.mode in ("RGB","RGBA") and getattr(im,"n_frames",1)==1 and
             not im.info.get("icc_profile") and im.width*im.height<=MAX_PIXELS,"raster-shape-or-profile")
        return im.size, im.convert("RGB").tobytes()

def near(a,b,tol):
    return all(abs(i-j)<=tol for i,j in zip(a,b))

def tile_band(mask,w,h):
    totals=[0]*w
    first=None; minleft=w; maxright=-1
    for y in range(h):
        row=y*w
        old=(y-TILE)*w
        for x in range(w):
            totals[x]+=mask[row+x]-(mask[old+x] if y>=TILE else 0)
        if y+1<TILE: continue
        run=0
        for x,value in enumerate(totals):
            run=run+1 if value==TILE else 0
            if run>=TILE:
                x0=x-TILE+1
                if first is None:first=(x0,y-TILE+1,x+1,y+1)
                minleft=min(minleft,x0);maxright=max(maxright,x)
    return first,minleft,maxright,sum(mask)

def freeze(dim,before,mapped):
    w,h=dim
    need(w>=2*TILE and h>=TILE and w*h<=MAX_PIXELS and len(before)==len(mapped)==3*w*h,"raster-shape")
    masks=[bytearray(w*h),bytearray(w*h)]
    for k in range(w*h):
        a=before[3*k:3*k+3]; b=mapped[3*k:3*k+3]
        if max(abs(i-j) for i,j in zip(a,b))<24:continue
        for mask,color in zip(masks,BASE):
            if near(b,color,3):mask[k]=1
    left,right=(tile_band(m,w,h) for m in masks)
    need(all(roi is not None and count>=128 for roi,x0,x1,count in (left,right)),"missing-authored-solid-change")
    need(left[2]<right[1],"ambiguous-authored-signature-order")
    return (left[0],right[0]),(left[3],right[3])

def metrics(image,width,roi):
    x0,y0,x1,y1=roi
    data=tuple(image[(y*width+x)*3:(y*width+x)*3+3] for y in range(y0,y1) for x in range(x0,x1))
    bands=[]
    for values in zip(*data):
        ordered=sorted(values)
        bands.append(tuple(ordered[int((len(ordered)-1)*q)] for q in (.1,.5,.9)))
    return tuple(bands)

def qualify(dim,before,baseline,lookup):
    rois,counts=freeze(dim,before,baseline)
    w,h=dim
    base=None; magnitudes={}
    for label in MAPPED:
        pixels=baseline if label=="uv1-base" else lookup(label)
        need(len(pixels)==3*w*h,"raster-shape")
        measured=tuple(metrics(pixels,w,b) for b in rois)
        need(all(hi-lo<=4 for roi in measured for lo,_,hi in roi),"nonuniform-owned-interior")
        mid=tuple(tuple(band[1] for band in roi) for roi in measured)
        wanted=list(BASE)
        if label in TARGETS:
            region,channel,value=TARGETS[label]
            wanted[region]=value
        need(all(near(x,y,5) for x,y in zip(mid,wanted)),"unexpected-channel-or-value")
        if label=="uv1-base":
            base=mid
        elif label in TARGETS:
            delta=mid[region][channel]-base[region][channel]
            need(delta<=-40,"weak-or-wrong-direction-morph")
            need(all(abs(mid[r][c]-base[r][c])<=3 for r in range(2) for c in range(3)
                     if (r,c)!=(region,channel)),"wrong-channel-or-region-changed")
            magnitudes[label]=delta
        else:
            need(all(near(x,y,3) for x,y in zip(mid,base)),"mapped-baseline-drift")
    need(lookup("removed")==before,"stock-bookends-rgb-mismatch")
    return {"status":"candidate-contrasting-uv-both-morphs","left_activation_pixels":counts[0],
            "right_activation_pixels":counts[1],"uv1_left_red_delta":magnitudes["uv1-weighted"],
            "uv2_right_green_delta":magnitudes["uv2-weighted"],"exact_stock_rgb_restore":True}

def main():
    root=Path(sys.argv[1]);need(root.is_dir() and not root.is_symlink(),"owned-root")
    dim,before=decode(root/"unmapped.png")
    baseline_dim,baseline=decode(root/"uv1-base.png")
    need(dim==baseline_dim,"raster-dimensions-changed")
    def lookup(label):
        d,p=decode(root/(label+".png"));need(d==dim,"raster-dimensions-changed");return p
    print(json.dumps(qualify(dim,before,baseline,lookup),separators=(",",":")))

if __name__=="__main__":
    try:main()
    except Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}));raise SystemExit(1)
    except (ValueError,IndexError,OSError,Image.DecompressionBombError):
        print('{"status":"held","reason":"cannot-decode-owned-rasters"}');raise SystemExit(1)
