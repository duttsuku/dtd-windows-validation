"""Privacy-bounded parser: marks produce a private command range; profiles output aggregates only."""
import argparse, json, re, sys
from decimal import Decimal as D, ROUND_FLOOR, ROUND_CEILING
from pathlib import Path

TOKEN=re.compile(r"[0-9a-f]{32}\Z")
ROW=re.compile(r'^\s*"?MikuDanceStudio(?:\.exe)?\s+\(([0-9]{1,10})\)"?\s*,\s*([0-9]{1,15})\s*,\s*([0-9]{1,3}(?:\.[0-9]{1,8})?)\s*,\s*(.{1,2048}?)\s*$',re.I)
BUCKETS={"vcomp140.dll":"vcomp","d3d10warp.dll":"warp","d3d12warp.dll":"warp",
         "d3d9.dll":"d3d9","d3d9on12.dll":"d3d9","ntdll.dll":"ntdll"}

def clock(lines,token,marks,start,stop,hz):
    if not TOKEN.fullmatch(token) or len(marks)!=4 or not 1<=hz<=10**10: raise ValueError
    if not marks[1][1]<start<stop<marks[2][0]: raise ValueError
    origin=marks[0][0]
    us=lambda t:D(t-origin)*1000000/hz
    if any(a<=0 or b<=a or us(b)-us(a)>250000 or i and a<=marks[i-1][1]
           for i,(a,b) in enumerate(marks)): raise ValueError
    rx=re.compile(r'^\s*[^,]+,\s*([0-9]{1,20}(?:\.[0-9]{1,8})?)\s*,.*[ ,"]dtd-'+token+r'-([1-4])(?=[ ,"]|$)')
    times=[set() for _ in marks]
    for line in lines:
        if token not in line: continue
        m=rx.match(line)
        if m:
            slot=times[int(m[2])-1]
            slot.add(D(m[1]))
            if len(slot)>32: raise ValueError
    if not all(times): raise ValueError
    answers=[]
    for scale in (1,1000):
        bands=[(D("-Infinity"),D("Infinity"))]
        for (a,b),group in zip(marks,times):
            pairs=sorted((max(lo,t*scale-us(b)-1000),min(hi,t*scale-us(a)+1000))
                         for lo,hi in bands for t in group)
            bands=[]
            for lo,hi in pairs:
                if lo>hi: continue
                if bands and lo<=bands[-1][1]:
                    bands[-1]=(bands[-1][0],max(hi,bands[-1][1]))
                else: bands.append((lo,hi))
            if not 0<len(bands)<=32: break
        else: answers.extend(bands)
    if len(answers)!=1 or answers[0][1]-answers[0][0]>250000: raise ValueError
    a,b=answers[0]
    low=int((us(start)+b+100000).to_integral_value(rounding=ROUND_CEILING))
    high=int((us(stop)+a-100000).to_integral_value(rounding=ROUND_FLOOR))
    if low<0 or high-low<8000000: raise ValueError
    return {"begin_us":low,"end_us":high}

def scoped(lines,pid):
    if not 0<pid<=4294967295: raise ValueError
    bins=dict.fromkeys(("vcomp","warp","d3d9","ntdll","unknown"),0)
    seen=set()
    for line in lines:
        r=ROW.fullmatch(line)
        if not r or int(r[1])!=pid: continue
        weight=int(r[2]); pct=D(r[3])
        name=re.split(r'[\\/]',r[4].strip('"'))[-1].casefold()
        if name in seen or pct>100: raise ValueError
        seen.add(name)
        bins[BUCKETS.get(name,"unknown")]+=weight
    if not 0<sum(bins.values())<=10**15: raise ValueError
    return {"status":"coarse_scoped_module_weights","weights":bins,"total_weight":sum(bins.values())}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    modes=p.add_subparsers(dest="mode",required=True)
    m=modes.add_parser("marks")
    m.add_argument("dump",type=Path);m.add_argument("token");m.add_argument("hz",type=int)
    m.add_argument("start",type=int);m.add_argument("stop",type=int);m.add_argument("bounds",nargs=8,type=int)
    t=modes.add_parser("profile");t.add_argument("pid",type=int)
    args=p.parse_args()
    try:
        if args.mode=="profile": out=scoped(sys.stdin,args.pid)
        else:
            if not 0<args.dump.stat().st_size<=268435456: raise ValueError
            with args.dump.open(encoding="utf-8-sig",errors="replace") as lines:
                out=clock(lines,args.token,list(zip(args.bounds[::2],args.bounds[1::2])),args.start,args.stop,args.hz)
    except (ValueError,OSError): print('{"status":"unverified_coarse_profile"}');return 2
    print(json.dumps(out,separators=(",",":")))
    return 0
if __name__=="__main__":raise SystemExit(main())
