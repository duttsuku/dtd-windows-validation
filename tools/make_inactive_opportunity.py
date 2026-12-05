"""Authored playback sparsity cohorts, not a performance result."""
from pathlib import Path
import argparse
import hashlib
import json
import struct
from make_owned_playback import NAMES,LABEL,fixed,p,pmx

KEY_AT=40
LAST=180
N=256
LINEAR_CURVE=bytes((20,20,20,20,20,20,20,20,107,107,107,107,107,107,107,107))
CURVE=bytearray(64)
CURVE[::4]=LINEAR_CURVE
CURVE=bytes(CURVE)

def live(which):
    if which=="4-cluster":return set(range(4))
    if which=="4-spread":return set(range(0,N,N//4))
    if which=="32-cluster":return set(range(32))
    if which=="32-spread":return set(range(0,N,N//32))
    if which=="dense":return set(range(N))
    raise ValueError(which)

def authored(which):
    active=live(which)
    frames=[(0,N),(KEY_AT,N),(LAST,len(active))]
    q=bytearray(fixed("Vocaloid Motion Data 0002",30)+fixed(LABEL,20)+p("I",sum(row[1] for row in frames)))
    for frame,_ in frames:
        for i in range(N):
            if frame==LAST and i not in active:
                continue
            # A little translation in every track before it parks. Retained
            # tracks move again after early keys; nonmoving opacity/physics unchanged.
            x=(0,.125,-.125)[int(frame!=0)+int(frame==LAST)]
            q+=fixed(NAMES[i],15)+p("I7f",frame,x,0.,0.,0.,0.,0.,1.)+CURVE
    return bytes(q+p("5I",0,0,0,0,0))

def verify(data,which):
    n,=struct.unpack_from("<I",data,50)
    assert len(data)==54+n*111+20 and data[-20:]==bytes(20)
    rows={}
    for i in range(n):
        off=54+111*i
        name=data[off:off+15].split(b"\0",1)[0].decode("ascii")
        assert data[off+47:off+111]==CURVE
        frame,=struct.unpack_from("<I",data,off+15)
        rows.setdefault(name,[]).append(frame)
    assert list(rows)==list(NAMES)
    assert all(v==([0,KEY_AT,LAST] if i in live(which) else [0,KEY_AT])
               for i,v in enumerate(rows.values()))
    return n

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out",type=Path)
    args=parser.parse_args()
    root=args.out
    root.mkdir()
    mesh=pmx(N)
    (root/"pose-lab-256.pmx").write_bytes(mesh)
    m={"model_sha256":hashlib.sha256(mesh).hexdigest(),"pmx_bones":N+1,
       "root_parked_track_not_authored":True,"capture":"stock normal playback only; role-distinguish final/catchup; held needs independent window",
       "pre_frame_range":[12,24],"terminal_crossing_range":[38,46],"post_frame_range":[65,105],"cases":{}}
    for which in ("4-cluster","4-spread","32-cluster","32-spread","dense"):
        data=authored(which)
        filename=f"opportunity-{which}.vmd"
        (root/filename).write_bytes(data)
        m["cases"][filename]={"sha256":hashlib.sha256(data).hexdigest(),"native_active_set_not_yet_measured":True,
                               "authored_continuing_tracks":len(live(which)),"bone_keys":verify(data,which)}
    (root/"manifest.json").write_text(json.dumps(m,indent=2,sort_keys=True)+"\n")
if __name__=="__main__": main()
