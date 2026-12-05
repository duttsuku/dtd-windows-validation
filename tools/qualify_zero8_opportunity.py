#!/usr/bin/env python3
"""Qualified, bounded owned zero8 observation counts; not timing."""
import argparse, json, math, re, struct
from pathlib import Path
H=struct.Struct("<8s32s4Iq")
R=struct.Struct("<q17I")
END=b"DTDZ8END"
WANT=((4,31,32),(4,28,32),(32,27,28),(32,0,32),(256,0,1))
def need(ok,why):
    if not ok:raise ValueError(why)
def qualify(raw,nonce,pid,tid,mode,frequency,held_lo,held_hi):
    need(re.fullmatch("[0-9a-f]{32}",nonce) and int(nonce,16)!=0,"nonce")
    need(H.size+8<len(raw)<=H.size+1024*R.size+8 and raw[-8:]==END,"seal")
    m,v,observed_pid,observed_tid,obs_mode,n,hz=H.unpack_from(raw)
    need(m==b"DTDZ8OB1" and v==nonce.encode() and pid>0 and tid>0 and 0<=mode<=4 and
         (observed_pid,observed_tid,obs_mode,hz)==(pid,tid,mode,frequency) and
         0<hz<=1_000_000_000 and 0<n<=1024 and len(raw)==H.size+n*R.size+8 and
         0<held_lo<held_hi,"identity/shape")
    live,want_zero,want_heads=WANT[mode]
    seen=dict(pre=set(),post=set())
    clocks=[]; hold=[]; transitions=0; roles=[0,0]
    for j in range(n):
        t,c,role,band,*d=R.unpack_from(raw,H.size+j*R.size)
        need(t>0 and (not clocks or t>=clocks[-1]),"QPC order")
        clocks.append(t)
        if role==2:
            need(c==0 and band==0 and not any(d),"held is heartbeat only")
            if held_lo<=t<=held_hi:hold.append(t)
            continue
        need(role in (0,1) and band in (1,2,3) and not held_lo<=t<=held_hi,"pose role/held overlap")
        need(t<held_lo,"unexpected resumed activity")
        roles[role]+=1
        ntrack,full,tail,a,z,heads,term=d[:7]
        need((ntrack,full,tail)==(257,32,1) and not any(d[7:]) and
             z<=heads<=full and term<=a<=256,"track metric bounds")
        frame=struct.unpack("<f",struct.pack("<I",c))[0]*30
        lo,hi=((12,24),(38,46),(65,105))[band-1]
        need(math.isfinite(frame) and lo-.00001<=frame<=hi+.00001,"authored phase mismatch")
        if band==1:
            need((a,z,heads,term)==(256,0,1,0),"not actual dense pre-crossing")
            if role==0:seen["pre"].add(c)
        elif band==2:
            transitions+=term
            need(live<=a<=256,"terminal stock transitions inconsistent")
        else:
            need((a,z,heads,term)==(live,want_zero,want_heads,0),"post stock flags mismatch")
            if role==0:seen["post"].add(c)
    need(len(seen["pre"])>=3 and len(seen["post"])>=20 and transitions==256-live,"coverage/termination")
    need(len(hold)>=2 and hold[-1]-hold[0]>=hz//10,"held coverage")
    return dict(qualified=True,pose_calls_by_role=dict(final=roles[0],catchup=roles[1]),
        distinct_final_positions={k:len(v) for k,v in seen.items()},observed_crossing_terminals=transitions,
        held_heartbeats=len(hold),post_active_bones=live,post_complete_zero_groups=want_zero,
        post_failed_head_zero=want_heads-want_zero,potential_elided_index_iterations=7*want_zero,
        morph_scope="no morph tracks in owned fixture",inference="stock opportunity counts only, not CPU or FPS")
def main():
    q=argparse.ArgumentParser()
    q.add_argument("tape",type=Path)
    q.add_argument("nonce")
    for field in ("pid","tid","mode","frequency","held_lo","held_hi"):q.add_argument(field,type=int)
    a=q.parse_args()
    need(a.tape.is_file() and not a.tape.is_symlink() and a.tape.stat().st_size<=H.size+1024*R.size+8,"file bounds")
    print(json.dumps(qualify(a.tape.read_bytes(),a.nonce,a.pid,a.tid,a.mode,a.frequency,a.held_lo,a.held_hi),allow_nan=False))
if __name__=="__main__":main()
