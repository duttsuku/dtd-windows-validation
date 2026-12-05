"""Create authored VMD 0002 camera-only dense registration scouts."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct

COUNT=(2000,4000,8000)
PINNED = {
    "camera-2000-asc.vmd": "a2cb7752c4ff6b93eff1ba43bf6805abdc7fe9e8e8b6ab7b747193171d4ac841",
    "camera-2000-desc.vmd": "7b53e819eeac02cf04f2ea8389aebf8dfd0bca36f47d1320de38ee129497c772",
    "camera-4000-asc.vmd": "81ad81831fa4610b4afd5f2f3d3ac1544b4dca94537a6f273c33b020e8531e63",
    "camera-4000-desc.vmd": "ef1305a9e26a46b95b588132d4d522b2a0e89ebe2135056672b438640f4ba0a9",
    "camera-8000-asc.vmd": "cd0819cd82295cbd30216c5d1867bf996c1cc0c6301b96a35fcadb2f584edcf9",
    "camera-8000-desc.vmd": "698d526ba461a23f2f6131240d0d83e22bd23036a3ad8c62e24b63dc0f18880c"
}

HEADER=b"Vocaloid Motion Data 0002".ljust(30,b"\0")
# Upstream accepts this CP932 Camera/Lighting marker plus NUL (13 bytes).
NAME=bytes.fromhex("834a8381838981458fc696be00").ljust(20,b"\0")
KEY=struct.Struct("<I7f24sIB")
PFX=struct.Struct("<III")
END=struct.Struct("<III")

def rec(frame):
    curve=bytes(v for ch in range(6) for v in
                (12+(frame+ch)%13,92+(frame+2*ch)%14,
                 18+(frame+3*ch)%26,91+(frame+4*ch)%24))
    return KEY.pack(frame,-42+(frame%71)*.016,
                    .12*(frame%29)/29,9.5+.3*(frame%31)/31,0.0,
                    .17+(frame%17)*.001,0.03+(frame%11)*.001,0.0,
                    curve,30+frame%7,0)

def make(n,reverse):
    if n not in COUNT or type(reverse) is not bool: raise ValueError("unapproved fixture shape")
    frames=range(n,0,-1) if reverse else range(1,n+1)
    return HEADER+NAME+PFX.pack(0,0,n)+b"".join(map(rec,frames))+END.pack(0,0,0)

def verify(payload,n,reverse):
    if (len(HEADER)!=30 or len(NAME)!=20 or KEY.size!=61 or
        len(payload)!=50+PFX.size+n*KEY.size+END.size or payload[:30]!=HEADER or payload[30:50]!=NAME or
        PFX.unpack_from(payload,50)!=(0,0,n) or END.unpack_from(payload,len(payload)-END.size)!=(0,0,0)):
        raise ValueError("camera fixture header, length, count or zero trailing sections")
    frames=range(n,0,-1) if reverse else range(1,n+1)
    out={}
    at=50+PFX.size
    for expected in frames:
        raw=payload[at:at+KEY.size]
        at+=KEY.size
        f,*fields=KEY.unpack(raw)
        if f!=expected or raw!=rec(f) or fields[-1]!=0 or not 30<=fields[-2]<=36:
            raise ValueError("unexpected camera curve, lens, transform or frame ordering")
        out[f]=raw
    return out

def fixtures():
    out={}
    for n in COUNT:
        a,b=make(n,False),make(n,True)
        if verify(a,n,False)!=verify(b,n,True) or a==b: raise ValueError("logical A/D twin mismatch")
        out[f"camera-{n}-asc.vmd"]=a
        out[f"camera-{n}-desc.vmd"]=b
    return out

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",nargs="?",type=Path)
    p.add_argument("--self-test",action="store_true")
    opts=p.parse_args()
    contents=fixtures()
    if {k:sha256(v).hexdigest() for k,v in contents.items()}!=PINNED:
        raise ValueError('pinned fixture changed')
    if opts.self_test:
        raw=contents["camera-2000-asc.vmd"]
        bad=[
            (raw[:-1],False),
            (raw[:50]+PFX.pack(1,0,2000)+raw[62:],False),
            (raw,True),
            (raw[:-4]+b"\1\0\0\0",False),
        ]
        for test,reverse in bad:
            try: verify(test,2000,reverse)
            except ValueError: continue
            raise AssertionError("corrupted or wrong-order fixture accepted")
    else:
        if opts.output is None: p.error("output required")
        opts.output.mkdir(exist_ok=False)
        for name,data in contents.items():
            with (opts.output/name).open("xb") as fh: fh.write(data)
    print(json.dumps({k:sha256(v).hexdigest() for k,v in contents.items()},sort_keys=True))

if __name__=="__main__":main()
