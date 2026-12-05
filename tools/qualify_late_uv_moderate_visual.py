#!/usr/bin/env python3
"""Held stock MME projection reducer. Independent V03 reducer must pass first."""
import json,sys
from pathlib import Path
from PIL import Image
import qualify_owned_uv_contrast as old

CASES=("early","late")
STEPS=("a1","b","a2")
LABELS=("unmapped",*old.MAPPED,"removed")
def require(ok,reason):
    if not ok:raise old.Reject(reason)
def arm(root,previous=None):
    require(root.is_dir() and not root.is_symlink(),"owned-renders")
    require({p.name for p in root.iterdir()}=={n+".png" for n in LABELS},"phase-inventory")
    dim,plain=old.decode(root/"unmapped.png")
    frames={"unmapped":plain}
    def fetch(n):
        if n not in frames:
            d,p=old.decode(root/(n+".png"))
            require(d==dim,"raster-dimensions-changed")
            frames[n]=p
        return frames[n]
    result=old.qualify(dim,plain,fetch("uv1-base"),fetch)
    require(set(frames)==set(LABELS),"missing-phase")
    if previous is not None:
        size,baseline=previous
        require(dim==size and frames==baseline,"cross-arm-full-rgb-mismatch")
    return (dim,frames),{k:result[k] for k in ("left_activation_pixels","right_activation_pixels",
             "uv1_left_red_delta","uv2_right_green_delta")}
def qualify(root):
    require(root.is_dir() and not root.is_symlink(),"owned-root")
    out={}
    for case in CASES:
        baseline=None
        rows=[]
        for phase in STEPS:
            parent=root/(case+"-"+phase)
            require(parent.is_dir() and not parent.is_symlink(),"owned-arm")
            frames,result=arm(parent/"renders",baseline)
            if baseline is None:baseline=frames
            rows.append(result)
        out[case]=rows
    return {"status":"qualified_moderate_projection_only","exact_full_RGB_phases_per_arm":8,
            "arms":out,"scope":"Authored projected frame-0 behavior only; V03 identity is separate."}
if __name__=="__main__":
    try:
        require(len(sys.argv)==2,"usage")
        print(json.dumps(qualify(Path(sys.argv[1])),separators=(",",":")))
    except old.Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}));raise SystemExit(1)
    except (OSError,ValueError,TypeError,Image.DecompressionBombError):
        print('{"status":"held","reason":"cannot-decode-owned-rasters"}');raise SystemExit(1)
