"""Exact two-family owned fixtures for native UV tape; starts from pinned public grid."""
import argparse, hashlib, json, struct
from pathlib import Path
import public_grid_90f69a4 as base
from verify_uv_fixture import inspect

def recipe(name):
    first=[(4,[2,0,2]),(5,[2,2,0]),(4,[0,2,1,1]),(4,[1,0])]
    if name=='tiny':return first
    if name=='dense':
        return first+[(4,[(k*23+i*31)%4096+100 for k in range(4096)]) for i in range(32)]
    if name=='disjoint':
        return [(4,range(100+j*32,100+(j+1)*32)) for j in range(8)]+[(5,[42])]
    raise ValueError(name)

def build(name):
    template=base.make_pmx(127)
    off=17
    for _ in range(4):
        (n,)=struct.unpack_from('<i',template,off)
        if n<0:raise ValueError('template text')
        off+=n+4
    (nvert,)=struct.unpack_from('<i',template,off)
    if nvert!=16256 or template[10]!=0 or template[-16:]!=bytes(16):
        raise ValueError('template change')
    off+=4
    b=bytearray(template[:off]);b[10]=2
    for v in range(nvert):
        at=off+v*41
        b+=template[at:at+32]
        for fam in (1,2):
            b+=base.pack('4f',-0.0 if v%2==0 else +0.0,(v%131)*.0078125,-.25 if fam==1 else .75,.125)
        b+=template[at+32:at+41]
    b+=template[off+nvert*41:-16]
    morphs=recipe(name)
    b+=base.pack('i',len(morphs))
    for i,(typ,idx) in enumerate(morphs):
        b+=base.text(f'UVCase{i}')*2+base.pack('BBi',4,typ,len(idx))
        for v in idx:b+=base.pack('i4f',v,.125,-.25,0,0)
    b+=bytes(12)
    return bytes(b)

PINNED={
  'dense':(4194399,'7772fd1f9697e6f007d52c26e5b17d5182bf24f3840e113b3e77ce7c39cd972d'),
  'tiny':(1571511,'0773fa52679a4ad33e5fd3d30c38ab82c252f0cccf1c3c3994744761c0df2c5c'),
  'disjoint':(1576621,'f65251f0f03021d3d0ecfe09a7d62cfe6e723a5f2fd2d9e9b3fa5d1b01ee3dae'),
}
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('output',type=Path)
    target=p.parse_args().output
    target.mkdir(exist_ok=False)
    motion=base.make_vmd()
    if hashlib.sha256(motion).hexdigest()!='da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d':
        raise ValueError('pinned motion mismatch')
    (target/'shared-loop.vmd').write_bytes(motion)
    files={}
    for name,(size,digest) in PINNED.items():
        b=build(name)
        if len(b)!=size or (digest is not None and hashlib.sha256(b).hexdigest()!=digest):
            raise ValueError('pinned fixture mismatch')
        k='uv-'+name+'.pmx'
        files[k]=inspect(b)
        with (target/k).open('xb') as f:f.write(b)
    with (target/'fixture-manifest.json').open('x',encoding='ascii',newline='\n') as f:
        json.dump(dict(schema=1,files=files),f,indent=2,sort_keys=True)
        f.write('\n')
if __name__=='__main__':main()
