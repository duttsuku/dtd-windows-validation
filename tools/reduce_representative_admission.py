#!/usr/bin/env python3
"""Private sealed Windows 24k representative admission/GUI reducer; no timing."""
from pathlib import Path
import hashlib,json,os,re,struct,sys
PIN="dac9059affd2eea8f47a1fa3308adf015aec568193d798c0299a76e0b0a5abae"
WIRE=struct.Struct("<8s32s32s10I9q")
BE=2664054
FINAL=2726474
BODY={"scope","exe_sha","fixture_sha","seed_sha","clock_frequency","arms","seed_probe"}
ARM={"pid","tid","birth","frequency","reopened_frame","initial_undo","initial_redo",
     "undo_redo_followup","action","exit_end","visible","mode","nonce"}
ACTION={"begin","ready","actual_frame"}
VIZ={"early_lift","early_goal","late_lift","late_goal"}
PROBE=set("pid tid birth frequency begin end exit_end reopened_frame initial_undo initial_redo post_undo post_redo seed_lift seed_goal exit_kind".split())
def need(ok,label):
    if not ok:raise ValueError(label)
def no_duplicates(pairs):
    found={}
    for k,v in pairs:
        need(k not in found,"duplicate_metadata")
        found[k]=v
    return found
def positive(x):
    return type(x) is int and 0<x<1<<63
def path_read(p,size):
    need(not p.is_symlink() and p.is_file() and p.parent.resolve()==p.resolve().parent,"private_file_scope")
    with p.open("rb") as f:
        a=os.fstat(f.fileno())
        value=f.read(size+1)
        z=os.fstat(f.fileno())
    need(0<len(value)<=size and len(value)==z.st_size==a.st_size and a.st_mtime_ns==z.st_mtime_ns,"sealed_file_changed")
    return value
def hfile(p,maximum):
    need(not p.is_symlink() and p.is_file() and p.parent.resolve()==p.resolve().parent,"private_file_scope")
    with p.open("rb") as f:
        a=os.fstat(f.fileno())
        need(0<a.st_size<=maximum,"sealed_file_size")
        h=hashlib.sha256()
        n=0
        for data in iter(lambda:f.read(1<<20),b""):
            n+=len(data)
            need(n<=a.st_size,"sealed_file_changed")
            h.update(data)
        z=os.fstat(f.fileno())
    need(n==a.st_size==z.st_size and a.st_mtime_ns==z.st_mtime_ns,"sealed_file_changed")
    return h.hexdigest()
def good_goal(r,on):
    return type(r) is dict and set(r)=={"visible","goal_on"} and r["visible"] is True and r["goal_on"] is on
def good_lift(x,v):
    return type(x) in (int,float) and abs(x-v)<=.00051
def observe(raw,c,mode,hz):
    need(len(raw)==192 and raw.endswith(b"DTDVGEND"),"sealed_route_shape")
    m,n,d,pid,tid,req,prepared,engaged,reason,ordinal,declared,decoded,independent,hz2,start,end,pre,prep,commit,bone,close,size=WIRE.unpack_from(raw)
    need(m==b"DTDVGN01" and n==c["nonce"].encode("ascii") and d.hex()==PIN,"native_route_ownership")
    need((pid,tid,hz2,req)==(c["pid"],c["tid"],hz,mode),"native_route_process_or_mode")
    a=c["action"]
    need(a["begin"]<=start<=end<=a["ready"],"native_route_outside_gui_action")
    need((pre,prep,bone,close,size,declared)==(54,54,BE,FINAL,FINAL,24000),"native_route_wrong_file_or_cursor")
    if mode:
        need((prepared,engaged,reason,ordinal,decoded,independent,commit)==(1,1,0,0xffffffff,24000,FINAL,BE),"representative_snapshot_not_admitted")
    else:
        need((prepared,engaged,reason,ordinal,decoded,independent,commit)==(0,0,0,0xffffffff,0,0,54),"representative_stock_control_not_off")
def reduce(m,fetch):
    need(type(m) is dict and set(m)==BODY and m["scope"]=="representative_admission_only","admission_manifest_scope")
    need(m["fixture_sha"]==PIN and all(re.fullmatch("[0-9a-f]{64}",m[k]) for k in ("exe_sha","seed_sha")),"admission_input_pins")
    hz=m["clock_frequency"];need(positive(hz),"admission_clock")
    need(type(m["arms"]) is dict and set(m["arms"])=={"off","on"},"admission_arm_set")
    seed=m['seed_probe']
    need(type(seed) is dict and set(seed)==PROBE and
         all(positive(seed[k]) for k in ('pid','tid','birth','begin','end','exit_end')) and seed['frequency']==hz and
         seed['begin']<seed['end']<seed['exit_end'] and seed['reopened_frame']==37 and
         seed['initial_undo'] is False and seed['initial_redo'] is False and
         type(seed['post_undo']) is bool and type(seed['post_redo']) is bool and
         seed['exit_kind'] in ('clean_exit','owned_dirty_discard') and
         good_lift(seed['seed_lift'],.875) and good_goal(seed['seed_goal'],False),'admission_seed_readback')
    last=seed['exit_end'];birth=seed['birth'];seen=set();pids={(seed['pid'],birth)}
    for mode,arm in enumerate(("off","on")):
        c=m["arms"][arm]
        need(type(c) is dict and set(c)==ARM and type(c["mode"]) is int and c["mode"]==mode,"admission_arm_shape")
        need(all(positive(c[k]) for k in ("pid","tid","birth","exit_end")) and c["frequency"]==hz,"admission_arm_identity")
        need((c["pid"],c["birth"]) not in pids and re.fullmatch("[0-9a-f]{32}",c["nonce"]) and c["nonce"] not in seen,"admission_arm_not_fresh")
        need(c['birth']>birth,'admission_arm_not_fresh')
        birth=c['birth'];pids.add((c['pid'],birth));seen.add(c['nonce'])
        a=c["action"]
        need(type(a) is dict and set(a)==ACTION and all(positive(a[k]) for k in ACTION) and
             last<a["begin"]<a["ready"]<c["exit_end"] and a["actual_frame"]==41,"admission_real_ui_action")
        last=c["exit_end"]
        need(c["reopened_frame"]==37 and c["initial_undo"] is False and c["initial_redo"] is False and c["undo_redo_followup"] is True,"admission_real_history")
        v=c["visible"]
        need(type(v) is dict and set(v)==VIZ and
             good_lift(v["early_lift"],.625) and good_goal(v["early_goal"],True) and
             good_lift(v["late_lift"],.875) and good_goal(v["late_goal"],False),"admission_visible_controls")
        observe(fetch(arm),c,mode,hz)
    return {"status":"representative_admission_qualified","stock_rows":0,
            "snapshot_rows":24000,"visible_early_and_late_match":True,"elapsed_comparison":False}
def run(case,exe,fixture):
    need(case.is_dir() and not case.is_symlink(),"private_case_root")
    manifest=json.loads(path_read(case/"representative-admission.private.json",32768).decode("utf-8-sig"),object_pairs_hook=no_duplicates)
    need(hfile(exe,512*1024*1024)==manifest["exe_sha"] and hfile(fixture,FINAL)==PIN,"native_actual_exe_or_motion")
    need(hfile(case/"seed"/"owned-ui-representative-seed.pmm",8000000)==manifest["seed_sha"],"native_actual_seed")
    def fetch(tag):
        d=case/tag
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==case.resolve(),"private_arm_scope")
        return path_read(d/"vmd-representative-route.bin",192)
    return reduce(manifest,fetch)
if __name__=="__main__":
    try: print(json.dumps(run(*(Path(x) for x in sys.argv[1:])),allow_nan=False,separators=(",",":")))
    except (OSError,ValueError,KeyError,TypeError,AttributeError,UnicodeError,struct.error) as e:
        reason=str(e)
        if not (type(e) is ValueError and re.fullmatch("[a-z_]+",reason)):reason="schema"
        print(json.dumps({"status":"representative_admission_unqualified","reason":reason},separators=(",",":")))
        sys.exit(2)
