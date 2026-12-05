"""Fully authored PMD 1.0 + canonical exact-name VMD 2.0 for held PMD fallback.
No external assets, no effect/physics dependencies, never invokes an editor.
"""
import argparse,hashlib,json,struct
from pathlib import Path

MODEL='DTD PMD Control'
COMMENT='DTD-owned PMD compatibility witness'
MOTION=(('Root',1,.125,0.,0),('Root',5,.625,-.25,0),
        ('Root',5,-.875,.375,1),('Root',9,1.25,.5,0))
MODEL_LEAF='owned-pmd-control.pmd'
VMD_LEAF='owned-pmd-control.vmd'
PINS={"owned-pmd-control.pmd":"8bd8e4826e82f01a5d2a4d5ef244cf1c2981864fbbe9e2604c25d70cf4676ac2","owned-pmd-control.vmd":"f13f04c3cba7f1efd2d2a316c064b10b5da2e8a65afa1ed083cd30882a5d0746"}
def p(fmt,*args):return struct.pack('<'+fmt,*args)
def sha(raw):return hashlib.sha256(raw).hexdigest()
def fixed(value,n):
    s=value.encode('ascii')
    if not 0<len(s)<n:raise ValueError('fixed zero-padded strings')
    return s.ljust(n,b'\0')

def pmd():
    b=bytearray(b'Pmd'+p('f',1.)+fixed(MODEL,20)+fixed(COMMENT,256))
    b+=p('I',3)
    # One triangle, both bones have referenced vertices; all bind indices valid.
    verts=((-1.,0.,0.,0.,0.,0),(1.,0.,0.,1.,0.,0),(0.,2.,0.,.5,1.,1))
    for x,y,z,u,v,bone in verts:
        b+=p('8fHHBB',x,y,z,0.,0.,-1.,u,v,bone,0,100,0)
    b+=p('I3H',3,0,2,1)
    b+=p('I',1)+p('11fBBI',.25,.75,.5,1.,8.,0.,0.,0.,.1,.1,.1,255,0,3)+bytes(20)
    b+=p('H',2)
    # Related/IK-parent index 0 for both (loader dereferences tailIdx even for non-IK).
    b+=fixed('Root',20)+p('hhBH3f',-1,1,1,0,0.,0.,0.)
    b+=fixed('Tip',20)+p('hhBH3f',0,-1,0,0,0.,1.,0.)
    b+=p('HHBB',0,0,0,1) # IK, morph, morph display, one bone display group
    b+=fixed('Motion',50)+p('IHB',1,1,1) # Tip row, groups on disk 1-based
    # Full optional English block for known popup and exact selected model.
    b+=p('B',1)+fixed(MODEL,20)+fixed(COMMENT,256)+fixed('Root',20)+fixed('Tip',20)+fixed('Motion',50)
    b+=b''.join(fixed(f'toon{i:02}.bmp',100) for i in range(1,11))
    b+=p('II',0,0) # no rigid bodies, no joints
    return bytes(b)

def vmd():
    b=bytearray(fixed('Vocaloid Motion Data 0002',30)+fixed(MODEL,20)+p('I',len(MOTION)))
    for n,f,x,y,disable in MOTION:
        cv=bytearray(bytes((20,)*8+(107,)*8)*4)
        if disable:cv[2:4]=p('H',3939)
        b+=fixed(n,15)+p('I7f',f,x,y,0.,0.,0.,0.,1.)+cv
    b+=p('5I',0,0,0,0,0) # morph, camera, light, shadow, display/IK counts
    return bytes(b)

class Parser:
    def __init__(self,raw):self.raw=raw;self.at=0
    def get(self,n):
        if n<0 or self.at+n>len(self.raw):raise ValueError('invalid bounded record')
        start=self.at;self.at+=n
        return self.raw[start:self.at]
    def u(self,fmt):
        k=struct.Struct('<'+fmt)
        return k.unpack(self.get(k.size))
    def s(self,k):
        raw=self.get(k)
        text,gap,tail=raw.partition(b'\0')
        if not gap or any(tail):raise ValueError('not canonical bounded ASCII')
        return text.decode('ascii')
    def end(self):
        if self.at!=len(self.raw):raise ValueError('noncanonical tail')

def need(ok,label):
    if not ok:raise ValueError(label)

def check_pmd(raw):
    q=Parser(raw)
    need(q.get(3)==b'Pmd' and q.u('f')==(1.,) and q.s(20)==MODEL and q.s(256)==COMMENT,'model/header')
    need(q.u('I')==(3,),'3 vertices')
    xyz=[];binds=[]
    for _ in range(3):
        x,y,z,nx,ny,nz,u,v,a,b,w,e=q.u('8fHHBB')
        need((nx,ny,nz)==(0.,0.,-1.) and 0<=u<=1 and 0<=v<=1 and
             a in (0,1) and b in (0,1) and (w,e)==(100,0),'vertex normals/weights')
        xyz.append((x,y,z));binds.append(a)
    a,b,c=xyz
    # Signed nondegenerate area and orientation, not just declared vertex count.
    cross=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    need(cross==4 and binds==[0,0,1] and q.u('I3H')==(3,0,2,1),'one correctly indexed triangle')
    need(q.u('I')==(1,),'one material')
    material=q.u('11fBBI')
    need(material[3]==1 and tuple(material[-3:])==(255,0,3) and not any(q.get(20)),'opaque texture-free material')
    need(q.u('H')==(2,),'2 bones')
    names=[];bones=[]
    for _ in range(2):
        names.append(q.s(20));bones.append(q.u('hhBH3f'))
    need(names==['Root','Tip'] and bones==[(-1,1,1,0,0.,0.,0.),(0,-1,0,0,0.,1.,0.)],'root and related-index safety')
    need(q.u('HHBB')==(0,0,0,1) and q.s(50)=='Motion' and q.u('IHB')==(1,1,1),'valid empty sections/display group')
    need(q.u('B')==(1,) and q.s(20)==MODEL and q.s(256)==COMMENT and
         [q.s(20),q.s(20),q.s(50)]==['Root','Tip','Motion'],'complete English section')
    need([q.s(100) for _ in range(10)]==[f'toon{i:02}.bmp' for i in range(1,11)] and q.u('II')==(0,0),'complete stock toon and physics sections')
    q.end()
    return {'magic':'Pmd','version':1,'viewport_dependencies':'stock device only; no textures requested',
            'vertices':3,'triangles':1,'bones':names,'comment':COMMENT,'rigids':0,'joints':0}

def check_vmd(raw):
    q=Parser(raw)
    need(q.s(30)=='Vocaloid Motion Data 0002' and q.s(20)==MODEL and q.u('I')==(4,),'exact model identity/record count')
    rows=[]
    for _ in range(4):
        n=q.s(15);f,x,y,z,*quat=q.u('I7f');cv=q.get(64)
        need(n=='Root' and z==0 and quat==[0.,0.,0.,1.] and cv[:2]==b'\x14\x14','valid movable Root and canonical finite pose')
        rows.append((n,f,x,y,int(cv[2:4]==b'\x63\x0f')))
    need(tuple(rows)==MOTION and q.at==498,'physical bone records and exact cursor')
    need(q.u('5I')==(0,0,0,0,0) and q.at==518,'complete later sections')
    q.end()
    logical={}
    for n,f,x,y,d in rows:logical[f+37]=(x,y,d)
    need(logical=={38:(.125,0.,0),42:(-.875,.375,1),46:(1.25,.5,0)},'independent duplicate-time winner')
    return {'declared_bone_records':4,'committed_expected_frames':logical,
            'frame_offset':37,'expected_offsets':(54,498,502,518,518)}

def build():
    pp,vv=pmd(),vmd()
    stat={'pmd':check_pmd(pp),'vmd':check_vmd(vv)}
    files={MODEL_LEAF:pp,VMD_LEAF:vv}
    hashes={n:sha(b) for n,b in files.items()}
    if PINS:need(PINS==hashes,'exact pins')
    return files,dict(stat,sha256=hashes,bytes={n:len(b) for n,b in files.items()},
                      scope='Owned PMD stock path compatibility. Trace runtime model marker and actual route; no renderer or general PMD claim.')

if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument('--out',type=Path)
    args=a.parse_args()
    files,m=build()
    if args.out:
        need(bool(PINS),'exact pins')
        args.out.mkdir()
        for leaf,b in files.items():(args.out/leaf).write_bytes(b)
        (args.out/'owned-pmd-control.json').write_text(json.dumps(m,indent=2)+'\n',encoding='utf-8')
    else:print(json.dumps(m,indent=2))
