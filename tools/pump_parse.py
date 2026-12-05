"""Sanitize pump_v1 aggregate buckets joined to independently observed Windows QPC."""
import argparse,json,math,re
from pathlib import Path

U64=(1<<64)-1
I63=(1<<63)-1
FIELD=("i","begin","end","partial","cpu_valid","user100ns","kernel100ns","loops","queued",
       "paint","timer","mouse","quit","sleep_calls","sleep_zero","driver_pump","driver_paint",
       "gate_open","gate_closed","playing","stopped","dispatch_wall","sleep_wall","driver_wall")
COUNTERS=FIELD[7:21]
SEMANTICS={"ray-off-stopped":False,"ray-off-play-a":True,"ray-off-play-b":True,
           "idle-stable":False,"paused":False,"playing":True}

class Invalid(ValueError): pass
def req(v,why):
    if not v: raise Invalid(why)
def integer(value,maxi,what):
    req(type(value) is int and 0<=value<=maxi,what)
    return value
def number(raw):
    req(bool(re.fullmatch(r"[0-9]{1,20}",raw)),"invalid pump field")
    return integer(int(raw),U64,"integer overflow")
def unique(ps):
    out={}
    for k,v in ps:
        req(k not in out,"duplicate window metadata key")
        out[k]=v
    return out
def decode(s):
    lines=s.splitlines()
    req(3<=len(lines)<=130 and s.endswith(("\r","\n")),"missing/truncated/outsize pump tape")
    h=lines[0].split(",")
    req(len(h)==7 and h[0]=="pump_v1","unrecognized pump tape")
    pid,tid,hz,invalid,detail,n=map(number,h[1:])
    req(0<pid<=0xffffffff and 0<tid<=0xffffffff and 0<hz<=I63,"invalid identity/frequency")
    req(invalid==0 and detail in (0,1),"capture invalid, overflowed, or incomplete")
    req(n==len(lines)-2 and lines[-1]==f"end,{n}","record count or footer mismatch")
    rows=[];prev=None
    for i,line in enumerate(lines[1:-1]):
        fields=line.split(",")
        req(len(fields)==len(FIELD),"malformed pump bucket")
        r=dict(zip(FIELD,map(number,fields)))
        b,e,p,v=(r[x] for x in ("begin","end","partial","cpu_valid"))
        req(r["i"]==i and 0<b<e<=I63 and (prev is None or prev==b),"bucket gap/order/QPC invalid")
        req(p in (0,1) and v in (0,1) and (not p or i==n-1),"invalid bucket flags")
        req(p or e-b>=hz,"a full bucket is shorter than its configured interval")
        req(v or r["user100ns"]==r["kernel100ns"]==0,"invalid CPU bucket has numbers")
        req(r["loops"]==r["playing"]+r["stopped"]==r["queued"]+r["driver_pump"],"loop counters disagree")
        req(r["paint"]+r["timer"]+r["mouse"]+r["quit"]<=r["queued"] and r["sleep_zero"]<=r["sleep_calls"]<=r["driver_pump"],"message/sleep counters disagree")
        req(r["gate_open"]+r["gate_closed"]==r["driver_pump"]+r["driver_paint"],"frame/gate counters disagree")
        tw=sum(r[x] for x in FIELD[-3:])
        req((detail or tw==0) and tw<=e-b,"wall scopes overlap or are not enabled")
        rows.append(r);prev=e
    return pid,tid,hz,bool(detail),rows

def summarize(decoded,w,min_buckets=3,min_coverage=.5):
    pid,tid,hz,detail,rows=decoded
    req(type(w) is dict and (w.get("pid"),w.get("window_tid"),w.get("frequency"))==(pid,tid,hz),
        "independent PID/UI TID/QPC mismatch")
    for x in ("pid","window_tid","frequency"):
        integer(w.get(x),I63,"noninteger window identity")
    a,b=(integer(w.get(k),I63,"invalid QPC bounds") for k in ("inner_begin","inner_end"))
    req(rows[0]["begin"]<=a<b<=rows[-1]["end"],"capture does not bracket window")
    label=w.get("label")
    req(type(label) is str and label in SEMANTICS,"unknown independent stable phase")
    actual=SEMANTICS[label]
    full=[r for r in rows if not r["partial"] and a<=r["begin"] and r["end"]<=b]
    req(len(full)>=min_buckets,"insufficient complete buckets inside stable phase")
    covered=sum(r["end"]-r["begin"] for r in full)
    req(covered >= (b-a)*min_coverage,"insufficient complete bucket coverage")
    wrong="stopped" if actual else "playing"
    req(all(r[wrong]==0 and r["loops"]>0 for r in full),"playback drift or no observed loops in selected bucket")
    total={key:sum(r[key] for r in full) for key in COUNTERS}
    sec=covered/hz
    valid=sum(r["cpu_valid"] for r in full)
    cpu=None
    why=None
    if valid!=len(full):
        why="some full buckets lack GetThreadTimes (not zero)"
    else:
        u=sum(r["user100ns"] for r in full)/1e7
        k=sum(r["kernel100ns"] for r in full)/1e7
        if u+k>sec+.05:
            why="UI CPU exceeds bucket wall beyond accounting tolerance"
        else:
            cpu={"user_s":u,"kernel_s":k,"logical_cpu_equivalent":(u+k)/sec}
    walls={k:sum(r[k] for r in full)/hz for k in FIELD[-3:]} if detail else None
    return {"phase":label,"window_s":(b-a)/hz,"covered_s":sec,"complete_buckets":len(full),
            "counts":total,"counts_per_covered_second":{k:v/sec for k,v in total.items()},
            "ui_thread_cpu":cpu,"cpu_complete_buckets":valid,"ui_cpu_missing_reason":why,
            "qpc_wall_s":walls,"wall_missing_reason":None if detail else "scope detail disabled",
            "interpretation":"Queued WinMain messages only (not all WndProc arrivals); paint-origin FrameDriver is counted but not timed again. UI CPU is aggregate, not assigned to wall spans."}
def self_test():
    def wire(cpu=True,detail=True,invalid=0,play=0):
        ls=[]
        for i in range(6):
            b=100+i*100;e=b+100
            vals=(i,b,e,0,int(cpu),300000 if cpu else 0,100000 if cpu else 0,10,2,1,0,1,0,
                  2,1,8,1,7,2,play,10-play,10 if detail else 0,2 if detail else 0,20 if detail else 0)
            ls.append(",".join(map(str,vals)))
        return f"pump_v1,7,42,100,{invalid},{int(detail)},6\n"+"\n".join(ls)+"\nend,6\n"
    w=dict(pid=7,window_tid=42,frequency=100,inner_begin=150,inner_end=650,label="ray-off-stopped")
    r=summarize(decode(wire()),w)
    assert r["complete_buckets"]==4 and r["covered_s"]==4 and r["counts"]["driver_paint"]==4
    assert math.isclose(r["ui_thread_cpu"]["logical_cpu_equivalent"],.04)
    assert r["qpc_wall_s"]["driver_wall"]==.8
    r=summarize(decode(wire(cpu=False,detail=False)),w)
    assert r["ui_thread_cpu"] is None and r["qpc_wall_s"] is None and r["counts"]["loops"]==40
    for s,x in [(wire(invalid=1),w),(wire(play=1),w),(wire().replace("end,6","end,7"),w),
                (wire().replace("2,300,400","2,301,400"),w),(wire(),dict(w,pid=9)),
                (wire(),dict(w,inner_begin=310,inner_end=450)),(wire(),dict(w,inner_end=777))]:
        try:summarize(decode(s),x)
        except Invalid:pass
        else:raise AssertionError("bad tape or window accepted")
    print("PASS: exact pump tape, stable-window join, CPU+wall units, optional missing and seven bad shapes")
def cli():
    p=argparse.ArgumentParser()
    p.add_argument("--tape",type=Path)
    p.add_argument("--window",type=Path)
    p.add_argument("--self-test",action="store_true")
    a=p.parse_args()
    if a.self_test:return self_test()
    try:
        req(a.tape and a.window,"both pump tape and independent window required")
        req(a.tape.stat().st_size<=128*1024 and a.window.stat().st_size<=512*1024,"input exceeds bounded size")
        window=json.loads(a.window.read_text(encoding="utf-8-sig"),object_pairs_hook=unique)
        out=summarize(decode(a.tape.read_text(encoding="utf-8-sig")),window)
    except (ValueError,OSError,AttributeError,TypeError) as e:
        print(json.dumps({"outcome":"unmeasurable","reason":str(e)}))
        raise SystemExit(2)
    print(json.dumps(out,sort_keys=True))
if __name__=="__main__":cli()
