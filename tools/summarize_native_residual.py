"""Strictly parse runner-local observer evidence and emit safe aggregates."""
import argparse
import re
from pathlib import Path
import json


class Invalid(ValueError): pass


def read_uint(raw,bits=64):
    if not raw.isascii() or not raw.isdecimal() or len(raw)>20:
        raise Invalid("non-integer field")
    x=int(raw)
    if x>=1<<bits: raise Invalid("integer out of range")
    return x


def flag(raw):
    if raw not in ("0","1"): raise Invalid("invalid boolean field")
    return raw=="1"


def floating_bits(raw):
    if not re.fullmatch("[0-9a-f]{8}",raw):
        raise Invalid("bad float bits")
    val=int(raw,16)
    if val & 0x7f800000==0x7f800000:
        raise Invalid("unexpected nonfinite fixture input")
    return val


def summarize(text, expected_nonce, expected_pid, expected_tid, phase=None):
    if len(text)>4*1024*1024 or "\x00" in text:
        raise Invalid("bad report size")
    rows=text.splitlines()
    if len(rows)<3 or rows[-1]!="END": raise Invalid("missing native completion seal")
    h=rows[0].split(",")
    if len(h)!=11 or h[0]!="DTD_PHYS/1" or not re.fullmatch("[0-9a-f]{32}",h[1]) or not int(h[1],16):
        raise Invalid("unknown report")
    pid,tid=[read_uint(z,32) for z in h[2:4]]
    if h[1]!=expected_nonce or not pid or pid!=expected_pid or not tid or tid!=expected_tid:
        raise Invalid("report not from owned launch")
    freq,q0,q1=map(read_uint,h[4:7])
    cpu_valid=flag(h[7])
    cpu=read_uint(h[8])
    size=read_uint(h[9],32)
    if flag(h[10]) or not freq or not 0<q0<q1 or not 0<size<=16384 or size!=len(rows)-2:
        raise Invalid("tape incomplete or overflowed")
    if not cpu_valid and cpu:
        raise Invalid("CPU validity conflict")
    if phase is None:
        start,end,playing=q0,q1,None
    else:
        if type(phase.get("playing")) is not bool or type(phase.get("frequency")) is not int or phase["frequency"]!=freq:
            raise Invalid("bad independent phase")
        start,end,playing=phase.get("begin"),phase.get("end"),phase["playing"]
        if type(start) is not int or type(end) is not int or not q0<=start<end<=q1:
            raise Invalid("phase is outside capture")
    out={"complete_frames":0,"edge_frames":0,"api_calls":0,"actual_substeps":0,
         "morph_calls":0,"morph_recalculations":0,"morph_direct_accumulations":0,
         "morph_input_changes_observed":False,"morph_guard_open_frames":0}
    bullet_complete=True
    morph_complete=True
    last_frame_end=q0
    last_bits=None
    for seq,line in enumerate(rows[1:-1],1):
        f=line.split(",")
        if len(f)!=20 or f[0]!="F" or read_uint(f[1])!=seq:
            raise Invalid("missing or repeated frame")
        begin,stop=map(read_uint,f[2:4])
        if not last_frame_end<=begin<stop<=q1:
            raise Invalid("bad frame bracket")
        last_frame_end=stop
        complete=flag(f[4]); replay=flag(f[5]); mode=read_uint(f[6],8)
        b_available=flag(f[7]); api,substeps=(read_uint(z,16) for z in f[8:10])
        m_available=flag(f[10]); epochs=tuple(map(read_uint,f[11:13]))
        bits=tuple(map(floating_bits,f[13:15])); changed=flag(f[15])
        calls,recalc,resets,direct=(read_uint(z,16) for z in f[16:20])
        if not complete and (b_available or m_available):
            raise Invalid("capability from incomplete frame")
        if (not b_available and (api or substeps)) or substeps>10*api:
            raise Invalid("impossible Bullet counter")
        if m_available:
            if epochs!=(1,1) or not direct<=recalc<=calls or recalc!=resets or (recalc and mode!=2):
                raise Invalid("outside sole owned fixture contract")
            if not changed and bits[0]!=bits[1]: raise Invalid("morph input transition unmarked")
        elif any((*epochs,*bits,changed,calls,recalc,resets,direct)):
            # A producer may retain a malformed ineligible witness in memory,
            # but it must zero the outward record when marking it unavailable.
            raise Invalid("unavailable fixture exported raw state")
        if stop<=start or begin>=end:
            continue
        if not complete or (playing is not None and replay!=playing):
            raise Invalid("incomplete or out-of-phase intersecting frame")
        if m_available:
            out["morph_input_changes_observed"] |= changed or (last_bits is not None and last_bits!=bits[0])
            last_bits=bits[1]
        if begin<start or stop>end:
            out["edge_frames"]+=1
            continue
        out["complete_frames"]+=1
        bullet_complete &= b_available
        morph_complete &= m_available
        if b_available:
            out["api_calls"]+=api
            out["actual_substeps"]+=substeps
        if m_available:
            out["morph_calls"]+=calls
            out["morph_recalculations"]+=recalc
            out["morph_direct_accumulations"]+=direct
            out["morph_guard_open_frames"]+=mode==2
    if out["complete_frames"]<2: raise Invalid("too few complete frames")
    if not bullet_complete:
        for k in ("api_calls","actual_substeps"): out[k]=None
    if not morph_complete:
        for k in ("morph_calls","morph_recalculations","morph_direct_accumulations",
                  "morph_input_changes_observed","morph_guard_open_frames"): out[k]=None
    out.update(source="owned native Windows diagnostic capture", bullet_counts_available=bullet_complete,
               morph_counts_available=morph_complete,recorded_run_ui_cpu_seconds=cpu/1e7 if cpu_valid else None,
               recorded_run_wall_seconds=(q1-q0)/freq,selected_window_wall_seconds=(end-start)/freq,
               ui_cpu_scope="recorded run including messages and control transitions, not selected phase or stage",
               displayed_fps=None)
    return out


def main():
    p=argparse.ArgumentParser()
    p.add_argument("report",type=Path)
    p.add_argument("--nonce",required=True);p.add_argument("--pid",type=int,required=True);p.add_argument("--tid",type=int,required=True)
    p.add_argument("--phase-json",type=Path)
    p.add_argument("--source",choices=("windows","linux-shim"),default="windows")
    x=p.parse_args()
    try:
        with x.report.open(encoding="ascii") as h:
            text=h.read(4*1024*1024+1)
        phase=json.loads(x.phase_json.read_text(encoding="ascii")) if x.phase_json else None
        result=summarize(text,x.nonce,x.pid,x.tid,phase)
        if x.source=="linux-shim": result["source"]="isolated Linux child, real Bullet and host CPU clock, mocked DTD UI and bone arithmetic"
        print(json.dumps(result,sort_keys=True))
    except (OSError,ValueError,AttributeError,TypeError):
        print('{"outcome":"unmeasurable","reason":"invalid native capture"}')
        return 2
    return 0

if __name__=="__main__": raise SystemExit(main())
