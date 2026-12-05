"""Private, synthetic, valid VMD2 corpus for default-off snapshot admission.
Dependency: previous, SHA-pinned owned make_sections.py. No external/model assets.
No writes unless given a new --out directory; no application launching.
"""
import argparse, hashlib, json, struct
from pathlib import Path
import make_sections as base

P='長名骨格検証用' # CP932 14 bytes + NUL on wire
Q=P+'X'          # CP932 15 non-NUL bytes; valid width, stock-only target
BASE_PMX_SHA='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411'
BONES_A=(('Root',1,.125,0),(P,6,.25,0),('Goal',3,-.125,0),('Root',9,.75,1),
         (P,2,-.25,0),('Root',5,.5,0),('Root',9,-.75,1),(P,11,1.125,1),('Goal',8,.375,0))
BONES_B=((P,2,1.25,1),('Root',5,-.125,0),('Goal',4,.5,0),('Root',1,.125,1),
         (P,6,-.25,0),('Root',5,1.5,1),('Goal',8,.625,0),(P,11,.5,0),('Root',9,-1.,0))
MORPHS_A=((1,.25),(8,.75),(4,.5),(8,.875))
MORPHS_B=((1,.375),(8,.75),(4,.25),(4,1.))
DISPLAY_A=((1,1,1),(5,1,0),(9,0,1),(12,1,1))
DISPLAY_B=((1,1,0),(5,0,1),(9,1,0),(12,1,1))
HDR=b'Vocaloid Motion Data 0002'
CAM='カメラ・照明'
MAX_FMT=lambda f,*v:struct.pack('<'+f,*v)
def sha(b): return hashlib.sha256(b).hexdigest()
def field(name,n,full=False):
    b=name.encode('cp932')
    if not b or len(b)>n or len(b)==n and not full:raise ValueError('fixed field')
    return b.ljust(n,b'\0')

def model():
    raw=base.pmx()
    base.inspect_pmx(raw)
    assert sha(raw)==BASE_PMX_SHA and len(field(P,15))==len(field(Q,15,True))==15
    def pair(n): return base.w(n)*2
    # Rename the existing movable Arm to the 14-byte case. Append an
    # independent movable Q (not an IK target/link); do not renumber the
    # original bones, geometry, references, or one actual Goal solver.
    assert raw.count(pair('Arm'))==1
    raw=raw.replace(pair('Arm'),pair(P))
    start=MAX_FMT('ii',12,5)+pair('Root')
    end=MAX_FMT('i',1)+pair('Lift')
    new=pair(Q)+MAX_FMT('3fiiH3f',.25,1.25,0.,0,0,0x1e,0.,1.,0.)
    assert raw.count(start)==raw.count(end)==1
    raw=raw.replace(start,MAX_FMT('ii',12,6)+pair('Root')).replace(end,new+end)
    # Append to the existing Motion display still without changing old slots.
    panel=pair('Motion')+MAX_FMT('Bi',0,4)+b''.join(MAX_FMT('Bi',0,i) for i in (1,2,3,4))
    panel2=pair('Motion')+MAX_FMT('Bi',0,5)+b''.join(MAX_FMT('Bi',0,i) for i in (1,2,3,4,5))
    assert raw.count(panel)==1
    raw=raw.replace(panel,panel2)
    assert sha(raw.replace(panel2,panel).replace(new+end,end).replace(
      MAX_FMT('ii',12,6)+pair('Root'),start).replace(pair(P),pair('Arm')))==BASE_PMX_SHA
    assert field(P,15)[14]==0 and 0 not in field(Q,15,True)
    return raw

def wire(bones,morphs,display,camera=False):
    out=bytearray(HDR.ljust(30,b'\0')+field(CAM if camera else base.MODEL,20)+MAX_FMT('I',len(bones)))
    for n,fr,x,physics in bones:
        curve=bytearray(bytes((20,)*8+(107,)*8)*4)
        if physics:curve[2:4]=MAX_FMT('H',3939)
        out+=field(n,15,True)+MAX_FMT('I7f',fr,x,0,0,0,0,0,1)+curve
    bone_end=len(out)
    out+=MAX_FMT('I',len(morphs))
    for fr,weight in morphs: out+=field('Lift',15)+MAX_FMT('If',fr,weight)
    morph_end=len(out)
    out+=MAX_FMT('I',int(camera))
    if camera:
        # VMD2 camera: 1 x 61 bytes, nonzero position/distance, finite FOV, perspective.
        out+=MAX_FMT('If6f',6,-9.,.5,1.5,0,0,0,0)+bytes((20,107,20,107))*6+MAX_FMT('IB',45,0)
    out+=MAX_FMT('III',0,0,len(display))
    display_begin=len(out)
    for fr,vis,ik in display:
        out+=MAX_FMT('IBI',fr,vis,1)+field('Goal',20)+bytes((ik,))
    return bytes(out),(54,bone_end,morph_end,display_begin,len(out))

def inspect(raw):
    # Independently read count/strides/length and decode actual wire values;
    # do not assume generated section offsets or split full15 on absent delimiter.
    r=base.Reader(raw)
    assert r.take(30)==HDR.ljust(30,b'\0')
    name=r.take(20).split(b'\0',1)[0].decode('cp932')
    bones=[];widths=[]
    for _ in range(r.u('I')[0]):
        n=r.take(15)
        widths.append(n.find(b'\0') if b'\0' in n else 15)
        f,x,*rest=r.u('I7f');cv=r.take(64)
        assert rest==[0,0,0,0,0,1]
        bones.append((n.split(b'\0',1)[0].decode('cp932'),f,x,int(cv[2:4]==b'\x63\x0f')))
    be=r.i;m=[]
    for _ in range(r.u('I')[0]):
        assert r.take(15)==field('Lift',15);m.append(r.u('If'))
    me=r.i;cams=r.u('I')[0]
    camera=[r.take(61) for _ in range(cams)]
    assert r.u('II')==(0,0)
    count=r.u('I')[0];di=r.i;d=[]
    for _ in range(count):
        t,v,j=r.u('IBI');assert j==1 and r.take(20)==field('Goal',20)
        d.append((t,v,r.u('B')[0]))
    assert r.i==len(raw)
    return dict(name=name,bones=bones,raw_name_widths=widths,morph=m,display=d,
                offsets=(54,be,me,di,r.i),camera_count=cams,
                camera_sample=None if not cams else struct.unpack_from('<If',camera[0]))

def fold(imports):
    # Logical registered keys, not physical graph/Undo bytes or evaluated poses.
    # Like ordinary import: ordered same-target+absolute-frame last wins.
    bone={};morph={};show={}
    for frame,rows in imports:
        for n,f,x,phys in rows['bones']:bone[(n,frame+f)]=(x,phys)
        for f,v in rows['morph']:morph[frame+f]=v
        for f,v,k in rows['display']:show[frame+f]=(v,k)
    return {'bone':[[n,f,x,p] for (n,f),(x,p) in sorted(bone.items())],
            'morph':[[f,v] for f,v in sorted(morph.items())],
            'display':[[f,v,k] for f,(v,k) in sorted(show.items())]}

def fixtures():
    full=list(BONES_A)
    full[7]=(Q,*full[7][1:]) # deliberate late refusal: seven admissible before, one after
    records={
      'canonical-a':(BONES_A,MORPHS_A,DISPLAY_A,False,'whole_snapshot',37),
      'canonical-b':(BONES_B,MORPHS_B,DISPLAY_B,False,'whole_snapshot',41),
      'late-full15':(tuple(full),MORPHS_A,DISPLAY_A,False,'whole_legacy_full15',37),
      'zero-bone':((),MORPHS_B,DISPLAY_B,False,'whole_legacy_zero_bone',41),
      'camera':((),(),(),True,'stock_camera_route',None),
    }
    pmx=model()
    files={'owned-admission.pmx':pmx}
    matrix={'pmx':sha(pmx),'fixtures':{}}
    parsed={}
    for name,(bones,morphs,disp,cam,want,frame) in records.items():
        blob,offsets=wire(bones,morphs,disp,cam)
        got=inspect(blob)
        assert got['name']==(CAM if cam else base.MODEL)
        assert (got['bones'],got['morph'],got['display'])==(list(bones),list(morphs),list(disp))
        assert got['offsets']==offsets and got['camera_count']==int(cam)
        assert got['camera_sample']==((6,-9.) if cam else None)
        files[name+'.vmd']=blob
        parsed[name]=got
        matrix['fixtures'][name]=dict(sha=sha(blob),bytes=len(blob),offsets=offsets,bone_records=len(bones),
                    expected_verified_opt_in=want,scope_frame=frame,
                    name_widths=got['raw_name_widths'],expected_logical=None if cam else fold([(frame,got)]))
    a,b,c=(matrix['fixtures'][x] for x in ('canonical-a','canonical-b','late-full15'))
    assert a['bytes']==b['bytes']==c['bytes']==1285 and a['offsets']==b['offsets']==c['offsets']==(54,1053,1149,1165,1285)
    assert len({a['sha'],b['sha'],c['sha']})==3
    assert 14 in a['name_widths'] and 14 in c['name_widths'] and c['name_widths'][7]==15 and c['name_widths'].count(15)==1
    assert matrix['fixtures']['zero-bone']['offsets']==(54,54,150,166,286)
    assert matrix['fixtures']['camera']['offsets']==(54,54,58,135,135)
    staged=fold([(37,parsed['canonical-a']),(41,parsed['canonical-b'])])
    # Literal independent checks: cross-motion collision, same-motion last-wins,
    # later stages overwrite, bound full15 target distinct from 14-byte prefix.
    assert ['Root',42,.125,1] in staged['bone']
    assert ['Root',46,1.5,1] in staged['bone']
    assert [45,1.] in staged['morph'] and [46,0,1] in staged['display']
    assert [Q,48,1.125,1] in c['expected_logical']['bone']
    assert [P,48,1.125,1] not in c['expected_logical']['bone']
    matrix['same_editor_two_motions_expected']=staged
    return files,matrix

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out',type=Path)
    args=ap.parse_args()
    files,manifest=fixtures()
    report=json.dumps(manifest,indent=2,sort_keys=True,ensure_ascii=False)+'\n'
    if args.out:
        args.out.mkdir()
        for n,blob in files.items():(args.out/n).write_bytes(blob)
        (args.out/'corpus.json').write_text(report,encoding='utf-8')
    else:print(report,end='')
