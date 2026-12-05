"""Owned PMX/VMD and strict orthogonal-load controls. No third-party assets."""
from dataclasses import dataclass, replace
from hashlib import sha256
from pathlib import Path
import argparse
import json
import struct

BASE_COUNT=32768
VERTEX_COUNT=49152
GRID=64
MATERIAL_COUNT=16
TRIANGLE_COPIES=4
BASE_NAME="DTD CPU grid"
COMMENT="DTD-owned CPU fixture"
MODELS={"A":"geo-base.pmx","V":"geo-vertices.pmx","T":"geo-triangles.pmx","M":"geo-materials.pmx"}
CORE_ORDER=("A","V","A","M","A")
EXTENDED_ORDER=("A","V","A","T","A","M","A")
TRIANGLES_ORDER=("A","T","A")

def pack(fmt,*args):
    return struct.pack("<"+fmt,*args)

def text(s):
    b=s.encode("utf-16-le")
    return pack("i",len(b))+b

def vertex(x,y):
    u,v=x/(GRID-1),y/(GRID-1)
    return pack("8fBif",-5+10*u,5+10*v,0,0,0,-1,u,v,0,0,1)

def motion():
    b=bytearray(b"Vocaloid Motion Data 0002".ljust(30,b"\0"))
    b+=BASE_NAME.encode().ljust(20,b"\0")+pack("I",3)
    interp=bytes([20]*8+[107]*8)*4
    for frame,x in [(0,0),(450,1),(900,2)]:
        b+=b"Root".ljust(15,b"\0")+pack("I7f",frame,x,0,0,0,0,0,1)+interp
    return bytes(b)+pack("5I",0,0,0,0,0)

def slices(total,count):
    q,r=divmod(total,count)
    return tuple(3*(q+(i<r)) for i in range(count))

def pmx(variant):
    if variant not in MODELS:
        raise ValueError("unknown fixture variant")
    n=VERTEX_COUNT if variant=="V" else BASE_COUNT
    vn=tuple(vertex(x,y) for y in range(GRID) for x in range(GRID))
    rawverts=(b"".join(vn)*(n//len(vn)+1))[:n*len(vn[0])]
    faces=[]
    for y in range(GRID-1):
        for x in range(GRID-1):
            a=y*GRID+x
            faces.extend(((a,a+GRID+1,a+1),(a,a+GRID,a+GRID+1)))
    if variant=="T":
        # Exact geometry/vertex IDs/order within each repetition. Extra
        # triangles are nondegenerate submitted duplicates, not extra unique
        # visible surface. This can change depth/cache/overdraw workload.
        faces*=TRIANGLE_COPIES
    lens=slices(len(faces),MATERIAL_COUNT if variant=="M" else 1)
    b=bytearray(b"PMX "+pack("fB",2.0,8)+bytes((0,0,4,4,4,4,4,4)))
    b+=b"".join(map(text,(BASE_NAME,BASE_NAME,COMMENT,COMMENT)))
    b+=pack("i",n)+rawverts+pack("i",len(faces)*3)
    b+=b"".join(pack("3i",*f) for f in faces)
    b+=pack("ii",0,len(lens))
    for length in lens:
        # Same visual/material constants in each subset; no shadow/edge bits.
        b+=text("Grid")*2
        b+=pack("11fB",.05,.92,.54,1,0,0,0,1,.02,.2,.1,1)
        b+=pack("5fiiBBB",0,0,0,0,0,-1,-1,0,1,0)
        b+=text("")+pack("i",length)
    b+=pack("i",1)+text("Root")*2+pack("3fiiH3f",0,0,0,-1,0,30,0,1,0)
    b+=pack("4i",0,0,0,0)
    return bytes(b)

def need(ok,msg):
    if not ok:
        raise ValueError(msg)

class Reader:
    def __init__(self,data):
        self.p=0; self.d=data
    def take(self,k):
        need(type(k) is int and 0<=k<=len(self.d)-self.p,"truncated or invalid length")
        r=self.d[self.p:self.p+k];self.p+=k;return r
    def tup(self,fmt):
        return struct.unpack("<"+fmt,self.take(struct.calcsize("<"+fmt)))
    def i(self):
        return self.tup("i")[0]
    def word(self):
        size=self.i()
        need(0<=size<=160 and size%2==0,"invalid UTF16 field length")
        return self.take(size).decode("utf-16-le")

@dataclass(frozen=True)
class Mesh:
    vertices: int
    triangles: tuple
    subsets: tuple
    vertex_bytes: bytes
    material_bytes: bytes

def inspect(data):
    # Independent reader validates this exact class of fixture; not a
    # general purpose PMX reader or a substitute for the native loader.
    r=Reader(data)
    need(r.take(17)==b"PMX "+pack("fB",2.0,8)+bytes((0,0,4,4,4,4,4,4)),"PMX header")
    need(tuple(r.word() for _ in range(4))==(BASE_NAME,BASE_NAME,COMMENT,COMMENT),"model identity")
    nv=r.i()
    need(nv in (BASE_COUNT,VERTEX_COUNT),"vertex total")
    stride=struct.calcsize("<8fBif")
    raw=r.take(nv*stride)
    nf=r.i()
    need(0<nf<=GRID*GRID*6*TRIANGLE_COPIES and nf%3==0,"index total")
    faces=tuple(r.tup("3i") for _ in range(nf//3))
    for a,b,c in faces:
        need(len({a,b,c})==3 and min(a,b,c)>=0 and max(a,b,c)<GRID*GRID,"bad referenced vertex")
        ax,ay=a%GRID,a//GRID; bx,by=b%GRID,b//GRID; cx,cy=c%GRID,c//GRID
        need((bx-ax)*(cy-ay)-(by-ay)*(cx-ax)==-1,"wrong winding or degenerate triangles")
    need(r.i()==0,"texture references not permitted")
    nm=r.i()
    need(nm in (1,MATERIAL_COUNT),"unexpected material count")
    parts=[]; constants=[]
    for _ in range(nm):
        need(r.word()==r.word()=="Grid","material identity")
        constants.append(r.take(struct.calcsize("<11fB5fiiBBB")))
        need(r.word()=="","material note")
        cnt=r.i()
        need(cnt>0 and cnt%3==0,"empty or broken subset")
        parts.append(cnt)
    expected=pack("11fB5fiiBBB",.05,.92,.54,1,0,0,0,1,.02,.2,.1,1,
                  0,0,0,0,0,-1,-1,0,1,0)
    need(all(q==expected for q in constants) and sum(parts)==nf,"material is not identical controlled opaque stream")
    need(r.i()==1 and r.word()==r.word()=="Root","expected one animated owned root")
    need(r.take(struct.calcsize("<3fiiH3f"))==pack("3fiiH3f",0,0,0,-1,0,30,0,1,0),"root pose")
    need(r.take(16)==bytes(16) and r.p==len(r.d),"unknown scene tail")
    return Mesh(nv,faces,tuple(parts),raw,expected)

def check_family(models):
    a,v,t,m=(models[k] for k in ("A","V","T","M"))
    need((a.vertices,v.vertices,t.vertices,m.vertices)==(BASE_COUNT,VERTEX_COUNT,BASE_COUNT,BASE_COUNT),"vertex contrast")
    need((len(a.subsets),len(v.subsets),len(t.subsets),len(m.subsets))==(1,1,1,MATERIAL_COUNT),"material contrast")
    need(a.triangles==v.triangles==m.triangles and t.triangles==a.triangles*TRIANGLE_COPIES,"triangle contrast")
    need(a.vertex_bytes==t.vertex_bytes==m.vertex_bytes and v.vertex_bytes.startswith(a.vertex_bytes),"vertex content changed")
    ng=GRID*GRID*struct.calcsize("<8fBif")
    need(v.vertex_bytes==(v.vertex_bytes[:ng]*(v.vertices//(GRID*GRID))),"padded vertices unexpectedly changed bounding space")
    need(a.material_bytes==v.material_bytes==t.material_bytes==m.material_bytes,"visual materials changed")
    need(sum(a.subsets)==sum(m.subsets) and a.subsets==v.subsets,"subset ordering changed")
    refs=lambda mesh: len({i for face in mesh.triangles for i in face})
    need(all(refs(x)==GRID*GRID for x in (a,v,t,m)),"unique indexed vertices drifted")

def build(out, include_triangles=False, triangles_only=False, break_index_repeat=False):
    include_triangles=include_triangles or triangles_only
    out.mkdir(exist_ok=False)
    assets={k:pmx(k) for k in MODELS}
    models={k:inspect(v) for k,v in assets.items()}
    check_family(models)
    if break_index_repeat:
        need(triangles_only,"negative only uses the focused triangle fixture")
        src=assets["T"]
        start=17+sum(len(text(s)) for s in (BASE_NAME,BASE_NAME,COMMENT,COMMENT))+4+BASE_COUNT*len(vertex(0,0))+4
        offset=start+(len(models["T"].triangles)-1)*12
        a,b,c=struct.unpack_from("<3i",src,offset)
        need((a,b,c)==models["T"].triangles[-1] and len({a,b,c})==3,"bad exact negative fixture origin")
        # A cyclic rotation keeps the same positions and winding but breaks byte repetition.
        dst=src[:offset]+pack("3i",b,c,a)+src[offset+12:]
        neg=inspect(dst)
        need((neg.vertices,neg.subsets)==(models["T"].vertices,models["T"].subsets) and neg.triangles[-1]==(b,c,a) and
             neg.triangles[:-1]==models["T"].triangles[:-1],"negative variant changed other topology or layout")
        assets["T"]=dst
        models["T"]=neg
    clip=motion()
    (out/"shared-loop.vmd").write_bytes(clip)
    for k,b in assets.items():
        (out/MODELS[k]).write_bytes(b)
    result={"schema":"dtd_geometry_fixture_v1","order":TRIANGLES_ORDER if triangles_only else (EXTENDED_ORDER if include_triangles else CORE_ORDER),"motion":"shared-loop.vmd",
            "vmd":sha256(clip).hexdigest(),"expected_worker_limit_design":4,
            "negative_repeat_guard":"same_winding_last_triangle_rotation" if break_index_repeat else None,
            "cases":{k:{"name":MODELS[k],"sha256":sha256(assets[k]).hexdigest(),
                        "vertices":x.vertices,"triangles":len(x.triangles),"unique_references":GRID*GRID,
                        "materials":len(x.subsets),"nonempty_subsets":len(x.subsets)}
                     for k,x in models.items()}}
    (out/"geometry.json").write_text(json.dumps(result,indent=2)+"\n",encoding="utf-8")
    return result

def main():
    p=argparse.ArgumentParser()
    p.add_argument("out",type=Path)
    p.add_argument("--include-triangles",action="store_true")
    p.add_argument("--triangles-only",action="store_true")
    p.add_argument("--break-index-repeat",action="store_true")
    a=p.parse_args()
    print(json.dumps(build(a.out,a.include_triangles,a.triangles_only,a.break_index_repeat)))
if __name__=="__main__": main()
