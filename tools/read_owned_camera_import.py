"""Read private native camera tape plus known authored VMD; no paths/pixels in output."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct
from make_public_dense_camera_fixture import verify, PINNED, COUNT

def need(ok,reason):
    if not ok:raise ValueError(reason)
def file(path,limit):
    need(path.is_file() and not path.is_symlink() and 0<path.stat().st_size<=limit,"INPUT_SCOPE")
    return path.read_bytes()
def hash_fields(data):
    h=14695981039346656037
    for frame,raw in sorted(data.items()):
        assert int.from_bytes(raw[:4],"little")==frame
        on_disk=raw[32:56]
        curve=bytes(on_disk[4*c+j] for j in (0,2,1,3) for c in range(6))
        logical=raw[:32]+curve+raw[56:61]+b"\x01"+struct.pack("<ii",-1,0)
        for b in logical:
            h=((h^b)*1099511628211)&((1<<64)-1)
    return f"{h:016x}"
def positive(x):return type(x) is int and x>0
def exact_record(t,body,pid,tid,n,desc):
    need(t["schema"]==1 and t["status"]=="ok" and t["pid"]==pid and t["ui_tid"]==tid and
         positive(pid) and positive(tid),"NATIVE_SCENE_SCOPE")
    need(t["direction"]==("descending" if desc else "ascending") and t["count"]==n,"NATIVE_FIXTURE_SCOPE")
    need(t["read_calls"]==34*n and t["record_bytes"]==61*n,"NATIVE_READ_COUNTS")
    triangular=n*(n-1)//2
    need(t["chain_hops"]==(n-1 if desc else triangular) and t["occupied_free_checks"]==triangular,
         "NATIVE_REGISTRATION_COUNTS")
    need(t["logical_camera_hash"]==hash_fields(verify(body,n,desc)),"NATIVE_LOGICAL_POSE_CURVE_PARITY")
    hz=t["qpc_frequency"]; whole=t["whole_qpc"]
    legs=[t[k] for k in ("read_decode_qpc","registration_qpc","cleanup_qpc")]
    need(positive(hz) and positive(whole) and all(positive(x) for x in legs) and sum(legs)<=whole and
         whole<=120*hz,"NATIVE_TIMING")
    return {"keys":n,"order":t["direction"],"read_calls":t["read_calls"],
            "chain_hops":t["chain_hops"],"occupied_free_checks":t["occupied_free_checks"],
            "read_decode_ms":1000*legs[0]/hz,"registration_ms":1000*legs[1]/hz,
            "cleanup_ms":1000*legs[2]/hz,"total_observed_ms":1000*whole/hz,
            "qualification":"UI camera mode frame 0, same authored logical timeline, registration counters active; not loading or playback FPS."}
def readout(tape,motion,pid,tid):
    name=motion.name
    need(name in PINNED,"PINNED_VMD")
    parts=name.split("-")
    n=int(parts[1]);desc=parts[2]=="desc.vmd"
    body=file(motion,600000)
    need(sha256(body).hexdigest()==PINNED[name],"PINNED_SHA")
    raw=file(tape,8192)
    return exact_record(json.loads(raw),body,pid,tid,n,desc)
def selftest():
    from make_public_dense_camera_fixture import make
    for desc in (False,True):
        n=2000;body=make(n,desc)
        t=dict(schema=1,status="ok",pid=8,ui_tid=11,direction="descending" if desc else "ascending",count=n,
               read_calls=34*n,record_bytes=61*n,chain_hops=n-1 if desc else n*(n-1)//2,
               occupied_free_checks=n*(n-1)//2,logical_camera_hash=hash_fields(verify(body,n,desc)),
               qpc_frequency=10000000,whole_qpc=1000,read_decode_qpc=200,registration_qpc=500,cleanup_qpc=150)
        assert exact_record(t,body,8,11,n,desc)["keys"]==n
        for patch in (dict(chain_hops=1),dict(record_bytes=61*n-1),dict(logical_camera_hash="0"),dict(ui_tid=12)):
            try: exact_record(dict(t,**patch),body,8,11,n,desc)
            except ValueError: continue
            raise AssertionError("native camera gate failed open")
    print("PASS camera profile reducer: two directional controls, eight bad cases")
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("tape",nargs="?",type=Path)
    p.add_argument("motion",nargs="?",type=Path)
    p.add_argument("pid",nargs="?",type=int)
    p.add_argument("tid",nargs="?",type=int)
    a=p.parse_args()
    if a.self_test:selftest()
    else:
        try:print(json.dumps(readout(a.tape,a.motion,a.pid,a.tid),allow_nan=False))
        except (ValueError,KeyError,AttributeError,TypeError,OSError):
            p.exit(2,"Private native camera profile rejected scope, parity or timing.\n")
