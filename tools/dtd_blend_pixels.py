"""Validate private raw RGB crops for same-fixture pixel parity.
Inputs: width height opaque-A opaque-A2 translucent-A translucent-B translucent-A2.
Controls are deliberately not compared across alpha as if alpha were neutral.
"""
import argparse
from pathlib import Path
import json

def is_tile(rgb):
    r,g,b=rgb
    return g>105 and g-r>35 and g-b>35

def verify(width,height,o1,o2,t1,tb,t2):
    if not (128<=width<=3840 and 120<=height<=2160):
        raise ValueError("viewport evidence dimensions")
    frames=(o1,o2,t1,tb,t2)
    if any(len(x)!=width*height*3 for x in frames): raise ValueError("RGB length mismatch")
    # Coordinates are relative to the outer grid cell bounds, not the
    # non-white bbox. Validate the expected 120 isolated centers and gutters
    # against actual pixels; dimensions/crop must be fixed before comparison.
    centers=[]; gutters=[]
    for row in range(10):
        for col in range(12):
            x=int((col+0.5)*width/12)
            y=int((row+0.5)*height/10)
            p=3*(y*width+x);centers.append(p)
            if col<11:
                x=int((col+1)*width/12)
                gutters.append(3*(y*width+x))
    for f in frames:
        if sum(is_tile(f[p:p+3]) for p in centers)!=120:
            raise ValueError("all expected material centers not rendered")
        if sum(is_tile(f[p:p+3]) for p in gutters)>2:
            raise ValueError("toolbox/silhouette/overlay contaminates calibrated gutters")
    if o1!=o2: raise ValueError("opaque A/A pixels not stable")
    if t1!=t2: raise ValueError("translucent A/A pixels not stable")
    if tb!=t1: raise ValueError("translucent B changed render pixels")
    if sum(o1[p:p+3]!=t1[p:p+3] for p in centers)<100:
        raise ValueError("alpha not visibly distinct in expected tile interiors")
    return {"status":"ok","matched_material_centers":120,"exact_pixel_parity":"opaque A/A; translucent A/B/A"}

def selftest():
    width,height=240,200
    o,t=bytearray([240]*(width*height*3)),bytearray([240]*(width*height*3))
    for row in range(10):
        for col in range(12):
            p=3*((20*row+10)*width+(20*col+10))
            o[p:p+3]=bytes((30,220,70));t[p:p+3]=bytes((50,210,90))
    check=(width,height,bytes(o),bytes(o),bytes(t),bytes(t),bytes(t))
    assert verify(*check)["matched_material_centers"]==120
    tampered=bytearray(t);tampered[-1]=0
    for bad in ((width,height,bytes(o),bytes(o),bytes(t),bytes(tampered),bytes(t)),
                (width,height,bytes(o),bytes(o),bytes(o),bytes(o),bytes(o)),
                (width,height,bytes(len(o)),bytes(o),bytes(t),bytes(t),bytes(t))):
        try: verify(*bad)
        except ValueError: pass
        else: raise AssertionError("accepted invalid crop or missing alpha witness")
    print("PASS blend crop parity: golden and three invalid cases")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--self-test",action="store_true")
    p.add_argument("case",nargs="*")
    a=p.parse_args()
    if a.self_test: selftest()
    else:
        if len(a.case)!=7: p.error("expected width height and 5 renderer crops")
        w,h=map(int,a.case[:2])
        if not (128<=w<=3840 and 120<=h<=2160): p.error("invalid width/height")
        files=list(map(Path,a.case[2:]))
        if any(f.is_symlink() or not f.is_file() or f.stat().st_size!=w*h*3 for f in files): p.error("invalid RGB source")
        try: print(json.dumps(verify(w,h,*(f.read_bytes() for f in files))))
        except ValueError as e: p.exit(2,str(e)+"\n")
