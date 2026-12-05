"""Read owned stage and physics files together, returning no raw identifiers."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

from validate_physics_tape import summarize as validate_physics

STAGES=("actual_bullet_step","guarded_bone_offsets","pmx_deformation")
CLOCKS=("count_only","ui_thread_cpu_100ns_accounting","ui_thread_raw_cycles")

def n(x):
    if not re.fullmatch("[0-9]{1,20}",x) or int(x)>=1<<64:
        raise ValueError("bad stage integer")
    return int(x)

def text(p,limit):
    with p.open(encoding="ascii",newline=None) as h:
        s=h.read(limit+1)
    if len(s)>limit or "\x00" in s: raise ValueError("oversize stage record")
    return s

def join(tape,base,identity,phase,cal=None):
    mode=identity["mode"]
    if mode not in range(3) or type(mode) is not int: raise ValueError("bad requested mode")
    if any(type(identity[k]) is not int or identity[k]<=0 for k in ("pid","tid")):
        raise ValueError("invalid owned identity")
    if phase["playing"] is not False:
        raise ValueError("expected confirmed stopped phase")
    nonce,pid,tid=(identity[k] for k in ("nonce","pid","tid"))
    b=validate_physics(base,nonce,pid,tid,phase)
    header,*rows=tape.splitlines()
    fields=header.split(",")
    if len(fields)!=8 or fields[0]!="DTD_HOUR_UI_CPU/1" or fields[1]!=nonce:
        raise ValueError("wrong stage run")
    fpid,ftid,freq,m,div,count=map(n,fields[2:])
    if (fpid,ftid,m,div)!=(pid,tid,mode,8) or freq!=phase["frequency"] or not 2<=count<=16384:
        raise ValueError("mismatched stage clock contract")
    physics=base.splitlines()[1:-1]
    if len(rows)!=3*count+1 or rows[-1]!="END" or len(physics)!=count:
        raise ValueError("truncated or mismatched sidecar")
    a,z=phase["begin"],phase["end"]
    totals=[Counter(calls=0,sampled=0,nonzero=0,completed=0,ticks=0) for _ in STAGES]
    complete=0
    for i,line in enumerate(physics):
        p=line.split(",")
        pre,post=map(n,p[2:4])
        full=a<=pre and post<=z
        if full: complete+=1
        for s in range(3):
            h=rows[3*i+s].split(",")
            if len(h)!=13 or h[0]!="S" or h[1:6]!=p[1:6] or n(h[6])!=s or h[12] not in ("0","1"):
                raise ValueError("stage row did not join frame")
            calls,sampled,done,nonzero,ticks=map(n,h[7:12])
            if not nonzero<=done<=sampled<=calls or (not nonzero and ticks) or ticks<nonzero:
                raise ValueError("impossible stage counters")
            if mode==0 and (sampled or done or ticks):
                raise ValueError("count-only control read timing clock")
            if not full: continue
            if h[12]!="1" or p[4:6]!=["1","0"] or done!=sampled:
                raise ValueError("incomplete stage scope")
            if s==0 and (p[7]!="1" or calls!=n(p[9])):
                raise ValueError("actual Bullet step count did not cross-check")
            if s==1 and (p[10]!="1" or calls!=n(p[17])):
                raise ValueError("guarded bone count did not cross-check")
            for key,val in zip(("calls","sampled","completed","nonzero","ticks"),(calls,sampled,done,nonzero,ticks)):
                totals[s][key]+=val
    if complete!=b["complete_frames"]:
        raise ValueError("stage full-frame count does not match independent tape")
    qualified_cal=(isinstance(cal,dict) and cal.get("nonce")==nonce and
       type(cal.get("mode")) is int and cal["mode"]==mode and
       cal.get("observer_aba_pass") is True and cal.get("verified_bounds") is True and
       type(cal.get("endpoint_bound")) is int and cal["endpoint_bound"]>0 and
       type(cal.get("scope_overhead_bound")) is int and cal["scope_overhead_bound"]>=0)
    out={}
    for name,t in zip(STAGES,totals):
        result=dict(t)
        base_ticks=result.pop("ticks")
        result["raw_sampled_clock_units"]=base_ticks if mode and t["sampled"] else None
        error=t["completed"]*(2*cal["endpoint_bound"]+cal["scope_overhead_bound"]) if qualified_cal else None
        result["resolved_sampled_lower_clock_units"]=(base_ticks-error if mode and t["nonzero"]>=8 and
               error is not None and base_ticks>error else None)
        out[name]=result
    return {"mode":CLOCKS[mode],"complete_stopped_frames":complete,"stages":out,
            "qualification":"Direct same UI thread sampled accounting only. "
               "Cycles are not seconds; 100 ns is a unit, not effective resolution. "
               "Unresolved is not zero cost; no worker attribution, whole-stage extrapolation or FPS."}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("stage",type=Path);p.add_argument("physics",type=Path);p.add_argument("identity",type=Path)
    p.add_argument("--calibration",type=Path)
    a=p.parse_args()
    try:
        d=json.loads(text(a.identity,16384));cal=json.loads(text(a.calibration,16384)) if a.calibration else None
        print(json.dumps(join(text(a.stage,12000000),text(a.physics,4194304),d["identity"],d["phase"],cal),sort_keys=True))
    except (ValueError,KeyError,IndexError,AttributeError,TypeError,OSError):
        print('{"outcome":"unmeasurable","reason":"stage or physics evidence invalid"}')
        return 2
    return 0
if __name__=="__main__": raise SystemExit(main())
