"""Owned, valid PMX 2.0/VMD 2.0 multi-section handoff fixture; no external assets."""
import argparse,hashlib,json,struct
from pathlib import Path

MODEL="DTD Sections"
PMX_LEAF="owned-sections.pmx"
VMD_LEAF="owned-sections.vmd"
BONES=(("Root",(0,0,0),-1),("Arm",(1,1,0),0),("Link",(-1,1,0),0),
       ("Tip",(-1,2,0),2),("Goal",(-.5,1.85,0),0))
MORPH="Lift"
TIMELINE=37
# All names fit before NUL; this is the all-packed positive, not a boundary decline.
BONE_ROWS=(('Root',1,.125,0),('Arm',6,.25,0),('Goal',3,-.125,0),
           ('Root',9,.75,1),('Arm',2,-.25,0),('Root',5,.5,0),
           ('Root',9,-.75,1),('Arm',11,1.125,1),('Goal',8,.375,0))
MORPH_ROWS=((1,.25),(8,.75),(4,.5),(8,.875))
DISPLAY_ROWS=((1,1,1),(5,1,0),(9,0,1),(12,1,1))
# Pin these after independent structure validation; generator never reads input files.
SHA_PINS=("a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411","d549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358")
def p(fmt,*v): return struct.pack('<'+fmt,*v)
def w(s):
    v=s.encode('utf-16-le');return p('i',len(v))+v
def c(s,n):
    v=s.encode('ascii')
    if len(v)>=n: raise ValueError('non-NUL-terminated fixed field')
    return v.ljust(n,b'\0')

def pmx():
    b=bytearray(b"PMX "+p('fB',2.,8)+bytes((0,0,4,4,4,4,4,4)))
    b+=w(MODEL)+w(MODEL)+w("DTD-owned geometry and handoff fixture")+w("DTD-owned diagnostic")
    # Two neutral quads (four triangles); Root, Arm and Tip each influence visible vertices.
    vertices=(((-1,1,0),0),((0,1,0),0),((0,3,0),1),((-1,3,0),1),
              ((-2,.8,0),2),((-1.2,.8,0),2),((-1.2,2.4,0),3),((-2,2.4,0),3))
    b+=p('i',len(vertices))
    for (x,y,z),idx in vertices:
        b+=p('8fBif',x,y,z,0,0,-1,float(x%1),float(y%1),0,idx,1)
    faces=(0,2,1,0,3,2,4,6,5,4,7,6)
    b+=p('i12iii',len(faces),*faces,0,1)
    b+=w('Tiles')+w('Tiles')
    b+=p("11fB",.2,.75,.25,1,0,0,0,1,.05,.2,.08,1)
    b+=p("5fiiBBB",0,0,0,1,0,-1,-1,0,1,0)
    b+=w("")+p('ii',len(faces),len(BONES))
    for n,(x,y,z),parent in BONES:
        flags=0x1e | (0x20 if n=='Goal' else 0)
        b+=w(n)+w(n)+p('3fiiH3f',x,y,z,parent,0,flags,0,1,0)
        if flags & 0x20:
            b+=p('iifi',3,5,.35,1)+p('iB',2,0)  # target Tip, one real Link, no angle limit
    b+=p('i',1)+w(MORPH)+w(MORPH)+p('BBi',4,1,2)
    b+=p('i3fi3f',2,0,.4,0,3,0,.25,0)  # two real vertex offsets
    b+=p('i',3)
    for name,english,special,kind,ids in (('Root','Root',1,0,(0,)),('Expression','Expression',1,1,(0,)),
                                         ('Motion','Motion',0,0,(1,2,3,4))):
        b+=w(name)+w(english)+p('Bi',special,len(ids))
        b+=b''.join(p('Bi',kind,i) for i in ids)
    b+=p('2i',0,0)  # no rigid bodies or joints
    return bytes(b)

def vmd():
    b=bytearray(c("Vocaloid Motion Data 0002",30)+c(MODEL,20)+p('I',len(BONE_ROWS)))
    for n,k,x,physics in BONE_ROWS:
        curve=bytearray(bytes((20,)*8+(107,)*8)*4)
        if physics:curve[2:4]=p('H',3939)
        b+=c(n,15)+p('I7f',k,x,0,0,0,0,0,1)+curve
    bone_end=len(b)
    b+=p('I',len(MORPH_ROWS))
    for k,v in MORPH_ROWS: b+=c(MORPH,15)+p('If',k,v)
    morph_end=len(b)
    b+=p('4I',0,0,0,len(DISPLAY_ROWS))  # no camera, light or shadow payload
    ik_begin=len(b)
    for k,vis,ik in DISPLAY_ROWS: b+=p('IBI',k,vis,1)+c('Goal',20)+p('B',ik)
    return bytes(b),dict(bone_begin=54,bone_end=bone_end,morph_end=morph_end,
                          display_begin=ik_begin,display_end=len(b))

class Reader:
    def __init__(self,raw):self.b=raw;self.i=0
    def take(self,n):
        if n<0 or self.i+n>len(self.b): raise ValueError('unexpected fixture length')
        data=self.b[self.i:self.i+n];self.i+=n;return data
    def u(self,fmt):return struct.unpack('<'+fmt,self.take(struct.calcsize('<'+fmt)))
    def text(self): return self.take(self.u('i')[0]).decode('utf-16-le')

def inspect_pmx(raw):
    r=Reader(raw)
    assert r.take(4)==b'PMX ' and r.u('fB')==(2.,8)
    assert r.take(8)==bytes((0,0,4,4,4,4,4,4))
    assert r.text()==r.text()==MODEL
    assert r.text()=="DTD-owned geometry and handoff fixture" and r.text()=="DTD-owned diagnostic"
    n,=r.u('i'); assert n==8
    assert [r.u('8fBif')[-2] for _ in range(n)]==[0,0,1,1,2,2,3,3]
    faces,=r.u('i')
    assert faces==12 and max(r.u('12i'))<n and r.u('ii')==(0,1)
    assert r.text()==r.text()=="Tiles"
    r.u('11fB');r.u('5fiiBBB');assert r.text()=="" and r.u('ii')==(faces,5)
    seen=[]
    for i in range(5):
        nm=r.text();assert r.text()==nm
        x,y,z,parent,layer,flags,*tail=r.u('3fiiH3f')
        assert parent==BONES[i][2] and (flags&0x1e)==0x1e
        if flags&0x20:
            target,passes,angle,links=r.u('iifi')
            assert (i,target,passes,links)==(4,3,5,1) and angle>0 and r.u('iB')==(2,0)
        seen.append(nm)
    assert tuple(seen)==tuple(b[0] for b in BONES)
    assert r.u('i')==(1,) and r.text()==r.text()==MORPH and r.u('BBi')==(4,1,2)
    assert r.u('i3f')[0]==2 and r.u('i3f')[0]==3
    assert r.u('i')==(3,)
    for x in range(3):
        r.text();r.text();sp,n=r.u('Bi')
        for _ in range(n):r.u('Bi')
    assert r.u('ii')==(0,0) and r.i==len(raw)

def inspect_vmd(raw):
    r=Reader(raw)
    assert r.take(30)==c('Vocaloid Motion Data 0002',30) and r.take(20)==c(MODEL,20)
    n,=r.u('I'); assert n==9;start=r.i
    bones=[]
    for _ in range(n):
        name=r.take(15).rstrip(b'\0').decode('ascii')
        k,x,*rest=r.u('I7f');cv=r.take(64)
        assert rest==[0,0,0,0,0,1]
        bones.append((name,k,x,int(cv[2:4]==p('H',3939))))
    assert tuple(bones)==BONE_ROWS;bone_end=r.i
    n,=r.u('I');morph=[]
    for _ in range(n):
        assert r.take(15)==c(MORPH,15);morph.append(r.u('If'))
    assert tuple(morph)==MORPH_ROWS;morph_end=r.i
    camera,light,shadow,n=r.u('4I'); assert (camera,light,shadow)==(0,0,0)
    ik_begin=r.i;display=[]
    for _ in range(n):
        k,vis,links=r.u('IBI');assert links==1 and r.take(20)==c('Goal',20)
        ik,=r.u('B');display.append((k,vis,ik))
    assert tuple(display)==DISPLAY_ROWS and r.i==len(raw)
    return dict(bone_begin=start,bone_end=bone_end,morph_end=morph_end,
                display_begin=ik_begin,display_end=r.i)

def expected():
    # Independent logical final values; physical slot allocation and other
    # bytes are compared A/B, not fabricated by this source-level oracle.
    return dict(frame=TIMELINE,bone={
      'Root':[[38,.125,0],[42,.5,0],[46,-.75,1]],
      'Arm':[[39,-.25,0],[43,.25,0],[48,1.125,1]],
      'Goal':[[40,-.125,0],[45,.375,0]],'Link':[],'Tip':[]},
      morph={'Lift':[[38,.25],[41,.5],[45,.875]]},
      display=[[38,1,1],[42,1,0],[46,0,1],[49,1,1]])

def get():
    a=pmx();b,off=vmd()
    inspect_pmx(a);assert inspect_vmd(b)==off
    actual=tuple(hashlib.sha256(x).hexdigest() for x in (a,b))
    assert actual==SHA_PINS,(actual,len(a),len(b),off)
    return a,b,dict(pmx=actual[0],vmd=actual[1],pmx_size=len(a),vmd_size=len(b),
                    count=len(BONE_ROWS),offsets=off,expected=expected())

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out',type=Path)
    args=ap.parse_args()
    a,b,m=get()
    if args.out:
        args.out.mkdir()
        (args.out/PMX_LEAF).write_bytes(a)
        (args.out/VMD_LEAF).write_bytes(b)
        (args.out/'expected.json').write_text(json.dumps(m,indent=2,sort_keys=True)+'\n',encoding='utf-8')
    else: print(json.dumps(m,sort_keys=True))
