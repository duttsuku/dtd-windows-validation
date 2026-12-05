"""Held 18k VMD fixture, derived only from the byte-pinned authored 24k fixture."""
import hashlib, math, struct, sys
from pathlib import Path
import make_representative_ui as prior
OLD='dac9059affd2eea8f47a1fa3308adf015aec568193d798c0299a76e0b0a5abae'
NEW='734e5c865f782b29fd0c0ec09136cfbd64fcd95223d7d910c714a7317457af61'
GRAPH='b0abd4f9f93816358e08b36ca0df2839dd4af4e73166adb77e8d79c22e17865d'
N=5992
STEP=1597
REQUIRED={1,5,6840,6842,7992}
NAMES=(b'Root'.ljust(15,b'\0'),b'Arm'.ljust(15,b'\0'),b'Goal'.ljust(15,b'\0'))
LEAF='owned-diverse-18k-motion.vmd'
def sha(data): return hashlib.sha256(data).hexdigest()
def u(data,off): return struct.unpack_from('<I',data,off)[0]
def packed(n): return struct.pack('<I',n)
def need(cond,msg):
    if not cond: raise ValueError(msg)
def derive(old):
    need(sha(old)==OLD and u(old,50)==24000,'base pin')
    groups={}
    for i in range(54,54+24000*111,111):
        row=old[i:i+111]; groups.setdefault(u(row,15),[]).append(row)
    required=REQUIRED|{f for f,rows in groups.items() if len(rows)==4}
    need(len(groups)==7992 and len(required)<=N and math.gcd(STEP,N)==1,'base graph')
    # Sampling does not depend on hash table iteration or random-library implementations.
    other=sorted(groups.keys()-required)
    selected=sorted(required|{other[(i*len(other))//(N-len(required))] for i in range(N-len(required))})
    need(len(selected)==N,'selection size')
    perm=[selected[(123+STEP*i)%N] for i in range(N)]
    return old[:50]+packed(18000)+b''.join(r for f in perm for r in groups[f])+old[2664054:]
def decode(raw):
    need(raw[:50]==(b'Vocaloid Motion Data 0002'.ljust(30,b'\0')+b'DTD Sections'.ljust(20,b'\0')) and u(raw,50)==18000,'header')
    i=54; previous=None; inversions=0; names={n:0 for n in NAMES}; duplicates=0; nonidentity=0; disabled=0; keys={}
    for _ in range(18000):
        row=raw[i:i+111]; need(len(row)==111,'short bone')
        n=row[:15]; f=u(row,15); vals=struct.unpack_from('<7f',row,19); quat=vals[3:]
        need(n in names and 1<=f<=7992 and all(math.isfinite(x) and abs(x)<=4 for x in vals) and abs(sum(x*x for x in quat)-1)<1e-5,'bone record')
        names[n]+=1; inversions+=int(previous is not None and f<previous); previous=f
        k=n+packed(f+41); duplicates+=int(k in keys); keys[k]=row[19:]
        nonidentity+=int(quat!=(0,0,0,1)); disabled+=int(row[49:51]==b'\x63\x0f')
        i+=111
    need(i==1998054 and list(names.values())==[6016,5992,5992] and duplicates==24 and len(keys)==17976 and nonidentity>10000 and disabled>100,'counts/shape')
    expect=[(1.75,.375,0.,1),(-1.125,.5,0.,0),(1.375,.625,0.,1),(-.5,-.25,0.,0),(-1.5,.75,0.,0)]
    observed=[]
    for f in (42,46,6881,6883,8033):
        v=keys[NAMES[0]+packed(f)]
        observed.append((*struct.unpack_from('<3f',v),int(v[30:32]==b'\x63\x0f')))
    need(observed==expect,'Root winners / collision / late controls')
    need(u(raw,i)==2400,'morph count'); i+=4; morph={}; mdup=0
    for _ in range(2400):
        row=raw[i:i+23]; f=u(row,15); w=struct.unpack_from('<f',row,19)[0]
        need(row[:15]==b'Lift'.ljust(15,b'\0') and 1<=f<=7992 and 0<=w<=1,'morph record')
        mdup+=int(f+41 in morph); morph[f+41]=row[19:23]; i+=23
    need(i==2053258 and mdup==2 and len(morph)==2398 and [morph[x] for x in (45,6881,6883)]==[struct.pack('<f',x) for x in (.625,.875,.125)],'morph winners')
    need(struct.unpack_from('<4I',raw,i)==(0,0,0,240),'model tail'); i+=16; display={}
    for _ in range(240):
        f,v,k=struct.unpack_from('<IBI',raw,i); ik=raw[i+29]
        need(k==1 and raw[i+9:i+29]==b'Goal'.ljust(20,b'\0') and 1<=f<=7992 and v in (0,1) and ik in (0,1) and f+41 not in display,'display/IK')
        display[f+41]=(v,ik); i+=30
    need(i==len(raw)==2060474 and [display[f] for f in (42,46,6881,6883,6885,8033)]==[(1,1),(1,0),(1,0),(0,1),(1,1),(1,1)],'display / exact EOF')
    key_stream=b'B'+b''.join(k+keys[k] for k in sorted(keys))+b'M'+b''.join(packed(k)+morph[k] for k in sorted(morph))+b'I'+b''.join(packed(k)+bytes(display[k]) for k in sorted(display))
    return sha(key_stream),inversions,nonidentity,disabled
def build():
    files,_=prior.build()
    raw=derive(files.pop(prior.OUT_MOTION))
    graph,inversions,rot,disabled=decode(raw)
    need(sha(raw)==NEW and graph==GRAPH and (inversions,rot,disabled)==(1596,14414,154),'new pin')
    files[LEAF]=raw
    return files

if __name__=='__main__':
    import argparse
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, required=True)
    args=ap.parse_args()
    files=build()
    args.out.mkdir()
    for n,b in files.items():
        with (args.out/n).open('xb') as f: f.write(b)
