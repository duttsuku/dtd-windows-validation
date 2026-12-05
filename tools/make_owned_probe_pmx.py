"""Create one DTD-owned colored probe surface; never reads a model or an asset."""
import argparse
from pathlib import Path
import struct

def pack(pattern,*args):return struct.pack("<"+pattern,*args)
def text(s):
    b=s.encode("utf-16-le"); return pack("i",len(b))+b
def make():
    # UTF-16LE as required by the pinned MDS loader; four-byte indices.
    a=[b"PMX ",pack("fB",2.0,8),bytes((0,0,4,4,4,4,4,4))]
    a += [text(s) for s in ("DTD-owned smoke", "DTD-owned smoke", "DTD-owned smoke fixture", "DTD-owned smoke fixture")]
    a.append(pack("i",4))
    for x,y,u,v in ((-5,5,0,1),(5,5,1,1),(5,15,1,0),(-5,15,0,0)):
        a.append(pack("8fBif",x,y,0.,0.,0.,-1.,u,v,0,0,1.))
    a.extend([pack("i6i",6,0,2,1,0,3,2),pack("i",0),pack("i",1)])
    a.extend([text("Owned teal"),text("Owned teal"),
        pack("11fB",.05,.92,.54,1.,0.,0.,0.,1.,.02,.2,.1,1),
        pack("5fiiBBB",0.,0.,0.,1.,0.,-1,-1,0,1,0),text(""),pack("i",6)])
    a.extend([pack("i",1),text("Root"),text("Root"),
              pack("3fiiH3f",0.,0.,0.,-1,0,30,0.,1.,0.)])
    a.append(pack("4i",0,0,0,0))
    return b"".join(a)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("output",type=Path)
    a=p.parse_args()
    with a.output.open("xb") as f:f.write(make())
