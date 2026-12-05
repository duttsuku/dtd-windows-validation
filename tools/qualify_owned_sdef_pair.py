"""Optional sanitized scorer for the --sdef-pair native CPU sink only."""
import argparse
import json
import math
from pathlib import Path

N=24576
CALLS=512
CASES=["sdef-off-a1","sdef-reuse-b","sdef-off-a2"]
PASS="PASS CPU-only SDEF pair scout: qualified native shadow and same-IR RAM output"
def need(ok):
    if not ok: raise ValueError("native SDEF evidence rejected")
def reduce(text):
    lines=[x.strip() for x in text.splitlines() if x.strip()]
    need(len(lines)==5 and lines[-1]==PASS)
    profile,*rows=map(json.loads,lines[:-1])
    need(profile["parity"]=="both_poses_stock_shadow_and_frozen_reuse" and profile["bdef_probe_vertices"]==0 and
         (9*N)//10<=profile["shadow_checks_first"]<N and (9*N)//10<=profile["shadow_checks_alternate"]<N and
         0<=profile["low_hit_shadow_checks"]<=N//100)
    need([r["case"] for r in rows]==CASES and len({r["stock_ram_fingerprint"] for r in rows})==1)
    raw=[]
    for i,r in enumerate(rows):
        need(r["pmx_additional_uv_count"]==1 and r["writes_bytes"]==CALLS*N*64 and
             r["calls"]==CALLS and r["vertices_per_call"]==N and r["companion_team"]==3)
        p=r["pair"];n=p["vertices"];retained=p["native_conversions"];hits=p["reused"]
        need(n==N*CALLS and not p["shadow_checks"] and p["lane_mask"]==7 and 0<=p["bypasses"]<=n and
             retained==2*(n-hits) and (i!=1 and hits==p["would_hits"]==0 or i==1 and n>hits>=(9*n)//10 and hits==p["would_hits"]))
        u,k=r["process_user_100ns"],r["process_kernel_100ns"]
        secs=r["seconds"]
        need(math.isfinite(secs) and .05<=secs<=120 and min(u,k)>=0 and 0<u+k<=45_000_000*secs)
        raw.append({"case":r["case"],"wall_us_per_call":secs*1e6/CALLS,
                    "cpu_us_per_call":(u+k)*.1/CALLS,"native_conversions":retained,"reused_pairs":hits,
                    "known_thread_fraction":r["known_threads_cpu_fraction"]})
    a,b,c=[x["cpu_us_per_call"] for x in raw]
    delta=abs(a-c)
    if delta>.1*(a+c)/2: status="controls_unstable"
    elif min(a,c)-b>max(.10*min(a,c),2*delta): status="improved_owned_dense_sdef_cpu_only"
    else: status="no_resolved_cpu_improvement"
    return {"status":status,"cases":raw,"shadow":profile,
        "qualification":"One stock x64 task and one repeated-pair fixture; no VMD, graphics, FPS, or shipping claim."}

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("log",type=Path)
    opts=p.parse_args()
    try:print(json.dumps(reduce(opts.log.read_text()),allow_nan=False))
    except (ValueError,AttributeError,IndexError,KeyError,OSError,OverflowError,TypeError):
        p.exit(2,"Rejected native SDEF pair verdict.\n")
