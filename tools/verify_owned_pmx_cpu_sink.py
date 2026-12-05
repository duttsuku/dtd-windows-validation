"""Qualify a device-free MSVC stock PMX sink run without emitting raw traces."""
import json
import math
from pathlib import Path
import re
import sys

NAMES=("sdef-a1","bdef2","sdef-a2","ram-sink")
PASS="PASS CPU-only PMX stock sink: equal bounded write volume, actual production body, no device"
def need(ok):
    if not ok: raise ValueError("unqualified native CPU sink")
def nat(x):
    return type(x) is int and x>=0
def qualify(rows):
    need([r["case"] for r in rows]==list(NAMES))
    for r in rows:
        need(r["writes_bytes"]==805306368 and r["calls"]==512 and r["vertices_per_call"]==24576 and r["pmx_additional_uv_count"]==1)
        need(nat(r["companion_team"]) and 2<=r["companion_team"]<=4)
        need(type(r["seconds"]) in (int,float) and math.isfinite(r["seconds"]) and 0<r["seconds"]<60)
        need(nat(r["process_user_100ns"]) and nat(r["process_kernel_100ns"]))
        need(r["process_user_100ns"]+r["process_kernel_100ns"]>0)
        need(type(r["known_threads_cpu_fraction"]) in (int,float) and 0<=r["known_threads_cpu_fraction"]<=1.2)
        need(re.fullmatch("[0-9a-f]{16}",r["stock_ram_fingerprint"]))
        ts=r["threads"];need(len(ts)==r["companion_team"] and [t["lane"] for t in ts]==list(range(len(ts))))
        need(all(nat(t["user_100ns"]) and nat(t["kernel_100ns"]) and (t["cycle_delta"] is None or nat(t["cycle_delta"])) for t in ts))
        u=sum(t["user_100ns"]+t["kernel_100ns"] for t in ts)
        c=r["process_user_100ns"]+r["process_kernel_100ns"]
        need(abs(r["known_threads_cpu_fraction"]-u/c)<=.000002)
    need(len({r["companion_team"] for r in rows})==1)
    a,b,c,copy=rows
    need(a["stock_ram_fingerprint"]==c["stock_ram_fingerprint"]==copy["stock_ram_fingerprint"]!=b["stock_ram_fingerprint"])
    def cpu_us_per_call(r): return (r["process_user_100ns"]+r["process_kernel_100ns"])*.1/512
    def wall_us_per_call(r): return r["seconds"]*1e6/512
    def stable(x,y): return abs(x-y) <= max(.05,.10*(x+y)/2)
    return {"status":"ok","software_device_used":False,"sdef_bookends_stable":stable(cpu_us_per_call(a),cpu_us_per_call(c)) and stable(wall_us_per_call(a),wall_us_per_call(c)),
        "rows":[dict(case=r["case"],ms=r["seconds"]*1000,cpu_us_per_call=cpu_us_per_call(r),wall_us_per_call=wall_us_per_call(r),
                     writes_bytes=r["writes_bytes"],companion_team=r["companion_team"],known_threads_cpu_fraction=r["known_threads_cpu_fraction"]) for r in rows],
        "qualification":"Stock synthetic branch-cost contrast: exactly the same bounded RAM output byte volume; RAM witness is not subtractable; companion team is not active stack attribution; no D3D, GPU, FPS or ship claim."}
def parse(text):
    lines=[x for x in text.splitlines() if x.strip()]
    need(len(lines)==5 and lines[-1]==PASS)
    return qualify([json.loads(k) for k in lines[:-1]])
def test():
    rows=[]
    for i,n in enumerate(NAMES):
        rows.append(dict(case=n,writes_bytes=805306368,calls=512,vertices_per_call=24576,pmx_additional_uv_count=1,seconds=2,companion_team=3,
                         process_user_100ns=1000,process_kernel_100ns=0,known_threads_cpu_fraction=.9,
                         stock_ram_fingerprint="9"*16 if i==1 else "1"*16,
                         threads=[dict(lane=j,user_100ns=300,kernel_100ns=0,cycle_delta=None) for j in range(3)]))
    raw="\n".join([*(json.dumps(r) for r in rows),PASS])
    assert parse(raw)["sdef_bookends_stable"]
    for bad in (raw[:-5],raw.replace("805306368","805306367"),raw.replace("0.9","0.7")):
        try: parse(bad)
        except ValueError: continue
        raise AssertionError("accepted invalid sink transcript")
    print("PASS owned CPU sink validator: one valid three invalid transcripts")
if __name__=="__main__":
    if sys.argv[1:]==["--self-test"]: test()
    else:
        try:
            f=Path(sys.argv[1])
            need(f.is_file() and not f.is_symlink() and 0<f.stat().st_size<=65536)
            print(json.dumps(parse(f.read_bytes().decode("utf-8-sig")),allow_nan=False))
        except (IndexError,KeyError,AttributeError,UnicodeError,OSError,ValueError,TypeError,OverflowError):
            sys.exit("Owned native CPU-only evidence did not qualify.")
