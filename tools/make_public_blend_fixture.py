"""Deterministic DTD-owned fixed-function blend probe. No external assets."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct

COLS, ROWS = 12, 10
LABEL = "DTD blend tiles"
PAL = ((0.04,0.92,0.20), (0.06,0.76,0.25), (0.14,0.98,0.20))
ALPHA = {"opaque":1.0, "translucent":0.75}
GUTTER = 0.13
PINNED = {
    "opaque.pmx": "2ca38502091ed4db0dbf8363095feaded778ba71bdf07f586e9055baf8da1a9b",
    "translucent.pmx": "2500a0afb5ea100485c3b3b94a8eaa8c7fab1daf8d8d31a6d9f80005243bec18",
    "shared-loop.vmd": "5d5e54bd5a40776938e2b6bf89c9c31a7e2a17d2fdc5c8191aa97fc74319877a",
}


def pack(fmt,*x): return struct.pack("<"+fmt,*x)
def text(s):
    b=s.encode("utf-16-le")
    return pack("i",len(b))+b

def tile(i):
    row,col=divmod(i,COLS)
    return (row,col,(col+2*row)%len(PAL))

def make_pmx(mode):
    alpha=ALPHA[mode]
    out=bytearray(b"PMX "+pack("fB",2.0,8)+bytes((0,0,4,4,4,4,4,4)))
    out+=text(LABEL)*2+text("DTD-owned blend validation")*2
    out+=pack("i",4*COLS*ROWS)
    for i in range(COLS*ROWS):
        row,col,_=tile(i)
        # Match the public fixture's extents and triangle winding. Gutter
        # makes each material geometrically disconnected from every other.
        for dx,dy in ((GUTTER,GUTTER),(1-GUTTER,GUTTER),
                      (GUTTER,1-GUTTER),(1-GUTTER,1-GUTTER)):
            u=(col+dx)/COLS
            v=(row+dy)/ROWS
            out+=pack("8fBif",-5+10*u,5+10*v,0,0,0,-1,u,v,0,0,1)
    out+=pack("i",6*COLS*ROWS)
    for i in range(COLS*ROWS):
        a=4*i
        out+=pack("6i",a,a+3,a+1,a,a+2,a+3)
    out+=pack("ii",0,COLS*ROWS)
    for i in range(COLS*ROWS):
        row,col,palette=tile(i)
        name=f"tile-{row:02d}-{col:02d}"
        out+=text(name)*2
        r,g,b=PAL[palette]
        # No flags: no edge/self-shadow/double-sided override. Therefore
        # the translucent clone reaches the branch solely via Diffuse.a.
        out+=pack("11fB",r,g,b,alpha,0,0,0,1,0.02,0.20,0.04,0)
        out+=pack("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)
        out+=text("")+pack("i",6)
    out+=pack("i",1)+text("Root")*2+pack("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    out+=pack("4i",0,0,0,0)
    return bytes(out)

def make_vmd():
    out=bytearray(b"Vocaloid Motion Data 0002".ljust(30,b"\0"))
    out+=LABEL.encode("ascii").ljust(20,b"\0")+pack("I",3)
    interpolation=bytes([20]*8+[107]*8)*4
    for frame,x in ((0,0),(450,1),(900,2)):
        out+=b"Root".ljust(15,b"\0")+pack("I7f",frame,x,0,0,0,0,0,1)+interpolation
    out+=pack("5I",0,0,0,0,0)
    return bytes(out)

class Reader:
    def __init__(self, b): self.b=b;self.i=0
    def take(self,n):
        s=self.b[self.i:self.i+n]; self.i+=n
        if len(s)!=n: raise ValueError("truncated fixture")
        return s
    def read(self,f): return struct.unpack("<"+f,self.take(struct.calcsize("<"+f)))
    def txt(self):
        n,=self.read("i")
        if n<0 or n>256 or n%2: raise ValueError("corrupt PMX text")
        return self.take(n).decode("utf-16-le")

def verify(data,mode):
    r=Reader(data)
    if r.take(4)!=b"PMX " or r.read("fB")!=(2.0,8) or r.take(8)!=bytes((0,0,4,4,4,4,4,4)):
        raise ValueError("PMX format")
    if [r.txt() for _ in range(2)]!=[LABEL,LABEL]: raise ValueError("PMX name")
    r.txt();r.txt()
    if r.read("i")!=(4*COLS*ROWS,): raise ValueError("vertex count")
    for i in range(COLS*ROWS):
        row,col,_=tile(i)
        for dx,dy in ((GUTTER,GUTTER),(1-GUTTER,GUTTER),
                      (GUTTER,1-GUTTER),(1-GUTTER,1-GUTTER)):
            v=r.read("8fBif")
            u,y=(col+dx)/COLS,(row+dy)/ROWS
            if abs(v[0]-(-5+10*u))>2e-6 or abs(v[1]-(5+10*y))>2e-6 or v[2:6]!=(0.,0.,0.,-1.) or v[8:]!=(0,0,1.):
                raise ValueError("tile position or independent Root encoding")
    if r.read("i")!=(6*COLS*ROWS,): raise ValueError("index count")
    for i in range(COLS*ROWS):
        a=4*i
        if r.read("6i")!=(a,a+3,a+1,a,a+2,a+3): raise ValueError("tile index segregation / winding")
    if r.read("ii")!=(0,COLS*ROWS): raise ValueError("texture/material count")
    alpha_offsets=[]
    for i in range(COLS*ROWS):
        row,col,pal=tile(i)
        if r.txt()!=f"tile-{row:02d}-{col:02d}" or r.txt()!=f"tile-{row:02d}-{col:02d}":
            raise ValueError("tile material ordering")
        alpha_offsets.append(r.i+12)
        v=r.read("11fB")
        if v[3]!=ALPHA[mode] or any(abs(x-y)>1e-7 for x,y in zip(v[:3],PAL[pal])) or v[-1]!=0:
            raise ValueError("diffuse alpha, palette or render flags")
        if r.read("5fiiBBB")!=(0.,0.,0.,1.,0.,-1,-1,0,1,0) or r.txt() or r.read("i")!=(6,):
            raise ValueError("material fields / span")
    if r.read("i")!=(1,) or r.txt()!="Root" or r.txt()!="Root": raise ValueError("bone name")
    if r.read("3fiiH3f")!=(0.,0.,0.,-1,0,30,0.,1.,0.) or r.read("4i")!=(0,0,0,0) or r.i!=len(data):
        raise ValueError("bone/tail format")
    return alpha_offsets

def fixtures():
    opaque,trans=make_pmx("opaque"),make_pmx("translucent")
    a=verify(opaque,"opaque");b=verify(trans,"translucent")
    if a!=b: raise ValueError("alpha layout changed")
    patched=bytearray(trans)
    for p in a: patched[p:p+4]=opaque[p:p+4]
    if bytes(patched)!=opaque: raise ValueError("PMX clones differ beyond their diffuse alpha")
    motion=make_vmd()
    if motion[30:50].rstrip(b"\0")!=LABEL.encode("ascii") or len(motion)!=407:
        raise ValueError("fixture animation contract")
    return {"opaque.pmx":opaque,"translucent.pmx":trans,"shared-loop.vmd":motion}

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output",type=Path,nargs="?")
    cli.add_argument("--self-test",action="store_true")
    args=cli.parse_args()
    payload=fixtures()
    if {k:sha256(v).hexdigest() for k,v in payload.items()}!=PINNED:
        raise ValueError('pinned fixture identity changed')
    if args.self_test:
        assert fixtures()==payload
        bad=bytearray(payload["translucent.pmx"])
        bad[-1]=5
        try: verify(bad,"translucent")
        except ValueError: pass
        else: raise AssertionError("failed to reject a corrupt tail")
    else:
        if args.output is None: cli.error("output required")
        args.output.mkdir(exist_ok=False)
        for name,data in payload.items():
            with (args.output/name).open("xb") as f: f.write(data)
    print(json.dumps({"vertices":4*COLS*ROWS,"materials":COLS*ROWS,
                      "triangles":2*COLS*ROWS,"sha256":{k:sha256(v).hexdigest() for k,v in payload.items()}},
                     sort_keys=True))

if __name__=="__main__": main()
