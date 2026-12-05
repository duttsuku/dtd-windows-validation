"""Generate deterministic, bone-only DTD-owned VMD 0002 records; no PMX asset."""
import argparse, hashlib, json, struct
from pathlib import Path

def name(s,width):return s.encode('ascii').ljust(width,b'\0')
CURVES=bytes([20]*8+[107]*8)*4

def source(which):
    if which=='ascending-12000':
        # Start after the existing frame-zero baseline, and keep root motion
        # within +/-1.125 world units for a visible, safely bounded edit.
        return [(f,((f%289)-144)/128) for f in range(1,12001)]
    if which=='fallback-tiny':
        # A positive prefix, then out of order, then duplicate frame 8 with
        # a deliberately distinct value, then an ordinary new greater frame.
        return [(2,.125),(8,.25),(5,.5),(8,-.75),(11,.875)]
    raise ValueError(which)

def make(which):
    keys=source(which)
    b=bytearray(name('Vocaloid Motion Data 0002',30)+name('DTD CPU grid',20)+struct.pack('<I',len(keys)))
    for frame,x in keys:
        b+=name('Root',15)
        b+=struct.pack('<I7f',frame,x,0,0,0,0,0,1)
        b+=CURVES
    b+=bytes(20)
    return bytes(b)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path);folder=p.parse_args().output
    folder.mkdir(exist_ok=False)
    files={}
    for which in ('ascending-12000','fallback-tiny'):
        out=f'vmd-{which}.vmd';b=make(which)
        with (folder/out).open('xb') as f:f.write(b)
        keys=source(which)
        files[out]={'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'bone_keys':len(keys),
                     'first_frame':keys[0][0],'last_frame':keys[-1][0],'distinct_frames':len({k[0] for k in keys}),
                     'has_strict_ascending_order':all(a[0]<c[0] for a,c in zip(keys,keys[1:]))}
    with (folder/'vmd-fixture-manifest.json').open('x',encoding='ascii',newline='\n') as f:
        json.dump({'schema':1,'header_bytes':54,'bone_record_bytes':111,'tail_zero_counts_bytes':20,
                   'model':'DTD CPU grid','bone':'Root','files':files},f,sort_keys=True,indent=2)
        f.write('\n')
if __name__=='__main__':main()
