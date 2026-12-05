#!/usr/bin/env python3
"""One owned opaque green quad, no external assets. Generate exactly once."""
import argparse,pathlib,struct
def pack(f,*v):return struct.pack("<"+f,*v)
def text(s):
    b=s.encode("utf-16-le")
    return pack("i",len(b))+b
def generate():
    a=bytearray(b"PMX "+pack("fB",2.0,8)+bytes((0,0,4,4,4,4,4,4)))
    a+=b"".join(text(s) for s in ("DTD Fullscreen Green","DTD Fullscreen Green","Owned reset witness","Owned reset witness"))
    a+=pack("i",4)
    for x,y,u,v in ((-3,7,0,0),(3,7,1,0),(-3,13,0,1),(3,13,1,1)):
        a+=pack("8fBif",x,y,0,0,0,-1,u,v,0,0,1)
    a+=pack("i6iii",6,0,3,1,0,2,3,0,1)
    a+=text("Green")+text("Green")
    a+=pack("11fB",.04,.94,.14,1,0,0,0,1,.02,.20,.04,1)
    a+=pack("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)
    a+=text("")+pack("ii",6,1)+text("Root")+text("Root")
    a+=pack("3fiiH3f",0,0,0,-1,0,30,0,1,0)+pack("4i",0,0,0,0)
    return bytes(a)
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("fresh_dir",type=pathlib.Path)
    a=p.parse_args()
    with (a.fresh_dir/"dtd-fullscreen-green.pmx").open("xb") as f:f.write(generate())
