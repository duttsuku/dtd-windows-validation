#!/usr/bin/env python3
"""Standalone DTD late-admission moderate/disjoint/single PMX fixtures."""
import argparse, json, hashlib, struct, sys
from pathlib import Path
P=argparse.ArgumentParser()
P.add_argument("existing_owned_tools",type=Path)
P.add_argument("--output",type=Path)
a=P.parse_args()
sys.path.insert(0,str(a.existing_owned_tools))
import public_grid_90f69a4 as base
from verify_uv_fixture import inspect
N=16384
def recipe(k):
    if k=="moderate":
        # Fourteen overlapping neighborhoods UV1, twelve more UV2.
        ret=[]
        for j in range(14):
            row=[1024+(j*97+i*37)%2048 for i in range(768)]
            if j in (0,4,9):row[-1]=row[7]
            ret.append((1,row))
            if j<12:ret.append((2,[6144+(j*71+i*11)%1024 for i in range(512)]))
        return ret
    if k=="high-disjoint":
        return [(1,list(range(256+j*512,256+(j+1)*512))) for j in range(16)]+[(2,[0,2,3,3])]
    if k=="single":
        return [(1,[512+i for i in range(8191)]+[519]),(2,[1,3,5,7])]
    raise ValueError(k)
def uv(f,v):
    return struct.pack("<4f",-0.0 if v%2==0 else 0.0,(v%131)/128,-.25 if f==1 else .75,.125)
def model(records):
    source=base.make_pmx(128)
    off=17
    for _ in range(4):
        ln,=struct.unpack_from("<i",source,off)
        off+=4+ln
    assert source[10]==0 and struct.unpack_from("<i",source,off)==(N,) and source[-16:]==bytes(16)
    off+=4
    data=bytearray(source[:off]);data[10]=2
    for v in range(N):
        at=off+v*41
        data.extend(source[at:at+32]+uv(1,v)+uv(2,v)+source[at+32:at+41])
    data.extend(source[off+N*41:-16]+base.pack('i',len(records)))
    for j,(fam,rows) in enumerate(records):
        data.extend(base.text(f'LateUV{fam}Patch{j:02d}')*2+base.pack('BBi',4,3+fam,len(rows)))
        for v in rows:
            data.extend(base.pack('i4f',v,(1+j%3)/32,-(1+j%5)/64,0,0))
    data.extend(bytes(12))
    return data
def rows_and_admission(records,late):
    families={1:bytearray(),2:bytearray()}
    previous={1:[],2:[]}; prefix={1:0,2:0}; scratch={}
    paid=0; mask=0; boundaries={}
    for i,(f,rows) in enumerate(records):
        if late and f not in scratch and min(prefix[f],len(rows))>=128 and prefix[f]*len(rows)>=8*N:
            if paid+N*4<=16*1024*1024:
                table=[-1]*N
                for j,lst in previous[f]:
                    for v in lst:
                        if table[v]<0: table[v]=j
                scratch[f]=table; paid+=N*4; mask|=1<<(f-1)
                boundaries[f]=[i,prefix[f],len(families[f])//20]
        for v in rows:
            if f in scratch:
                t=scratch[f]
                if t[v]<0:t[v]=i
                keep=t[v]==i
            else:
                keep=all(v not in older for _,older in previous[f])
            if keep:families[f].extend(struct.pack("<i",v)+uv(f,v))
        previous[f].append((i,set(rows)))
        prefix[f]+=len(rows)
    return families,mask,boundaries
pins={
    "uv-late-high-disjoint.pmx":(1748605,"fa226545e4737fc9cc8387c105ac290600ea6fe60fc2c4a7f7e5c72d98ce16a5"),
    "uv-late-moderate.pmx":(1923235,"5a7b281d44f39db729fa3275dd2c73a2dc9afe3ee7b1f0ae6641eab34705013c"),
    "uv-late-single.pmx":(1747555,"2ffc87271c4f34be6a639352be00c97e41e5ac2682d074738a493b5e28006e51")
}
manifest={}
if a.output:a.output.mkdir(exist_ok=False)
for key,want in (("moderate",3),("high-disjoint",1),("single",0)):
    rec=recipe(key); data=model(rec); checked=inspect(data)
    old,_,_=rows_and_admission(rec,False)
    new,mask,at=rows_and_admission(rec,True)
    assert old==new and mask==want
    for f in (1,2):
        assert len(new[f])==20*checked["restore_counts"][f]
        assert hashlib.sha256(new[f]).hexdigest()==checked["defined_restore_sha256"][f]
    name=f'uv-late-{key}.pmx'
    assert (len(data),checked['pmx_sha256'])==pins[name]
    manifest[name]={**checked,"late_mask":mask,"seed_boundary_prefix_raw_restore":at}
    if a.output:(a.output/name).write_bytes(data)
motion=base.make_vmd()
assert hashlib.sha256(motion).hexdigest()=="da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d"
if a.output:(a.output/'shared-loop.vmd').write_bytes(motion)
print(json.dumps(manifest,indent=2,sort_keys=True))
