"""Fail-closed direct native per-thread stopped-window summary (runner-local inputs)."""
import argparse
import json
from pathlib import Path

U64=(1<<64)-1
I63=(1<<63)-1
ALLOWED=frozenset(("mikudancestudio.exe vcomp140.dll libomp.dll libiomp5md.dll d3d9.dll d3d9on12.dll "
"d3d10warp.dll d3d11.dll d3d12.dll dxgi.dll dxcore.dll ntdll.dll kernel32.dll kernelbase.dll ucrtbase.dll user32.dll win32u.dll msvcp140.dll vcruntime140.dll").split())
SKEY=set("schema pid ui_tid birth user kernel begin end process_begin process_end frequency enumerated missed address_requested rows".split())
RKEY=set("tid birth user kernel module rva".split())

def require(ok,why):
    if not ok: raise ValueError(why)

def uint(x,key,hi=U64,lo=0):
    require(type(x) is int and lo<=x<=hi,"invalid "+key)
    return x

def unique(entries):
    out={}
    for key,value in entries:
        require(key not in out,"duplicate JSON key")
        out[key]=value
    return out

def rowset(s):
    require(type(s) is dict and set(s)==SKEY,"snapshot fields")
    require(type(s["schema"]) is int and s["schema"]==1 and type(s["address_requested"]) is bool,"snapshot schema")
    for k in ("pid","ui_tid"): uint(s[k],k,2**32-1,1)
    for k in ("birth","frequency","begin","end","process_begin","process_end"): uint(s[k],k,I63,1)
    for k in ("user","kernel"): uint(s[k],k)
    require(s["begin"]<=s["process_begin"]<=s["process_end"]<=s["end"],"process QPC outside snapshot")
    require((s["end"]-s["begin"])*4<=s["frequency"],"observer snapshot slower than 250 ms")
    e=uint(s["enumerated"],"enumerated",512,1)
    miss=uint(s["missed"],"missed",e)
    rows=s["rows"]
    require(type(rows) is list and len(rows)+miss==e,"thread accounting mismatch")
    out={}
    for r in rows:
        require(type(r) is dict and set(r)==RKEY,"thread fields")
        tid=uint(r["tid"],"TID",2**32-1,1)
        require(tid not in out,"duplicate TID inside snapshot")
        uint(r["birth"],"thread birth",I63,s["birth"])
        for k in ("user","kernel"): uint(r[k],k)
        mod,rel=r["module"],r["rva"]
        if mod is None: require(rel is None,"RVA without module")
        else:
            require(type(mod) is str and mod in ALLOWED and s["address_requested"],"unexpected start module")
            uint(rel,"RVA",0xffffffff)
        out[tid]=r
    return out

def merge(a,b,w):
    ar,br=rowset(a),rowset(b)
    require(type(w) is dict and w.get("label")=="ray-off-stopped","requires stopped window")
    for k,wk in (("pid","pid"),("ui_tid","window_tid"),("birth","process_created_100ns"),("frequency","frequency")):
        require(a[k]==b[k]==uint(w.get(wk),wk,I63,1),"lifetime/clock mismatch")
    begin=uint(w.get("inner_begin"),"independent inner_begin",I63,1)
    end=uint(w.get("inner_end"),"independent inner_end",I63,1)
    fr=a["frequency"]
    require(a["end"]<=begin<end<=b["begin"] and 6*fr<=end-begin<=30*fr,"unmatched independent stopped window")
    # All accepted thread measurements are contained inside process measurement.
    require(a["process_end"]<=a["end"]<=b["begin"]<=b["process_begin"],"process envelope invalid")
    width=a["process_begin"]+(a["process_end"]-a["process_begin"])//2
    width=b["process_begin"]+(b["process_end"]-b["process_begin"])//2-width
    require(width>0,"bad process timestamp width")
    pu=b["user"]-a["user"];pk=b["kernel"]-a["kernel"]
    require(min(pu,pk)>=0,"process CPU regressed")
    total=pu+pk
    matches=[]
    replaced=0
    for tid in sorted(ar.keys()&br.keys()):
        x,y=ar[tid],br[tid]
        if x["birth"]!=y["birth"]:
            replaced+=1
            continue
        user=y["user"]-x["user"];kernel=y["kernel"]-x["kernel"]
        require(min(user,kernel)>=0,"matched thread CPU regressed")
        label=x["module"] is not None and x["module"]==y["module"] and x["rva"]==y["rva"]
        matches.append({"tid":tid,"creation_100ns":x["birth"],"ui":tid==a["ui_tid"],
                        "user_100ns":user,"kernel_100ns":kernel,"total_100ns":user+kernel,
                        "start_module":x["module"] if label else None,"start_rva":x["rva"] if label else None})
    ui=[t for t in matches if t["ui"]]
    observed=sum(x["total_100ns"] for x in matches)
    missing=(total-observed) if observed<=total else None
    # SDK process and per-thread accounting may not add exactly; never force them.
    status="ok" if ui and missing is not None else ("unavailable_ui_generation" if not ui else "unavailable_counter_disagreement")
    ranked=sorted(matches,key=lambda v:(-v["total_100ns"],v["tid"]))
    for t in ranked: t["share_process"]=(t["total_100ns"]/total) if total>0 and status=="ok" else None
    non_ui=sum(t["total_100ns"] for t in matches if not t["ui"])
    margin=ranked[0]["total_100ns"]-(ranked[1]["total_100ns"] if len(ranked)>1 else 0) if ranked else 0
    return {"status":status,"process_logical_cores":total*fr/(10_000_000*width),
            "process_user_100ns":pu,"process_kernel_100ns":pk,"process_scope_seconds":width/fr,
            "matched_threads":len(matches),"native_misses_before":a["missed"],"native_misses_after":b["missed"],
            "nonmatching_generations":len(ar)+len(br)-2*len(matches),"reused_tid_count":replaced,
            "ui_thread_100ns":ui[0]["total_100ns"] if ui else None,
            "observed_non_ui_lower_bound_100ns":non_ui if status=="ok" else None,
            "accounted_fraction":(observed/total if total>0 and status=="ok" else None),
            "unassigned_process_100ns":missing if status=="ok" else None,
            "top_rank_resolved_even_if_all_unassigned_in_competitor":bool(total and status=="ok" and margin>missing),
            "top_ordered_matched_threads":ranked[:8] if status=="ok" else [],
            "qualification":"Observed between boundary walks; start module/RVA identifies start routine, not where CPU executed. No ETW stacks or display throughput."}

def self_test():
    def valid():
        import copy
        a=dict(schema=1,pid=52,ui_tid=10,birth=100,user=500,kernel=100,begin=1000,end=1002,process_begin=1000,process_end=1001,frequency=100,enumerated=2,missed=0,address_requested=True,
          rows=[dict(tid=10,birth=101,user=100,kernel=40,module=None,rva=None),dict(tid=20,birth=102,user=200,kernel=60,module="vcomp140.dll",rva=123)])
        b=copy.deepcopy(a)
        b.update(begin=2203,end=2206,process_begin=2205,process_end=2206,user=20_000_500,kernel=6_000_100)
        b["rows"][0].update(user=2_000_100,kernel=1_000_040)
        b["rows"][1].update(user=17_000_200,kernel=5_000_060)
        w=dict(label="ray-off-stopped",pid=52,window_tid=10,process_created_100ns=100,frequency=100,inner_begin=1003,inner_end=2202)
        return a,b,w
    a,b,w=valid();r=merge(a,b,w)
    assert r["status"]=="ok" and r["ui_thread_100ns"]==3_000_000 and r["observed_non_ui_lower_bound_100ns"]==22_000_000
    assert r["unassigned_process_100ns"]==1_000_000 and r["top_rank_resolved_even_if_all_unassigned_in_competitor"]
    a,b,w=valid();b["rows"][1]["birth"]=103;r=merge(a,b,w)
    assert r["reused_tid_count"]==1 and r["observed_non_ui_lower_bound_100ns"]==0 and not r["top_rank_resolved_even_if_all_unassigned_in_competitor"]
    a,b,w=valid();b["rows"][1]["rva"]+=1;assert merge(a,b,w)["top_ordered_matched_threads"][0]["start_rva"] is None
    a,b,w=valid();b["rows"][0]["birth"]=104;assert merge(a,b,w)["status"]=="unavailable_ui_generation"
    a,b,w=valid();b["user"]=a["user"];assert merge(a,b,w)["status"]=="unavailable_counter_disagreement"
    for change in (lambda a,b,w:b.update(user=1),lambda a,b,w:a.update(missed=1),lambda a,b,w:w.update(inner_begin=1001),
                   lambda a,b,w:a.update(begin=900),lambda a,b,w:b["rows"][1].update(module="../private.dll"),
                   lambda a,b,w:b["rows"][1].update(user=1),lambda a,b,w:b.update(pid=53),lambda a,b,w:w.update(label="ray-off-play-b")):
        a,b,w=valid();change(a,b,w)
        try: merge(a,b,w)
        except ValueError: pass
        else: raise AssertionError("bad snapshot passed")
    print("PASS native direct portable merger: 5 positive/qualified and 8 rejected cases")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("bundle",nargs="?",type=Path)
    args=p.parse_args()
    if args.self_test: self_test();return
    try:
        path=args.bundle
        require(path is not None and path.stat().st_size<=256_000,"bundle missing or oversized")
        d=json.loads(path.read_text(encoding="utf-8-sig"),object_pairs_hook=unique)
        require(type(d) is dict and set(d)=={"before","after","window"},"bundle fields")
        print(json.dumps(merge(d["before"],d["after"],d["window"]),allow_nan=False))
    except (AttributeError,ValueError,OSError,TypeError,KeyError,OverflowError):
        p.exit(2,"direct thread CPU capture rejected; no result\n")

if __name__=="__main__": main()
