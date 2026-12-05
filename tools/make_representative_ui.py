"""Materialize the owned representative UI workload, from exact native seed A.
No PMM fabrication, no Windows app I/O, no user files. Previous make_sections.py
must be on the import path; it generates fixed owned PMX and native seed VMD.
"""
from pathlib import Path
import argparse, hashlib, json, struct
import make_sections as seed

PMX_SHA='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411'
SEED_VMD_SHA='d549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358'
VMD_SHA='dac9059affd2eea8f47a1fa3308adf015aec568193d798c0299a76e0b0a5abae'
OUT_MOTION='owned-representative-ui-motion.vmd'
MODEL='DTD Sections'
TRACKS=('Root','Arm','Goal')
LAST=7992
START=41
SEED_START=37
COUNTS=(24000,2400,240)
# Exact fixed user-visible points; raw frames (VMD import adds 41).
ROOT={(1,False):(.625,-.25,0.),(1,True):(1.75,.375,0.),(5,False):(-1.125,.5,0.),
      (6840,False):(1.375,.625,0.),(6842,False):(-.5,-.25,0.),(7992,False):(-1.5,.75,0.)}
LIFT={(4,False):.375,(4,True):.625,(6840,False):.5,(6840,True):.875,(6842,False):.125}
DISPLAY={1:(1,1),5:(1,0),6840:(1,0),6842:(0,1),6844:(1,1),7992:(1,1)}
QUATS=((0.,0.,0.,1.),(0.,0.,.25881904,.9659258),(0.,0.,-.25881904,.9659258),
       (0.,.38268343,0.,.9238795),(0.,-.38268343,0.,.9238795))
INVERSION_FRAMES=frozenset(200+577*i for i in range(12))
DUP_BONE=frozenset(1+331*i for i in range(24))
PFX=b'Vocaloid Motion Data 0002'.ljust(30,b'\0')+MODEL.encode('ascii').ljust(20,b'\0')

def p(fmt,*args):return struct.pack('<'+fmt,*args)
def sha(b):return hashlib.sha256(b).hexdigest()
def name(n,k):
    b=n.encode('ascii')
    if not 0<len(b)<k:raise ValueError('fixed bounded C string')
    return b.ljust(k,b'\0')
def uneven(n,must):
    frames={1+(i*(LAST-1))//(n-1) for i in range(n)}
    for f in sorted(must):
        if f not in frames:
            drop=min(frames-must,key=lambda x:(abs(f-x),x))
            frames.remove(drop);frames.add(f)
    assert len(frames)==n and set(must)<=frames
    return sorted(frames)

def bone(n,f,dup):
    idx=TRACKS.index(n)
    trans=(((f+idx*17)%49-24)/32+(.25 if dup else 0.),
           ((f*3+idx*31)%41-20)/64,((f+idx*8)%19-9)/64)
    q=QUATS[(f//31+idx)%len(QUATS)]
    if n=='Root' and (f,dup) in ROOT:
        trans=ROOT[f,dup];q=QUATS[0]
    curve=bytearray(bytes((20,)*8+(107,)*8)*4)
    if (f+idx*19)%113==0 or (n=='Root' and (f==1 and dup or f==6840)):
        curve[2:4]=p('H',3939)
    return name(n,15)+p('I7f',f,*trans,*q)+curve

def motion():
    buf=bytearray(PFX+p('I',COUNTS[0]))
    bone_frames=list(range(1,LAST+1))
    for f in INVERSION_FRAMES:
        assert not ({f,f+1}&DUP_BONE)
        bone_frames[f-1],bone_frames[f]=bone_frames[f],bone_frames[f-1]
    for f in bone_frames:
        for n in TRACKS:buf+=bone(n,f,False)
        if f in DUP_BONE:buf+=bone('Root',f,True)
    b=len(buf)
    buf+=p('I',COUNTS[1])
    for f in uneven(COUNTS[1]-2,{4,6840,6842}):
        v=LIFT.get((f,False),((f//11)%33)/32)
        buf+=name('Lift',15)+p('If',f,v)
        if f in (4,6840):buf+=name('Lift',15)+p('If',f,LIFT[f,True])
    m=len(buf)
    buf+=p('4I',0,0,0,COUNTS[2])
    d=len(buf)
    for f in uneven(COUNTS[2],set(DISPLAY)):
        v,i=DISPLAY.get(f,(0 if (f//509)%3==2 else 1,0 if (f//163)%5==3 else 1))
        buf+=p('IBI',f,v,1)+name('Goal',20)+p('B',i)
    return bytes(buf),(54,b,m,d,len(buf))

def validate(raw):
    """Wire oracle with independent fixed sizes, names, graph keys and hard centers."""
    if not isinstance(raw,bytes) or len(raw)>16*1024*1024 or raw[:50]!=PFX:
        raise ValueError('exact owned VMD2 and model')
    def require(x,message):
        if not x:raise ValueError(message)
    def u(fmt,off):return struct.unpack_from('<'+fmt,raw,off)
    (bone_n,)=u('I',50)
    require(bone_n==24000,'bone count')
    i=54;track_counts={};rows={};dup=0;inv=0;last=0;nonidentity=0;physics=0
    for _ in range(bone_n):
        n=raw[i:i+15]
        require(n in (b'Root'+bytes(11),b'Arm'+bytes(12),b'Goal'+bytes(11)),'canonical bone name')
        n=n.decode('ascii').rstrip('\0')
        f,x,y,z,qx,qy,qz,qw=u('I7f',i+15)
        phys=int(raw[i+49:i+51]==b'\x63\x0f')
        require(1<=f<=7992 and all(abs(x)<=4 for x in (x,y,z,qx,qy,qz,qw)) and
                abs(qx*qx+qy*qy+qz*qz+qw*qw-1.)<.00001,'bounded finite normalized pose')
        track_counts[n]=track_counts.get(n,0)+1
        inv+=int(f<last);last=f;nonidentity+=int((qx,qy,qz,qw)!=(0,0,0,1));physics+=phys
        k=(n,41+f)
        dup+=int(k in rows)
        rows[k]=(x,y,z,phys)
        i+=111
    be=i;(morph_n,)=u('I',i);i+=4
    require(morph_n==2400,'morph count')
    mr={};mdup=0
    for _ in range(morph_n):
        require(raw[i:i+15]==b'Lift'+bytes(11),'exact real morph')
        f,v=u('If',i+15);i+=23
        require(1<=f<=7992 and 0<=v<=1.,'finite bounded weight')
        mdup+=int(41+f in mr);mr[41+f]=v
    me=i;(cam,light,sh,disp_n)=u('4I',i);i+=16;di=i
    require((cam,light,sh,disp_n)==(0,0,0,240),'only complete model sections')
    disp={}
    for _ in range(disp_n):
        f,v,k=u('IBI',i);(ik,)=u('B',i+29)
        require(1<=f<=7992 and v in (0,1) and k==1 and ik in (0,1) and
                raw[i+9:i+29]==b'Goal'+bytes(16) and 41+f not in disp,'actual Goal IK and visibility')
        disp[41+f]=(v,ik);i+=30
    require((54,be,me,di,i)==(54,2664054,2719258,2719274,2726474) and i==len(raw),'exact wire and EOF')
    require(track_counts=={'Root':8016,'Arm':7992,'Goal':7992} and dup==24 and inv==12 and
            (len(rows),len(mr),len(disp),mdup)==(23976,2398,240,2) and nonidentity>10000 and physics>100,
            'real mixed stock workload')
    # No source generator constants for these direct readback expectations.
    require([rows['Root',k] for k in (42,46,6881,6883,8033)]==
            [(1.75,.375,0.,1),(-1.125,.5,0.,0),(1.375,.625,0.,1),(-.5,-.25,0.,0),(-1.5,.75,0.,0)],
            'nonvacuous early and late Root sentinels')
    require([mr[k] for k in (45,6881,6883)]==[.625,.875,.125] and
            [disp[k] for k in (42,46,6881,6883,6885,8033)]==[(1,1),(1,0),(1,0),(0,1),(1,1),(1,1)],
            'morph and IK nonvacuous early/late')
    return {'offsets':(54,be,me,di,i),'counts':(bone_n,morph_n,disp_n),
            'unique':(len(rows),len(mr),len(disp)),'duplicates':(dup,mdup,0),
            'bone_local_inversions':inv,'nonidentity_quaternions':nonidentity,'physics_disabled_wires':physics}

def build():
    pmx,old,known=seed.get()
    assert len(pmx)==1235 and len(old)==1285 and sha(pmx)==PMX_SHA and sha(old)==SEED_VMD_SHA
    assert known['expected']['bone']['Root']==[[38,.125,0],[42,.5,0],[46,-.75,1]]
    assert known['expected']['morph']['Lift']==[[38,.25],[41,.5],[45,.875]]
    assert known['expected']['display']==[[38,1,1],[42,1,0],[46,0,1],[49,1,1]]
    raw,positions=motion()
    out=validate(raw)
    assert positions==out['offsets'] and sha(raw)==VMD_SHA
    # Conservatively bound occupied slots with all seed rows distinct from the
    # new records, including head slots. Actual collision count reduces these.
    limits=(600000,20000,1000)
    upper=tuple(a+b+c for a,b,c in zip(out['unique'],(8,3,4),(5,1,1)))
    assert all(n<c for n,c in zip(upper,limits))
    report=dict(owned_pmx={'leaf':seed.PMX_LEAF,'sha256':PMX_SHA,'bytes':len(pmx),'model':MODEL,'bones':5},
           native_seed_vmd={'leaf':seed.VMD_LEAF,'sha256':SEED_VMD_SHA,'bytes':len(old),'frame':37},
           timed_vmd={'leaf':OUT_MOTION,'sha256':sha(raw),'bytes':len(raw),'import_start':41,'max_absolute':8033},
           x64_capacity=list(limits),head_and_seed_occupancy_upper=list(upper),wire=out,
           scope='Exact A-derived native PMM only; create through ordinary PMM Save As. No supplied PMM bytes.',
           oracle={'root_x':{'seed':{42:.5,46:-.75},'after':{42:1.75,46:-1.125,6881:1.375,6883:-.5,8033:-1.5}},
             'root_y_after':{42:.375,46:.5,6881:.625,6883:-.25,8033:.75},
             'lift':{'seed':{45:.875},'after':{45:.625,6881:.875,6883:.125}},
             'visibility_goal_ik':{'seed':{42:[1,0],46:[0,1]},
               'after':{42:[1,1],46:[1,0],6881:[1,0],6883:[0,1],6885:[1,1],8033:[1,1]}},
             'undo':'BoneKeys does not roll back morph/display. Timed exact action checks Undo frame/history, then immediate Redo. A separate untimed replay can seek 42 after Undo and check seeded Root X .5.',
             'redo':'Immediately redo at the action-restored frame before extra check seeks for the exact code-path case. Recheck Root 42 and early/late later sections.'})
    return {seed.PMX_LEAF:pmx,seed.VMD_LEAF:old,OUT_MOTION:raw},report

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out',type=Path)
    args=ap.parse_args()
    files,manifest=build()
    report=json.dumps(manifest,sort_keys=True,indent=2)+'\n'
    if args.out:
        assert VMD_SHA
        args.out.mkdir()
        for n,b in files.items():(args.out/n).write_bytes(b)
        (args.out/'representative-ui.json').write_text(report,encoding='utf-8')
    else:
        print(report,end='')
