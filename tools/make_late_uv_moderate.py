#!/usr/bin/env python3
"""Author matched moderate extra-UV PMX specimens. No output directory by default."""
import argparse, hashlib, json, pathlib, struct

N=32
PANEL=N*N
FX_SHA="41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd"
LEAF=("UvModerateEarly.pmx","UvModerateLate.pmx")
UV_FORMAT="8f8fBif"
TRAFFIC_KIND=("early","late")

def pack(f,*v):
    return struct.pack("<"+f,*v)

def text(s):
    raw=s.encode("utf-16-le")
    return pack("i",len(raw))+raw

def both_names(s):
    return text(s)*2

def central():
    return [row*N+col for row in range(10,22) for col in range(10,22)]

def morph_records(panel,kind):
    start=panel*PANEL
    patch=central()
    inset=set(patch)
    shared=patch[:96]
    prior_only=[i for i in range(PANEL) if i not in inset][:160]
    first=shared+prior_only if kind=="early" else prior_only+shared
    assert len(patch)==144 and len(first)==256 and len(set(first)&inset)==96
    d0=(.125,0,0,0) if panel==0 else (0,.125,0,0)
    d1=(.5,0,0,0) if panel==0 else (0,.5,0,0)
    family=4+panel
    helper="PriorUv1" if panel==0 else "PriorUv2"
    visible="UVCase2" if panel==0 else "UVCase1"
    return tuple(both_names(name)+pack("BBi",4,family,len(indices))+
                 b"".join(pack("i4f",start+i,*offset) for i in indices)
                 for name,indices,offset in ((helper,first,d0),(visible,patch,d1)))

def author_pmx(kind):
    if kind not in TRAFFIC_KIND:raise ValueError("expected early or late")
    blob=bytearray(b"PMX "+pack("fB",2.,8)+bytes((0,2,4,4,4,4,4,4)))
    blob+=both_names("DTD Owned UV Color")+both_names("Source-owned diagnostic only")
    blob+=pack("i",2*PANEL)
    center=set(central())
    base=((.25,.125,.375,.25,.125,.625,.875,.25),
          (.625,.125,.375,.75,.125,.25,.875,.25))
    bounds=((-5,-1),(1,5))
    for panel in range(2):
        left,right=bounds[panel]
        for row in range(N):
            v=row/(N-1)
            for col in range(N):
                u=col/(N-1)
                uv=base[panel] if row*N+col in center else (.5,)*8
                blob+=pack(UV_FORMAT,left+(right-left)*u,6+6*v,0,0,0,-1,u,v,*uv,0,0,1)
    faces=2*2*(N-1)*(N-1)
    blob+=pack("i",3*faces)
    for p in range(2):
        for row in range(N-1):
            for col in range(N-1):
                i=p*PANEL+row*N+col
                blob+=pack("6i",i,i+N+1,i+1,i,i+N,i+N+1)
    blob+=pack("ii",0,1)+both_names("UVProbe")
    blob+=pack("11fB",.1,.8,.25,1.,0,0,0,1.,.1,.1,.1,1)
    blob+=pack("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)+text("")+pack("ii",3*faces,1)
    blob+=both_names("Root")+pack("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    blob+=pack("i",4)
    for panel in range(2):
        for record in morph_records(panel,kind):
            blob+=record
    blob+=pack("3i",0,0,0) # PMX 2.0 display frames, rigid bodies, joints
    return bytes(blob)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--output",type=pathlib.Path)
    ap.add_argument("--effect",type=pathlib.Path,help="exact previously authored UvContrastProbe.fx")
    a=ap.parse_args()
    specs={leaf:author_pmx(kind) for leaf,kind in zip(LEAF,TRAFFIC_KIND)}
    if a.output:
        if a.effect is None or not a.effect.is_file() or a.effect.is_symlink():
            raise SystemExit("Need exact existing authored contrast effect to stage PMX")
        fx=a.effect.read_bytes()
        if hashlib.sha256(fx).hexdigest()!=FX_SHA:raise SystemExit("Contrast effect SHA mismatch")
        a.output.mkdir(exist_ok=False)
        for d in ("model","effect"):(a.output/d).mkdir()
        for leaf,data in specs.items():
            with (a.output/"model"/leaf).open("xb") as f:f.write(data)
        with (a.output/"effect"/"UvContrastProbe.fx").open("xb") as f:f.write(fx)
    print(json.dumps({"specimens":{name:{"bytes":len(data),"sha256":hashlib.sha256(data).hexdigest()}
                 for name,data in specs.items()},"fx_sha256":FX_SHA},separators=(",",":")))

if __name__=="__main__":main()
