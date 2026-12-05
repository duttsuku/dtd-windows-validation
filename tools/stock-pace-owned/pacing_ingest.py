"""Strict boundary adapter; input is local, owner-bound diagnostic output."""
from bisect import bisect_left
import csv
import io
from math import isfinite
import re
import struct
from collections import defaultdict
from pacing_reduce import require, interval, qpc
NUM = re.compile(r"(?:0|-?[1-9][0-9]{0,19})\Z")
COLS = "seq,kind,begin_qpc,end_qpc,a,b,c,d".split(",")
KINDS = frozenset(("frame","sleep","driver","scene","catchup","physics","present","dispatch","paint_driver"))

def integers(xs):
    require(all(NUM.fullmatch(x) for x in xs), "invalid native decimal")
    vals=tuple(int(x) for x in xs)
    require(all(-(1<<63)<=x<(1<<64) for x in vals), "native decimal range")
    return vals

def finite_f32(raw):
    require(0<=raw<(1<<32),"native float bits out of range")
    z=struct.unpack("<f",struct.pack("<I",raw))[0]
    require(isfinite(z),"native float is not finite")
    return z

def ingest(raw, owner, scheduler, *, settle_count=60, measure_count=601, common=None):
    require(type(raw) is str and 0<len(raw)<8_000_000 and raw.endswith("\n"), "unsealed native file")
    it=iter(csv.reader(io.StringIO(raw),strict=True))
    hdr=next(it,None); require(hdr and len(hdr)==10 and hdr[0]=="DTD_PACING_V2", "wrong native schema")
    pid,tid,freq,n,cap,overflow,error,birth,arm=integers(hdr[1:])
    require(0<n<=cap==16384 and overflow==error==0,"native tape integrity")
    require(1<=pid<(1<<32) and 1<=tid<(1<<32) and birth>0 and arm>=0,"invalid native owner")
    require((pid,tid,birth)==(owner["pid"],owner["ui_tid"],owner["birth_filetime"])
            and owner["normal_exit"] is True and owner["with_verified_exe_and_donor"] is True
            and owner["owned_single_play_without_seek_loop_reset"] is True,
            "runner/native identity mismatch")
    require(type(settle_count) is int and type(measure_count) is int and
            settle_count>=0 and 2<=measure_count<=1200,"invalid prespecified trim")
    ident=f"{pid}:{tid}@{birth}"
    require(next(it,None)==COLS,"wrong native columns")
    frames=defaultdict(lambda:defaultdict(list))
    opaque=[]
    counted=0
    for row in it:
        counted+=1
        require(len(row)==8 and row[1] in KINDS and counted<=cap,"wrong native row")
        kind=row[1]
        seq,start,end,a,b,c,d=integers(row[:1]+row[2:])
        interval(start,end)
        require(start>=arm and seq>=0,"native record outside arm")
        if kind in ("dispatch","paint_driver"):
            require(seq==0,"unexpected off-frame sequence")
            require(kind!="paint_driver" or (0<=a<=1200 and 0<=b<16 and c==d==0),
                    "invalid paint origin")
            opaque.append((start,end,kind,a))
            continue
        require(seq>0,"unowned driver origin")
        frames[seq][kind].append((start,end,a,b,c,d))
    require(counted==n,"truncated native record count")
    candidates=sorted(seq for seq,f in frames.items() if len(f["frame"])==1 and f["frame"][0][2]==1)
    if common is not None:
        require(common["identity"]==(pid,tid,birth) and common["qpc_hz"]==freq and
                len(common["rows"])==measure_count,"common V2 clock or generation mismatch")
        # Match actual device Present to the surrounding WinMain submission interval,
        # not millisecond coincidence, just one match of each owned frame or reject.
        spans=sorted((frames[q]["present"][0][0],frames[q]["present"][0][1],q)
                     for q in candidates if len(frames[q]["present"])==1 and len(frames[q]["driver"])==1)
        ends_for_join=[z[1] for z in spans]
        require(all(a[1]<=b[0] for a,b in zip(spans,spans[1:])),"ambiguous V2 Present spans")
        ids=[]
        for row in common["rows"]:
            tj=row["present_qpc"]
            j=bisect_left(ends_for_join,tj)
            require(j<len(spans) and spans[j][0]<=tj<=spans[j][1],"unmatched actual Present")
            q=spans[j][2]
            d0,d1,*_=frames[q]["driver"][0]
            require(d0<=row["begin_qpc"]<=tj<=row["end_qpc"]<=d1,"cross-source FrameDriver nesting")
            ids.append(q)
    else:
        # Portable observer only; a native claim additionally needs common above.
        require(len(candidates)>=settle_count+measure_count,"insufficient ordinary playback frames")
        ids=candidates[settle_count:settle_count+measure_count]
    require(ids==list(range(ids[0],ids[0]+len(ids))),"nonordinary or repeated frame in selected interval")
    ends=[]; phases=[]; prev_frame_end=None
    prior_position=None; first_cursor=None; last_cursor=None
    for i,seq in enumerate(ids):
        f=frames[seq]
        require(all(len(f[k])==1 for k in ("frame","driver","present","scene","catchup","physics")),
                "ambiguous ordinary frame")
        start,end,*_=f["frame"][0]
        d0,d1,*_=f["driver"][0]
        p0,p1,hr,route,*_=f["present"][0]
        c0,c1,*_=f["scene"][0]
        u0,u1,pre_bits,post_bits,pre_frame,post_frame=f["catchup"][0]
        g0,g1,*_=f["physics"][0]
        require(start<=d0<=c0<=c1<=u0<=u1<=g0<=g1<=p0<p1<=d1<=end and hr==route==0,
                "failed/nonordinary Present or wrong exclusive phase order")
        require(prev_frame_end is None or prev_frame_end<=start,"interleaved frame envelope")
        prev_frame_end=end
        pre,post=finite_f32(pre_bits),finite_f32(post_bits)
        require(0<=pre<=post and 0<=pre_frame<=post_frame and
                (prior_position is None or (pre,pre_frame)==prior_position),
                "backwards or discontinuous native playback cursor")
        if first_cursor is None:first_cursor=pre
        last_cursor=post
        prior_position=post,post_frame
        ends.append(p1)
        for kind in ("scene","catchup","physics","present","sleep"):
            spans=f[kind]
            require(len(spans)<=1,"ambiguous phase")
            if not spans:continue
            x,y,a,*_=spans[0]
            if kind=="sleep": require(start<=x<=y<=d0 and 0<=a<=1000,"Sleep outside ordinary envelope")
            else:require(d0<=x<=y<=p1,"phase outside driver envelope")
            if i and y>x:
                phases.append({"kind":kind,"start":x,"end":y,"ui_birth_tid":ident,
                               **({"requested_ms":a} if kind=="sleep" else {})})
    require(first_cursor is not None and last_cursor>first_cursor,"no native playback progression")
    owners=set(ids)
    require(not any((kind=="paint_driver" and msg in owners) or
                    ((kind=="paint_driver" or msg==0x000F) and x<ends[-1] and y>=ends[0])
                    for x,y,kind,msg in opaque),
            "WM_PAINT or actual off-frame paint driver inside ordinary measurement")
    return {"qpc_hz":freq,"sealed":True,"lost":0,"overflow":0,"ui_birth_tid":ident,
            "ordinary_success_present_ends":ends,"exclusive_spans":phases,"scheduler":scheduler,
            "motion_progress_seconds":last_cursor-first_cursor,
            "independent_stock_draw_joined":common is not None}
