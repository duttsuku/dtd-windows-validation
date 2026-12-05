#!/usr/bin/env python3
"""Sealed selector epoch reducer. No unbound seek rows or arbitrary first/last selection."""
import json,math,pathlib,re,struct,sys
H=struct.Struct("<8s32s4Iq")
R=struct.Struct("<qqIIi7I58I")
FOOT=b"DTDSELEN"
FRAMES=(10,10,11,11,12,12,6)
HOLD_BITS=(0x3e000000,0x3e800000,0,0,0,0,0x3f800000)
def need(ok,label):
    if not ok: raise ValueError(label)
def f(x):return struct.unpack("<f",struct.pack("<I",x))[0]
def T(v):return (1,0,0,0,0,1,0,0,0,0,1,0,*v,1)
def mul(a,b):return tuple(sum(a[4*i+k]*b[4*k+j] for k in range(4)) for i in range(4) for j in range(4))
def qualify(data,nonce,mode,pid,tid,scope):
    need(re.fullmatch("[0-9a-f]{32}",nonce) and int(nonce,16)!=0,"nonce")
    need(H.size+8<len(data)<=H.size+1024*R.size+8 and data[-8:]==FOOT,"unsealed or oversized")
    magic,n,p,t,count,m,hz=H.unpack_from(data)
    need(magic==b"DTDSEL02" and n==nonce.encode() and (p,t,m)==(pid,tid,mode) and
         p>0 and t>0 and mode in (0,1) and 0<hz<=10_000_000_000 and
         0<count<=1024 and len(data)==H.size+count*R.size+8,"header")
    need(type(scope) is dict and set(scope)=={"frequency","pid","tid","commands"} and
         (p,t,hz)==(scope["pid"],scope["tid"],scope["frequency"]),"seek receipt identity")
    commands=scope["commands"]
    need(type(commands) is list and len(commands)==len(FRAMES),"missing native seek envelopes")
    for i,c in enumerate(commands):
        need(type(c) is dict and set(c)=={"frame","q0","q1"} and type(c["frame"]) is int and
             c["frame"]==FRAMES[i] and all(type(c[k]) is int for k in ("q0","q1")) and
             0<c["q0"]<c["q1"] and c["q1"]-c["q0"]<3*hz and
             (not i or commands[i-1]["q1"]<c["q0"]),"seek receipt scope")
    seek={j:[] for j in (10,11,12)}
    playrows={j:[] for j in (10,11,12)}
    markers={}; post_echo=set(); last_q=0; last_seq=0
    for z in range(count):
        q,mark,seq,play,frame,cursor,i,k,anchor,start,end,slot,*raw=R.unpack_from(data,H.size+z*R.size)
        need(1<=seq<=7 and seq>=last_seq and 0<mark<q and q>=last_q and
             play in (0,1) and i<1000 and k<=300 and slot==0 and anchor in (1,2) and
             start<=300 and end<=300 and ((play==1)==(seq==7)),"row")
        last_q,last_seq=q,seq
        c=commands[seq-1]
        need(c["q0"]<=mark<=c["q1"] and markers.setdefault(seq,mark)==mark,"native marker identity")
        if seq<=6:
            need(frame==c["frame"],"wrong world frame for its seek epoch")
            if q>=commands[seq]["q0"]:continue # incidental pre-marker redraw of preceding epoch, never scores
            phase=seek; tframe=frame
            if q>c["q1"]:post_echo.add(seq)
        else:
            need(q>c["q1"],"play before end of held seek")
            now=f(cursor)*30
            if not math.isfinite(now) or not any(j+.15<=now<=j+.85 for j in (10,11,12)):
                continue
            phase=playrows; tframe=math.floor(now)
            need(k==tframe+1,"wrong playback key cursor")
        v=list(map(f,raw[:51]))
        need(all(math.isfinite(x) and abs(x)<1000 for x in v),"matrix")
        init,local,extra,bind=v[:16],v[16:32],v[32:48],v[48:51]
        want=mul(local,mul(T((0,-8,0)),mul(T(bind),extra)))
        need(all(abs(a-b)<1e-4 for a,b in zip(init,want)),"matrix composition")
        need(bind==([-3,8,0] if anchor==1 else [3,8,0]),"anchor geometry")
        need(abs(extra[12]-(0 if anchor==1 else 1.5))<1e-4,"anchor pose")
        need(tuple(raw[51:58])==HOLD_BITS,"wrong authored raw Follow pose")
        need(anchor==1+(tframe%2 if mode else 0) and
             (start,end)==((tframe,tframe+1) if mode else (0,0)),"live selector or anchor state")
        phase[tframe].append(dict(qpc=q,x=init[12],y=init[13],z=init[14],
                                  local=tuple(raw[16:32]),ay=extra[13]))
    need(set(markers)==set(range(1,8)) and post_echo==set(range(1,7)),"missing post-echo world epoch")
    for phase in (seek,playrows):
        need(all(phase[j] for j in (10,11,12)),"missing owned cohort")
        need(max(v["qpc"] for v in phase[10])<min(v["qpc"] for v in phase[11]) and
             max(v["qpc"] for v in phase[11])<min(v["qpc"] for v in phase[12]),"cohort chronology")
        # Even phases both use AnchorA in both fixtures. Require its native Y to move.
        need(min(v["ay"] for v in phase[12])-max(v["ay"] for v in phase[10])>1e-4,
             "target anchor did not move in its own cohort")
    return {"seek":seek,"play":playrows}
def compare(a,b):
    rows=[r for s in (a,b) for cohort in ("seek","play") for j in (10,11,12) for r in s[cohort][j]]
    need(rows and all(x["local"]==rows[0]["local"] for x in rows),"sibling local pose changed")
    for j in (10,11,12):
        for u in a["seek"][j]:
            for v in b["seek"][j]:
                need(abs(v["x"]-u["x"]-(7.5 if j==11 else 0))<1e-4 and
                     abs(v["y"]-u["y"])<1e-4 and abs(v["z"]-u["z"])<1e-4,"sibling world translation")
    return {"qualified":True,"native_seek_world_epochs":6,"target_anchor_moves":True,
            "alternate_exact_odd_subject_world_x_delta":7.5,
            "evidence":"stopped seek world and active playback world state; not render, performance, or playback scheduler trace"}
def run(args):
    a,np,p,t,sa,b,nq,u,v,sb=args
    need(a!=b and np!=nq and p!=u,"need distinct siblings")
    def read(path,cap):
        k=pathlib.Path(path)
        need(k.is_file() and not k.is_symlink() and k.stat().st_size<=cap,"receipt file bounds")
        return k.read_bytes()
    def owned(path,nonce,pid,tid,scope,mode):
        return qualify(read(path,H.size+1024*R.size+8),nonce,mode,int(pid),int(tid),json.loads(read(scope,8192)))
    return compare(owned(a,np,p,t,sa,0),owned(b,nq,u,v,sb,1))
if __name__=="__main__":
    try: print(json.dumps(run(sys.argv[1:]),allow_nan=False))
    except (ValueError,TypeError,KeyError,IndexError,OSError,struct.error) as e:
        s=str(e)
        if not re.fullmatch("[a-zA-Z0-9 _-]{1,75}",s):s="invalid receipt"
        print(json.dumps({"qualified":False,"reason":s}))
        sys.exit(2)
