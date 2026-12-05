#!/usr/bin/env python3
"""Fail-closed owned rendered-ROI cross-check; never finds a ROI by color."""
import json, math, sys
from pathlib import Path
from statistics import median
from PIL import Image
root=Path(sys.argv[1])
profile=json.loads((root/"frozen-rois.json").read_text())
labels=("unmapped","uv1-base","uv1-weighted","uv1-restored",
        "uv2-base","uv2-weighted","uv2-restored","removed")
baseline=((64,159,64),(159,64,191))
def need(ok,why):
    if not ok:raise ValueError(why)
def stats(im,b):
    p=list(im.crop(b).getdata())
    return tuple(tuple(sorted(q)[int((len(q)-1)*f)] for f in (.1,.5,.9))
                 for q in zip(*p))
def near(a,b,t):return all(abs(x-y)<=t for x,y in zip(a,b))
out={}; dim=None
for label in labels:
    source=root/(label+".png")
    need(source.is_file() and not source.is_symlink(), "missing/aliased owned PNG")
    with Image.open(source) as im:
        need(im.format=="PNG" and im.mode in ("RGB","RGBA"),"non RGB PNG")
        need(not im.info.get("icc_profile"),"unverified color profile")
        im=im.convert("RGB")
        if dim is None:
            dim=im.size
            rois=tuple(tuple(profile[k]) for k in ("left","right"))
            for b in rois:
                need(len(b)==4 and all(type(x)==int for x in b),"bad ROI")
                x0,y0,x1,y1=b
                need(0<=x0 and x1<=dim[0] and x1-x0>=8 and 0<=y0 and y1<=dim[1] and y1-y0>=8,"bad extent")
            need(rois[0][2]<rois[1][0],"overlapping/out-of-order ROIs")
        need(dim==im.size,"changed extent")
        out[label]=tuple(stats(im,b) for b in rois)
def middle(label):
    return tuple(tuple(q[1] for q in roi) for roi in out[label])
for label in labels[1:-1]:
    for roi in out[label]:
        need(all(p90-p10<=4 for p10,_,p90 in roi),"nonuniform owned panel interior")
    want=[list(x) for x in baseline]
    if label=="uv1-weighted":want[0][0]=128
    if label=="uv2-weighted":want[1][1]=128
    need(all(near(g,w,5) for g,w in zip(middle(label),want)),"unexpected channel/anomaly")
for label in ("uv1-restored","uv2-base","uv2-restored"):
    need(all(near(g,w,3) for g,w in zip(middle(label),middle("uv1-base"))),"baseline drift")
for label,region,channel in (("uv1-weighted",0,0),("uv2-weighted",1,1)):
    a=middle("uv1-base"); b=middle(label)
    need(b[region][channel]-a[region][channel]>=40,"weak morph signature")
    need(all(abs(a[r][c]-b[r][c])<=3 for r in range(2) for c in range(3) if (r,c)!=(region,channel)),
         "wrong channel/region changed")
need(all(near(g,w,3) for g,w in zip(middle("unmapped"),middle("removed"))),"unmapped control drift")
need(sum(abs(x-y) for r,s in zip(middle("unmapped"),middle("uv1-base")) for x,y in zip(r,s))>=48,
     "no effect activation difference")
print(json.dumps({"status":"pass","linear_complete_owned_effect_color_signature":True,"roi_medians":{label:middle(label) for label in labels}}))
