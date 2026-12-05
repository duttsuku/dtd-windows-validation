"""Check bounded D2 pose_v1 capture and compare matched zero/one-model controls."""
import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import statistics

CAP=32768
U64=(1<<64)-1
I63=(1<<63)-1

class Invalid(ValueError): pass

def req(ok,msg):
    if not ok: raise Invalid(msg)

def n(s, upper=U64):
    req(bool(re.fullmatch(r"[0-9]{1,20}",s)),"non-decimal field")
    x=int(s); req(x<=upper,"field overflow")
    return x

@dataclass(frozen=True)
class Row:
    phase:int
    play:int
    visits:int
    begin:int
    end:int
    cycles:int|None

def decode(s,pid,tid):
    ls=s.splitlines()
    req(2<=len(ls)<=CAP+2 and s.endswith(("\n","\r")),"missing rows/footer or excess capacity")
    head=ls[0].split(",")
    req(len(head)==7 and head[0]=="pose_v1","missing pose_v1 header")
    pid_wire,tid_wire,hz,bad,cycles_enabled,written=map(n,head[1:])
    req(0<pid_wire<=0xffffffff and 0<tid_wire<=0xffffffff and (pid_wire,tid_wire)==(pid,tid),"session identity mismatch")
    req(0<hz<=I63 and bad==0 and cycles_enabled in (0,1),"bad clock or incomplete capture")
    req(written==len(ls)-2 and written<=CAP and written%2==0,"capture length or incomplete pair")
    req(ls[-1]==f"end,{written}","footer mismatch")
    rows=[]; previous_end=0
    for i,line in enumerate(ls[1:-1]):
        fields=line.split(",")
        req(len(fields)==9,"invalid row shape")
        j,phase,play,visits,b,e,cv,c0,c1=map(n,fields)
        req(j==i and phase==i%2 and play in (0,1) and visits<=255,"invalid phase/order/count")
        req(previous_end<=b<=e<=I63,"nonmonotonic or overlapping QPC")
        req(cv in (0,1) and (not cv or (cycles_enabled and c1>=c0)),"invalid optional cycle observation")
        if not cv:
            req(c1==0 and (cycles_enabled or c0==0),"unexpected absent cycle values")
        if phase:
            req(rows[-1].play==play,"transition between pose0 and pose1")
        rows.append(Row(phase,play,visits,b,e,c1-c0 if cv else None))
        previous_end=e
    return hz,rows

def stats(values):
    a=sorted(values); req(bool(a),"empty observations")
    return {"median":statistics.median(a),"p95_nearest_rank":a[(95*len(a)+99)//100-1],"total":sum(a)}

def summarize(hz,rows,start,end,visits,min_pairs):
    req(end>start>=0 and min_pairs>=1,"invalid stable phase bounds")
    req(rows and rows[0].begin<=start<end<=rows[-1].end,"capture does not bracket window")
    chosen=[[],[]]
    for a,b in zip(rows[::2],rows[1::2]):
        if b.end<=start or a.begin>=end: continue
        req(a.play==b.play==0,"window overlaps playback")
        if a.begin<start or b.end>end: continue
        req(a.visits==b.visits==visits,"not the requested model-visit control")
        chosen[0].append(a); chosen[1].append(b)
    count=len(chosen[0]); req(count>=min_pairs,"not enough full stopped pairs")
    out={"pairs":count,"window_seconds":(end-start)/hz,"by_phase":[]}
    for rs in chosen:
        q=stats([r.end-r.begin for r in rs])
        q={k:v*1e6/hz for k,v in q.items()}
        c=[r.cycles for r in rs if r.cycles is not None]
        out["by_phase"].append({"qpc_wall_us":q,"thread_cycles":stats(c) if len(c)==count else None,
                                "cycle_complete":len(c),"model_visits_each":visits})
    return out

def compare(z,o):
    mz,mo=z["window_seconds"],o["window_seconds"]
    req(abs(mz-mo)<=0.05*max(mz,mo),"unmatched stable-window duration")
    delta=[]
    for a,b in zip(z["by_phase"],o["by_phase"]):
        delta.append({
            "one_minus_zero_median_wall_us":b["qpc_wall_us"]["median"]-a["qpc_wall_us"]["median"],
            "one_minus_zero_median_thread_cycles":
                b["thread_cycles"]["median"]-a["thread_cycles"]["median"]
                if a["thread_cycles"] is not None and b["thread_cycles"] is not None else None,
        })
    return {"zero_model":z,"one_model":o,"exploratory_incremental":delta,
            "scope":"Zero-model phase spans measure scan/control + observer, not application CPU.",
            "limits":"One-model minus zero-model includes occupancy/branch/cache changes and callbacks; not pure callback cost. QPC is wall, thread cycles are not CPU milliseconds. This parser does not independently prove EXE/scene identity."}

def demo():
    def wire(visits,cycle=True,drop=False,play=False,pid=7,tid=42):
        rs=[]
        for i in range(8):
            t0=100+i*10; t1=t0+2+visits
            cflag='1' if cycle else '0'
            rs.append(f"{i},{i%2},{int(play)},{visits},{t0},{t1},{cflag},{100*i if cycle else 0},{100*i+200+visits if cycle else 0}")
        return "pose_v1,%s,%s,1000,%s,%s,8\n%s\nend,8\n"%(pid,tid,int(drop),int(cycle),"\n".join(rs))
    def result(s,visits,pid=7):
        return summarize(*decode(s,pid,42),110,170,visits,2)
    z=result(wire(0),0); o=result(wire(1,pid=8),1,8)
    d=compare(z,o); assert d["exploratory_incremental"][0]["one_minus_zero_median_wall_us"]==1000
    assert z["by_phase"][0]["thread_cycles"]["median"]==200
    assert result(wire(1,cycle=False),1)["by_phase"][0]["thread_cycles"] is None
    for s,visits,pid in [(wire(0,drop=True),0,7),(wire(0,play=True),0,7),(wire(0),1,7),
                                        (wire(0).replace("end,8","end,6"),0,7),(wire(0),0,9),
                                        (wire(0).replace("4,0,0,0,140","4,1,0,0,140"),0,7)]:
        try: result(s,visits,pid)
        except Invalid: pass
        else: raise AssertionError("invalid wire accepted")
    print("PASS: matched zero/one-model records; optional cycles stay null; 6 invalid cases rejected")

def cli():
    p=argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("--zero",nargs=5,metavar=("FILE","PID","TID","QPC_BEGIN","QPC_END"))
    p.add_argument("--one",nargs=5,metavar=("FILE","PID","TID","QPC_BEGIN","QPC_END"))
    p.add_argument("--min-pairs",type=int,default=30)
    a=p.parse_args()
    if a.self_test:
        demo(); return
    req(a.one,"owned one-model capture required")
    def case(visits,args):
        path,pid,tid,start,end=args
        f=Path(path); req(f.stat().st_size<=5_000_000,"file too large")
        return summarize(*decode(f.read_text(encoding="utf-8-sig"),int(pid),int(tid)),int(start),int(end),visits,a.min_pairs)
    one=case(1,a.one)
    if a.zero:
        report=compare(case(0,a.zero),one)
    else:
        report={"zero_model":None,"one_model":one,"exploratory_incremental":None,
                "qualification":"No accepted empty control. QPC wall intervals, not CPU time."}
    print(json.dumps(report,ensure_ascii=False))
if __name__=="__main__": cli()
