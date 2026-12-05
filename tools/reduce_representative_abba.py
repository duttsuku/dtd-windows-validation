#!/usr/bin/env python3
"""Reduce one private representative OS-editor ABBA audition, not inner timings."""
from math import isfinite
from pathlib import Path
from statistics import median
import hashlib, json, os, re, struct, sys

ORDER=('A','B','B','A')
MODES=(0,1,1,0)
VMD='734e5c865f782b29fd0c0ec09136cfbd64fcd95223d7d910c714a7317457af61'
PMX='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411'
WIRE=struct.Struct('<8s32s32s10I9q')
I63=(1<<63)-1
UINT=(1<<32)-1
TOP=set('order exe_sha fixture_sha seed_sha clock_frequency arms admission_prequalified admission_manifest_sha admission_validated_sha route_corroboration'.split())
ARM=set('pid tid birth frequency reopened_frame initial_undo initial_redo undo_redo_followup timing exit_end visible mode arm milliseconds'.split())
ADMIT=set('scope exe_sha fixture_sha seed_sha clock_frequency arms seed_probe'.split())
PROOF=set('status exe_sha fixture_sha seed_sha admission_manifest_sha stock_rows snapshot_rows visible_early_and_late_match elapsed_comparison'.split())
CASE=set('mode pid tid birth nonce frequency action exit_end reopened_frame initial_undo initial_redo undo_redo_followup visible'.split())
SEED_PROBE=set('pid tid birth frequency begin end exit_end reopened_frame initial_undo initial_redo seed_lift seed_goal post_undo post_redo exit_kind'.split())
VISIBLE={'early_lift':.625,'early_goal':{'visible':True,'goal_on':True},
         'late_lift':.875,'late_goal':{'visible':True,'goal_on':False}}
GATES=set('timing_shape wrong_arms timing_assets timing_ui timing_actor timing_clock timing_redundancy admission_assets admission_shape admission_actor admission_wire wrong_strategy cursor_scope admission_overlap seed_probe_shape seed_probe_ui seed_probe_actor proof_binding raw_scope duplicate_json arguments malformed'.split())
def need(ok,gate):
    if not ok:raise ValueError(gate)
def integer(x,lo,hi):return type(x) is int and lo<=x<=hi
def finite(x):return type(x) in (int,float) and isfinite(x)
def hexstr(x,width):
    return type(x) is str and re.fullmatch('[0-9a-f]{%d}'%width,x) is not None and int(x,16)!=0
def shape(x,keys):return type(x) is dict and set(x)==set(keys)
def equal(got,want):
    if type(want) is dict:
        return shape(got,want) and all(equal(got[k],v) for k,v in want.items())
    if type(want) is bool:return got is want
    return finite(got) and abs(got-want)<=.00051
def initial(c):
    return integer(c['reopened_frame'],37,37) and c['initial_undo'] is False and c['initial_redo'] is False
def ui(c):
    return initial(c) and c['undo_redo_followup'] is True and equal(c['visible'],VISIBLE)
def isolated_seed(c,hz,used):
    need(shape(c,SEED_PROBE),'seed_probe_shape')
    need(initial(c) and equal(c['seed_lift'],.875) and
         equal(c['seed_goal'],{'visible':True,'goal_on':False}) and
         type(c['post_undo']) is bool and type(c['post_redo']) is bool and
         c['exit_kind'] in ('clean_exit','owned_dirty_discard'),'seed_probe_ui')
    born=actor(c,hz,0,used,'seed_probe_actor')
    lo,hi,x=(c[k] for k in ('begin','end','exit_end'))
    need(integer(lo,1,I63) and integer(hi,lo+1,min(lo+30*hz,I63)) and integer(x,hi+1,I63),'seed_probe_actor')
    return born,x
def actor(c,hz,previous_birth,used,gate):
    p,t,b=(c[k] for k in ('pid','tid','birth'))
    need(integer(p,1,UINT) and integer(t,1,UINT) and integer(b,previous_birth+1,I63) and
         integer(c['frequency'],hz,hz) and (p,b) not in used,gate)
    used.add((p,b))
    return b

def route(c,raw,mode,hz):
    need(type(raw) is bytes and len(raw)==192 and raw[184:]==b'DTDVGEND','admission_wire')
    (magic,nonce,digest,pid,tid,requested,prepared,engaged,reason,ordinal,declared,decoded,
     nbytes,whz,q0,q1,pre,prepare,commit,bone_end,closing,length)=WIRE.unpack_from(raw)
    need((magic,nonce,digest,pid,tid,whz)==(b'DTDVGN01',c['nonce'].encode('ascii'),bytes.fromhex(VMD),
         c['pid'],c['tid'],hz),'admission_wire')
    need((requested,prepared,engaged,reason,ordinal,declared,decoded,nbytes)==
         (mode,mode,mode,0,UINT,18000,18000*mode,2060474*mode),'wrong_strategy')
    need((pre,prepare,commit,bone_end,closing,length)==
         (54,54,1998054 if mode else 54,1998054,2060474,2060474),'cursor_scope')
    need(c['action']['begin']<=q0<q1<=c['action']['ready'],'admission_wire')

def normalized_ticks(off,on,hz):
    # Compare *all* ON vs all OFF; no pooling of independent absolute timestamps.
    # Timer policy has fixed 12 ms sleep + up to 40 ms bounded WM_NULL send.
    # 104 ms is a conservative nominal observer floor, NOT a scheduling bound.
    drift=max(off)-min(off)
    floor=max((80*hz+999)//1000,(104*hz+999)//1000,(sum(off)+19)//20,drift)
    fastest_all=min(off)-max(on)
    slowest_all=min(on)-max(off)
    classification=('resolved_lower_observed_wait' if fastest_all>=floor else
                    'resolved_higher_observed_wait' if slowest_all>=floor else 'no_resolved_difference')
    def ms(n):return round(1000*n/hz,3)
    return {'sequence_ms':[ms(v) for v in (off[0],on[0],on[1],off[1])],
            'off_median_ms':ms(median(off)),'on_median_ms':ms(median(on)),
            'off_range_ms':ms(drift),'effect_floor_ms':ms(floor),
            'minimum_all_pairs_saving_ms':ms(fastest_all),
            'off_minus_on_median_ms':ms(median(off)-median(on)),
            'classification':classification}

def reduce(timing,admission,fetch,proof,admission_hash,proof_hash):
    need(shape(timing,TOP) and timing['admission_prequalified'] is True,'timing_shape')
    need(timing['order']==list(ORDER) and type(timing['arms']) is list and len(timing['arms'])==4,'wrong_arms')
    pe,pm,vmd=(timing[k] for k in ('exe_sha','seed_sha','fixture_sha'))
    hz=timing['clock_frequency']
    need(hexstr(pe,64) and hexstr(pm,64) and vmd==VMD and integer(hz,1000,10**10),'timing_assets')
    need(shape(admission,ADMIT) and admission['scope']=='representative_admission_only' and
         shape(admission['arms'],('off','on')),'admission_shape')
    need((admission['exe_sha'],admission['seed_sha'],admission['fixture_sha'],
          admission['clock_frequency'])==(pe,pm,vmd,hz),'admission_assets')
    need(shape(proof,PROOF) and proof['status']=='representative_admission_qualified' and
         timing['route_corroboration']=='same_job_same_pe_sibling_arms' and
         (proof['exe_sha'],proof['seed_sha'],proof['fixture_sha'])==(pe,pm,vmd) and
         hexstr(admission_hash,64) and hexstr(proof_hash,64) and
         proof['admission_manifest_sha']==timing['admission_manifest_sha']==admission_hash and
         timing['admission_validated_sha']==proof_hash and integer(proof['stock_rows'],0,0) and
         integer(proof['snapshot_rows'],18000,18000) and proof['visible_early_and_late_match'] is True and
         proof['elapsed_comparison'] is False,'proof_binding')
    used=set();nonces=set()
    birth,prior=isolated_seed(admission['seed_probe'],hz,used)
    for mode,n in enumerate(('off','on')):
        c=admission['arms'][n]
        need(shape(c,CASE) and integer(c['mode'],mode,mode) and ui(c),'admission_shape')
        birth=actor(c,hz,birth,used,'admission_actor')
        w=c['nonce'];q=c['action']
        need(shape(q,('begin','ready','actual_frame')) and integer(q['actual_frame'],41,41),'admission_actor')
        lo,hi,x=q['begin'],q['ready'],c['exit_end']
        need(hexstr(w,32) and w not in nonces and integer(lo,prior+1,I63) and
             integer(hi,lo+1,min(lo+30*hz,I63)) and integer(x,hi+1,I63),'admission_actor')
        nonces.add(w);prior=x
        route(c,fetch(n),mode,hz)
    times=[]
    for i,(c,mode) in enumerate(zip(timing['arms'],MODES),1):
        need(shape(c,ARM) and integer(c['arm'],i,i) and integer(c['mode'],mode,mode),'wrong_arms')
        need(ui(c),'timing_ui')
        birth=actor(c,hz,birth,used,'timing_actor')
        q=c['timing'];x=c['exit_end']
        need(shape(q,('begin','ready','actual_frame')) and integer(q['actual_frame'],41,41),'timing_clock')
        lo,hi=q['begin'],q['ready']
        need(integer(lo,prior+1,I63),'admission_overlap' if i==1 else 'timing_clock')
        need(integer(hi,lo+1,min(lo+30*hz,I63)) and integer(x,hi+1,I63),'timing_clock')
        d=hi-lo
        need(finite(c['milliseconds']) and abs(c['milliseconds']-d*1000/hz)<=.01,'timing_redundancy')
        times.append(d);prior=x
    return {'status':'representative_editor_observed_wait_qualified',
            'sequence':'ABBA','endpoint':'ordinary_vmd_idok_to_observed_modal_free_editor_ready',
            'route_provenance':'same_pe_same_held_seed_and_vmd_untimed_sibling_off_on_only',
            'route_scope':'exact strategy corroborated in untimed siblings; timed child actual route unobserved',
            'seed_probe_isolated':True,
            'ui_scope':'baseline Lift/Goal from a distinct pre-admission editor; all six import arms only read post-import visual samples; reopen frame37, import frame41, early Lift change and early/late Goal visibility samples, Undo/Redo followup; late Lift alone is not a late-morph proof; no Root pose or pixels',
            'observer_scope':'same fixed observer, nominal 104ms comparison floor is not a lower bound on physical readiness',
            **normalized_ticks((times[0],times[3]),(times[1],times[2]),hz)}

def unique(items):
    out={}
    for k,v in items:
        need(k not in out,'duplicate_json');out[k]=v
    return out
def private(p,size):
    need(p.is_file() and not p.is_symlink() and p.resolve().parent==p.parent.resolve(),'raw_scope')
    with p.open('rb') as f:
        a=os.fstat(f.fileno());raw=f.read(size+1);b=os.fstat(f.fileno())
    need(a.st_size==len(raw)==b.st_size and 0<len(raw)<=size and
         a.st_mtime_ns==b.st_mtime_ns,'raw_scope')
    return raw
def hfile(p,max_bytes):
    need(not p.is_symlink() and p.is_file() and p.resolve().parent==p.parent.resolve(),'raw_scope')
    h=hashlib.sha256();seen=0
    with p.open('rb') as f:
        a=os.fstat(f.fileno())
        need(0<a.st_size<=max_bytes,'raw_scope')
        for raw in iter(lambda:f.read(1<<20),b''):
            seen+=len(raw)
            need(seen<=a.st_size,'raw_scope')
            h.update(raw)
        b=os.fstat(f.fileno())
    need(a.st_size==seen==b.st_size and a.st_mtime_ns==b.st_mtime_ns,'raw_scope')
    return h.hexdigest()
def run(root,exe,fixture,pmx):
    def sub(n):
        d=root/n
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'raw_scope')
        return d
    need(root.is_dir() and not root.is_symlink(),'raw_scope')
    def j(p):
        raw=private(p,32768)
        return json.loads(raw.decode('utf-8-sig'),object_pairs_hook=unique),hashlib.sha256(raw).hexdigest()
    a=sub('admission')
    def routefile(n):
        d=a/n
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==a.resolve(),'raw_scope')
        return private(d/'vmd-representative-route.bin',192)
    am,am_hash=j(a/'representative-admission.private.json')
    proof,proof_hash=j(a/'representative-admission-validated.private.json')
    t,_=j(root/'representative-timing.private.json')
    sd=a/'seed'
    need(sd.is_dir() and not sd.is_symlink() and sd.resolve().parent==a.resolve(),'raw_scope')
    need(hfile(exe,512*1024*1024)==t['exe_sha'] and hfile(fixture,2060474)==VMD and
         hfile(pmx,1235)==PMX and hfile(sd/'owned-ui-representative-seed.pmm',8000000)==t['seed_sha'],'timing_assets')
    return reduce(t,am,routefile,proof,am_hash,proof_hash)
if __name__=='__main__':
    try:
        need(len(sys.argv)==5,'arguments')
        print(json.dumps(run(*map(Path,sys.argv[1:])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,TypeError,KeyError,OverflowError,UnicodeError,struct.error) as e:
        msg=str(e)
        print(json.dumps({'status':'representative_editor_wait_unverified','gate':msg if msg in GATES else 'malformed'},separators=(',',':')))
        sys.exit(2)
