#!/usr/bin/env python3
"""Require two genuine owned same-child A→B sequences; only B route is observed."""
import hashlib
import json
from pathlib import Path
import struct
import sys
import dtd_vmd_generic_storage as storage

WIRE=struct.Struct('<8s32s32s10I9q')
A_FIELDS=storage.ROW-{'tag'}
FIELDS=storage.FIELDS|{'vmd_a','vmd_a_after','authorized_sha','a_action','visible'}
VISIBLE={'initial_lift':0,'a_lift':.875,'a_goal':True,'b_lift':1,'b_goal':False,
         'b_receipt_not_present_after_a':True}

def need(b, reason):
    if not b:raise ValueError(reason)

def ui(row,keys,wanted,hz,last):
    need(type(row) is dict and set(row)==keys,'action_shape')
    need(all(type(row[k]) is int and row[k]==v for k,v in
         zip(('before_frame','after_frame'),wanted[:2])),'action_frames')
    need(row['undo_enabled'] is wanted[2] and row['redo_enabled'] is wanted[3] and
         row['owned_editor'] is True and row['modal_free'] is True,'action_ui_history')
    lo,hi=row['begin'],row['end']
    need(storage.number(lo,last+1,storage.I63) and storage.number(hi,lo+1,storage.I63) and hi-lo<=180*hz,'action_clock')
    return lo,hi

def check_route(raw, mode, nonce, pid, tid, hz, sha, enter, core, held_caller, leave):
    need(type(raw) is bytes and len(raw)==192 and raw[-8:]==b'DTDVGEND','route_shape')
    (magic,claim,digest,cp,ct,requested,prepared,engaged,reason,ordinal,declared,decoded,independent,
      frequency,start,end,pre,prep,commit,bone,closing,total)=WIRE.unpack_from(raw)
    need((magic,claim,digest,cp,ct,frequency)==(b'DTDVGN01',nonce.encode(),bytes.fromhex(sha),pid,tid,hz),'route_identity')
    need((requested,prepared,engaged,reason,ordinal,declared,decoded,independent)==
         (mode,0,0,8 if mode else 0,0xffffffff,9,0,1285 if mode else 0),'actual_b_stock_route')
    need((pre,prep,commit,bone,closing,total)==(54,54,54,1053,1285,1285),'original_stock_cursor')
    need(enter<=start<=core<=end<=held_caller<=leave,'route_graph_clock')

def reduce(corpus, cases, get):
    need(type(cases) is dict and set(cases)=={'off','on'},'two_cases')
    a,b=(corpus['fixtures'][k]['sha'] for k in ('canonical-a','canonical-b'))
    need(a!=b and all(corpus['fixtures'][k]['bytes']==1285 for k in ('canonical-a','canonical-b')),'owned_equal_size')
    binding=None; reference=None; last=0; birth=0; nonces=set()
    for mode,name in enumerate(('off','on')):
        c=cases[name]
        need(type(c) is dict and set(c)==FIELDS and storage.number(c['mode'],mode,mode) and
             c['case']==name and c['profile']=='b' and c['history_profile']=='B' and
             storage.number(c['frame'],41,41) and c['seed_case']=='model-only','owned_metadata')
        need(c['pmx']==c['pmx_after']==corpus['pmx'] and c['vmd']==c['vmd_after']==b and
             c['vmd_a']==c['vmd_a_after']==c['authorized_sha']==a and
             c['pe']==c['pe_after'] and c['pmm']==c['pmm_after'] and
             storage.dig(c['pe']) and storage.dig(c['pmm']),'held_assets')
        nonce,pid,tid,hz,actual_birth=(c[k] for k in ('nonce','pid','tid','frequency','birth'))
        need(storage.number(pid,1,2**32-1) and storage.number(tid,1,2**32-1) and storage.number(hz,1000,10**10) and
             storage.number(actual_birth,birth+1,storage.I63) and isinstance(nonce,str) and len(nonce)==32 and
             all(x in '0123456789abcdef' for x in nonce) and int(nonce,16)>0 and nonce not in nonces,'process_generation')
        birth=actual_birth;nonces.add(nonce)
        now=(c['pe'],c['pmm'],hz)
        if binding is None:binding=now
        need(now==binding,'same_seed_pe_clock')
        need(storage.number(c['reopened_frame'],37,37) and c['initial_undo'] is False and c['initial_redo'] is False,'reopen_history')
        vis=c['visible']
        need(type(vis) is dict and set(vis)==set(VISIBLE) and
             all((vis[k] is v if type(v) is bool else type(vis[k]) in (int,float) and abs(vis[k]-v)<=.00051)
                 for k,v in VISIBLE.items()),'authored_same_child_visible')
        _,end_a=ui(c['a_action'],A_FIELDS,(37,37,True,False),hz,last)
        raw=get(name,'vmd-generic-history.bin',424)
        digests=storage.chunks(raw,storage.H.size,9)
        hm,hn,hp,ht,hon,hprofile,hframe,uc,sel,ring,hf,core,*cur=storage.H.unpack_from(raw)
        need((hm,hn,hp,ht,hon,hprofile,hframe,hf)==(b'DTDVRG01',nonce.encode(),pid,tid,mode,2,41,hz) and
             1<=uc<=27 and 1<=sel<=7 and ring<30 and cur==[54,1053,1149,1165,1285],'b_native_copy_and_shape')
        pre,post=digests[:3],digests[3:6]
        need(all(x!=y for x,y in zip(pre,post)),'second_import_changed_all_regions')
        rows=c['actions']
        need(type(rows) is list and len(rows)==3,'b_actions')
        states=[];local=end_a
        for tag,row in enumerate(rows,1):
            want=((41,41,True,False),(46,41,True,True),(41,41,True,False))[tag-1]
            lo,hi=ui(row,storage.ROW,want,hz,local)
            need(type(row['tag']) is int and row['tag']==tag,'b_action_order')
            native=get(name,'vmd-generic-history.bin'+('.caller','.undo','.redo')[tag-1],188)
            sd=storage.chunks(native,storage.R.size,3)
            mk,nt,pp,tt,act,frame,ar,fl0,fl1,hh,when=storage.R.unpack_from(native)
            need((mk,nt,pp,tt,act,frame,ar,fl0,fl1,hh)==(b'DTDVRG02',nonce.encode(),pid,tid,tag,41,
                 (ring-1)%30 if tag==2 else ring,int(tag==1),int(tag==1),hz) and lo<=when<=hi,'b_actual_caller_or_history')
            if tag==1:check_route(get(name,'vmd-generic-route.bin',192),mode,nonce,pid,tid,hz,b,lo,core,when,hi)
            if tag==2:need(sd[0]==digests[8] and sd[0]!=post[0] and sd[1:]==post[1:],'undo_preserved_before_b')
            else:need(sd==post,'b_commit_or_redo_exact')
            states.append(sd);local=hi
        need(storage.number(c['exit_end'],local+1,storage.I63),'exact_editor_exit');last=c['exit_end']
        now=(uc,sel,ring,digests,states)
        if reference is None:reference=now
        need(now==reference,'stock_b_retained_across_modes')
    return {'status':'owned_same_child_equal_size_B_stock_fallback_qualified','same_child_A_then_B_each_mode':True,
            'different_actual_B_sha_refused_under_A_authorization':True,'authorized_setting_B_memory_rows':0,
            'B_native_storage_and_real_undo_redo_exact':True,'A_native_route_not_observed_by_this_receipt':True,
            'scope':'Authored owned scene only; no timing, general PMX/PMD or rendered claim.'}

def run(corpus, root):
    source=storage.private(corpus,131072)
    need(hashlib.sha256(source).hexdigest()==storage.CORPUS_SHA,'pinned_corpus_bytes')
    need(root.is_dir() and not root.is_symlink(),'owned_root')
    cases=json.loads(storage.private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=storage.unique)
    def get(arm, leaf, size):
        d=root/arm
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'owned_case_path')
        return storage.private(d/leaf,size)
    return reduce(json.loads(source),cases,get)

if __name__=='__main__':
    try:
        need(len(sys.argv)==3,'arguments')
        print(json.dumps(run(*map(Path,sys.argv[1:])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,TypeError,AttributeError,KeyError,UnicodeError,struct.error) as exc:
        msg=str(exc)
        gate=msg if type(exc) is ValueError and msg and len(msg)<70 and all(x in 'abcdefghijklmnopqrstuvwxyz_' for x in msg) else 'native_packet'
        print(json.dumps({'status':'owned_same_child_equal_size_unqualified','gate':gate},separators=(',',':')))
        sys.exit(2)
