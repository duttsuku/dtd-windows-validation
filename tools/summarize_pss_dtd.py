"""Runner-local PSS readback; publish coarse counts, never RIPs, thread ids, or raw rows."""
import collections
import json
from pathlib import Path
import sys
from merge_direct_thread_cpu import merge, require

NAMES=("other_or_unknown","dtd","ntdll","vcomp","d3d9","d3d9on12","d3d10warp","d3d12warp",
       "dxgi","d3d11","d3d12","dxcore","kernel32","kernelbase","ucrt","user32","win32u")

def bounded_read(path):
    p=Path(path)
    require(0<p.stat().st_size<=400_000,"bad tape bound")
    return json.loads(p.read_text(encoding="utf-8-sig"))

def match_scope(tape, w, eligible):
    pid,birth,freq=(w[k] for k in ("pid","process_created_100ns","frequency"))
    require((tape["pid"],tape["birth"],tape["frequency"])==(pid,birth,freq),"scope mismatch")
    require(tape["attempts"]==48 and 0<=tape["failed"]<=12 and
            len(tape["samples"])+tape["failed"]==48,"capture coverage")
    require(eligible and len(eligible)<=8,"no selected lifetime")
    hist={v:collections.Counter() for v in set(eligible.values())}
    progressing={v:collections.Counter() for v in set(eligible.values())}
    last={}
    n=0
    previous=w["inner_begin"]-1
    for start,end,rows in tape["samples"]:
        require(previous<start<=end<=w["inner_end"] and start>=w["inner_begin"] and len(rows)<192,
                "sample outside exact stable stopped scope")
        previous=end
        if (end-start)*20>freq: continue
        n+=1
        seen=set()
        for tid,born,user,kernel,pc in rows:
            require(type(pc) is int and 0<=pc<len(NAMES) and tid not in seen and born>=birth
                    and type(user) is int and type(kernel) is int and min(user,kernel)>=0,"thread sample")
            seen.add(tid)
            k=(tid,born)
            if k not in eligible: continue
            label=eligible[k]
            hist[label][NAMES[pc]]+=1
            if k in last:
                prv,pu,pk=last[k]
                require(start>prv and min(user-pu,kernel-pk)>=0,"thread counters regressed")
                dt=(start-prv)*10_000_000/freq
                if dt<750_000:  # <75 ms: not a qualified recent CPU interval.
                    pass
                elif dt<3_000_000 and (user+kernel-pu-pk)>=0.4*dt:
                    progressing[label][NAMES[pc]]+=1
            last[k]=(start,user,kernel)
    require(n>=36 and sum(len(v) for v in hist.values())>0,"insufficient scoped context")
    rows={x:{"all_matched_snapshots":dict(hist[x]),"after_substantial_recent_cpu":dict(progressing[x])} for x in sorted(hist)}
    return {"accepted_snapshots":n,"start_groups":rows}

def summarize(bundle,tape):
    entries=bundle["windows"]
    require(len(entries)==3 and len({z["window"]["pid"] for z in entries})==3,"fresh process A/B/A missing")
    ds=[merge(x["before"],x["after"],x["window"]) for x in entries]
    require(all(d["status"]=="ok" and d["accounted_fraction"]>=0.90 for d in ds),"native CPU quality")
    vals=[d["process_logical_cores"] for d in ds]
    avg=(vals[0]+vals[2])/2
    out={"status":"perturbation_or_control_drift","stopped_cores":vals,"count_is_not_time":True}
    if avg<0.2 or abs(vals[0]-vals[2])>max(0.05,0.10*avg) or abs(vals[1]-avg)>max(0.05,0.10*avg):
        return out
    middle=ds[1]
    def label(m):
        return {"ntdll.dll":"ntdll_start","vcomp140.dll":"vcomp_start"}.get(m,"other_start")
    candidates=[t for t in middle["top_ordered_matched_threads"] if not t["ui"] and t["share_process"]>=0.04]
    eligible={(t["tid"],t["creation_100ns"]):label(t["start_module"]) for t in candidates}
    out.update(match_scope(tape,entries[1]["window"],eligible))
    out["status"]="scope_qualified_context_counts"
    out["direct_accounted_fraction"]=[d["accounted_fraction"] for d in ds]
    out["selected_threads_share_process"]=sum(t["share_process"] for t in candidates)
    out["note"]="User-mode context PC snapshots, not on-CPU profile, CPU fractions, active symbol, or caller."
    return out

def self_test():
    w=dict(pid=123,process_created_100ns=1000,frequency=1000,inner_begin=100,inner_end=12500)
    def data():
        return dict(pid=123,birth=1000,frequency=1000,attempts=48,failed=0,
                    samples=[[s,s+1,[[5,1002,i*1_200_000,0,6],[6,1003,i*2,0,2]]]
                             for i,s in enumerate(range(200,5900,118))][:48])
    d=data(); e={(5,1002):"ntdll_start",(6,1003):"other_start"}
    assert len(d["samples"])==48
    out=match_scope(d,w,e)
    assert out["start_groups"]["ntdll_start"]["all_matched_snapshots"]=={"d3d10warp":48}
    assert out["start_groups"]["ntdll_start"]["after_substantial_recent_cpu"]=={"d3d10warp":47}
    assert out["start_groups"]["other_start"]["after_substantial_recent_cpu"]=={}
    for change in (lambda t:t.update(pid=999),lambda t:t["samples"][0].__setitem__(0,99),
                   lambda t:t["samples"][0][2][0].__setitem__(4,99),
                   lambda t:t["samples"][2][2][0].__setitem__(2,0)):
        d=data();change(d)
        try: match_scope(d,w,e)
        except ValueError: pass
        else: raise AssertionError("invalid tape passed")

if __name__=="__main__":
    if sys.argv[1:]==["--self-test"]:
        self_test()
    else:
        try:
            value=summarize(*(bounded_read(x) for x in sys.argv[1:]))
        except (ValueError,TypeError,KeyError,IndexError,OSError):
            value={"status":"scope_or_cpu_gate_failed"}
        print("DTD_PSS_SCOUT "+json.dumps(value,separators=(",",":")))
