#!/usr/bin/env python3
"""Fail-closed private selector world tape reducer; only reports intended evidence."""
from pathlib import Path
import math,re,struct,sys,json
H=struct.Struct("<8s32s4Iq")
R=struct.Struct("<qIi7I51I")
FOOT=b"DTDSELEN"
def need(ok,why):
    if not ok:raise ValueError(why)
def f(x):return struct.unpack("<f",struct.pack("<I",x))[0]
def T(v):
    return (1,0,0,0,0,1,0,0,0,0,1,0,*v,1)
def mul(a,b):
    return tuple(sum(a[4*i+k]*b[4*k+j] for k in range(4)) for i in range(4) for j in range(4))
def qualify(data,nonce,mode,expected_pid,expected_tid):
    need(re.fullmatch("[0-9a-f]{32}",nonce) and int(nonce,16)!=0,"nonce")
    need(len(data)>H.size and data[-8:]==FOOT,"unsealed")
    magic,n,p,t,count,m,hz=H.unpack_from(data)
    need(magic==b"DTDSEL01" and n==nonce.encode() and (p,t,m)==(expected_pid,expected_tid,mode) and
         p>0 and t>0 and mode in (0,1) and 0<hz<=10_000_000_000 and
         0<count<=1024 and len(data)==H.size+count*R.size+8,"header")
    result={"seek":{},"play":{}}
    last=0
    for z in range(count):
        q,play,frame,cursor,i,k,anchor,start,end,slot,*raw=R.unpack_from(data,H.size+z*R.size)
        need(q>0 and q>=last and play in (0,1) and i<1000 and k<=300 and
              slot==0 and anchor in (1,2) and start<=300 and end<=300,"row")
        last=q
        v=list(map(f,raw))
        need(all(math.isfinite(x) and abs(x)<1000 for x in v),"matrix")
        init,local,extra,bind=v[:16],v[16:32],v[32:48],v[48:51]
        want=mul(local,mul(T((0,-8,0)),mul(T(bind),extra)))
        need(all(abs(a-b)<1e-4 for a,b in zip(init,want)),"matrix composition")
        need(bind==([-3,8,0] if anchor==1 else [3,8,0]),"anchor geometry")
        need(abs(extra[12]-(0 if anchor==1 else 1.5))<1e-4,"anchor pose")
        now=f(cursor)*30
        if not play and frame in (10,11,12):
            cohort="seek"; tframe=frame
        elif play and math.isfinite(now) and any(j+.15<=now<=j+.85 for j in (10,11,12)):
            cohort="play"; tframe=math.floor(now)
            need(k==tframe+1,"wrong playback key cursor")
        else:
            continue
        expected=1+(tframe%2 if mode else 0)
        ranges=(tframe,tframe+1) if mode else (0,0)
        need(anchor==expected and (start,end)==ranges,"live selector/anchor state")
        result[cohort].setdefault(tframe,[]).append({"qpc":q,"x":init[12],"y":init[13],"z":init[14],"local":local})
    for c in result:
        need(set(result[c])=={10,11,12},"missing cohort sample")
        need(max(v["qpc"] for v in result[c][10])<min(v["qpc"] for v in result[c][11]) and
             max(v["qpc"] for v in result[c][11])<min(v["qpc"] for v in result[c][12]),"cohort chronology")
    need(max(v["qpc"] for seq in result["seek"].values() for v in seq)<
         min(v["qpc"] for seq in result["play"].values() for v in seq),"seek before playback required")
    return result
def compare(a,b):
    for j in (10,11,12):
        z=a["seek"][j][0];w=b["seek"][j][0]
        need(z["local"]==w["local"],"sibling local pose changed")
        need(abs((w["x"]-z["x"])-(7.5 if j==11 else 0))<1e-4 and
             abs(w["y"]-z["y"])<1e-4 and abs(w["z"]-z["z"])<1e-4,"sibling world translation")
    return {"qualified":True,"anchor_followed_in_exact_seek_and_contiguous_play":True,
            "alternate_exact_odd_subject_world_x_delta":7.5,
            "observed_routes":"owned stock external-parent branch; not CPU performance or rendered frame"}
def run(args):
    a,np,p,t,b,nq,u,v=args
    need(a!=b and np!=nq and p!=u,"need distinct siblings/nonces")
    def read(path):
        k=Path(path)
        need(k.is_file() and not k.is_symlink() and k.stat().st_size<=H.size+1024*R.size+8,"source bounds")
        return k.read_bytes()
    return compare(qualify(read(a),np,0,int(p),int(t)),
                   qualify(read(b),nq,1,int(u),int(v)))
if __name__=="__main__":print(json.dumps(run(sys.argv[1:]),allow_nan=False))
