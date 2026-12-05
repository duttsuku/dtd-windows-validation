#!/usr/bin/env python3
"""Freeze decoded full-frame equality, never upload generated rasters."""
from hashlib import sha256
import json
from pathlib import Path
import sys
from PIL import Image

LAYOUT=('unmapped','uv1-base','uv1-weighted','uv1-restored',
        'uv2-base','uv2-weighted','uv2-restored','removed')
def need(condition,reason):
    if not condition:raise ValueError(reason)

def run(root):
    need(root.is_dir() and not root.is_symlink(),'ambiguous_owned_raster_directory')
    expected={p+'.png' for p in LAYOUT}
    need({p.name for p in root.iterdir() if p.name.endswith('.png')}==expected,'owned_exact_eight_rasters')
    common=None;values=[]
    for phase in LAYOUT:
        p=root/(phase+'.png')
        need(p.is_file() and not p.is_symlink() and p.parent.resolve()==p.resolve().parent and
             32<p.stat().st_size<16777216,'owned_raster_file')
        with Image.open(p) as im:
            need(im.format=='PNG' and getattr(im,'n_frames',1)==1 and
                 0<im.width*im.height<=2073600,'owned_raster_format')
            if common is None:common=im.size
            need(im.size==common,'owned_raster_dimensions')
            values.append(sha256(im.convert('RGB').tobytes()).hexdigest())
    need(values[0]==values[-1] and values[1]==values[3]==values[4]==values[6] and
         values[2]!=values[1] and values[5]!=values[4],'owned_raster_phased_restore')
    return dict(phases=LAYOUT,dimensions=common,rgb_hashes=values)

if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'args');print(json.dumps(run(Path(sys.argv[1])),separators=(',',':')))
    except (OSError,ValueError,Image.DecompressionBombError):
        print('{"status":"owned_exact_rgb_unqualified"}');sys.exit(2)
