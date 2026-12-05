#!/usr/bin/env python3
"""Verify actual stock PMD route and typed logical keys from the same owned action."""
import json
from pathlib import Path
import struct
import sys

ID='f13f04c3cba7f1efd2d2a316c064b10b5da2e8a65afa1ed083cd30882a5d0746'
VMD=bytes.fromhex(ID)
ROUTE=struct.Struct('<8s32s32s10I9q')
GRAPH=struct.Struct('<8s32s8I3q15I')
def need(valid,why):
    if not valid: raise ValueError(why)
def bits(x):return struct.unpack('<I',struct.pack('<f',x))[0]
ROWS=tuple((f,bits(x),bits(y),0,flag) for f,x,y,flag in
           ((38,.125,0.,0),(42,-.875,.375,1),(46,1.25,.5,0)))

def check(route,graph,owner):
    if type(owner) is not dict or type(owner.get('mode')) is not int:
        raise ValueError('pmd_owner_shape')
    mode=owner['mode']; nonce=owner['nonce'].encode('ascii')
    pid=owner['pid']; tid=owner['tid']; hz=owner['frequency']; lo=owner['begin']; hi=owner['end']
    need(mode in (0,1) and len(nonce)==32 and all(48<=x<=57 or 97<=x<=102 for x in nonce)
        and type(lo) is int and type(hi) is int and 0<lo<hi and type(hz) is int and hz>0,
        'pmd_owner_scope')
    need(type(route) is bytes and len(route)==192 and route[-8:]==b'DTDVGEND','pmd_route_seal')
    need(type(graph) is bytes and len(graph)==164 and graph[-8:]==b'DTDPMEND','pmd_graph_seal')
    (magic,n,d,p,t,requested,prepared,engaged,reason,ordinal,declared,decoded,bytes_read,
     rf,r0,r1,pre,prep,commit,bone,end,total)=ROUTE.unpack_from(route)
    need((magic,n,d,p,t,requested,rf)==(b'DTDVGN01',nonce,VMD,pid,tid,mode,hz),'pmd_route_actual_identity')
    need((reason,prepared,engaged,ordinal,declared,decoded,bytes_read)==(mode,0,0,0xffffffff,4,0,0),
         'pmd_legacy_stock_required')
    need((pre,prep,commit,bone,end,total)==(54,54,54,498,518,518),'pmd_original_cursor')
    (magic,n,p,t,gmode,at,bones,verts,family,undo_records,gf,sample,close,*rows)=GRAPH.unpack_from(graph)
    need((magic,n,p,t,gmode,gf,at,bones,verts,close)==(b'DTDPMG01',nonce,pid,tid,mode,hz,37,2,3,518),
         'pmd_graph_identity')
    need(family in (0,1) and 1<=undo_records<=4,'pmd_runtime_model_or_history')
    need(lo<=r0<=r1<=sample<=hi,'pmd_action_caused_receipts')
    values=tuple(tuple(rows[i:i+5]) for i in range(0,len(rows),5))
    need(values==ROWS,'pmd_actual_logical_keys')
    return family,undo_records,values

PMD='8bd8e4826e82f01a5d2a4d5ef244cf1c2981864fbbe9e2604c25d70cf4676ac2'
FIELDS=set('case mode frame nonce pmd pmd_after vmd vmd_after authorized_sha pe pe_after pid tid birth frequency initial_undo initial_redo action frame_echo exit_end'.split())
ACTION=set('tag begin end before_frame after_frame undo_enabled redo_enabled owned_editor modal_free'.split())

def unique(items):
    out={}
    for key,value in items:
        need(key not in out,'pmd_manifest_duplicate')
        out[key]=value
    return out

def private(root,leaf,cap):
    import os
    f=root/leaf
    need(f.is_file() and not f.is_symlink() and f.resolve().parent==root.resolve(),'pmd_owned_evidence_scope')
    with f.open('rb') as io:
        old=os.fstat(io.fileno()); data=io.read(cap+1); new=os.fstat(io.fileno())
    need(0<len(data)<=cap and len(data)==old.st_size==new.st_size and old.st_mtime_ns==new.st_mtime_ns,
         'pmd_owned_evidence_continuity')
    return data

def run(root):
    import re
    need(root.is_dir() and not root.is_symlink(),'pmd_owned_root')
    cases=json.loads(private(root,'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=unique)
    need(type(cases) is dict and set(cases)=={'off','on'},'pmd_owned_cases')
    same=None; literal=None; previous=0; last_birth=0; nonces=set()
    for i,name in enumerate(('off','on')):
        c=cases[name]
        need(type(c) is dict and set(c)==FIELDS and c['case']==name and type(c['mode']) is int and c['mode']==i and
             type(c['frame']) is int and c['frame']==37,'pmd_metadata')
        need(c['pmd']==c['pmd_after']==PMD and c['vmd']==c['vmd_after']==c['authorized_sha']==ID and
             c['pe']==c['pe_after'] and type(c['pe']) is str and re.fullmatch('[a-f0-9]{64}',c['pe']),'pmd_held_inputs')
        k=c['pe'],c['frequency']
        if same is None:same=k
        need(same==k,'pmd_same_executable_clock')
        need(all(type(c[n]) is int and c[n]>0 for n in ('pid','tid','birth','frequency','exit_end')) and
             c['birth']>last_birth and c['nonce'] not in nonces,'pmd_distinct_process')
        nonces.add(c['nonce']);last_birth=c['birth']
        need(c['initial_undo'] is False and c['initial_redo'] is False and c['frame_echo']==[38,42,46],
             'pmd_initial_and_post_seek_ui')
        a=c['action']
        need(type(a) is dict and set(a)==ACTION and (a['tag'],a['before_frame'],a['after_frame'])==(1,37,37) and
             a['undo_enabled'] is True and a['redo_enabled'] is False and a['owned_editor'] is True and
             a['modal_free'] is True and all(type(a[n]) is int for n in ('begin','end')) and
             previous<a['begin']<a['end']<c['exit_end'],'pmd_actual_ui_action')
        previous=c['exit_end']
        d=root/name
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'pmd_owned_arm')
        w=check(private(d,'vmd-generic-route.bin',192),private(d,'pmd-graph.bin',164),
                {**{n:c[n] for n in ('mode','nonce','pid','tid','frequency')},'begin':a['begin'],'end':a['end']})
        if literal is None:literal=w
        need(literal==w,'pmd_exact_stock_equality')
    return {'status':'owned_pmd_legacy_stock_vmd2_qualified','windows_cases':2,
            'model_family_refusal_with_candidate_requested':True,'candidate_rows_in_each_case':0,
            'actual_stock_logical_root_frames':[38,42,46],'duplicate_frame_42_actual_stock_winner':True,
            'scope':'One authored PMD/VMD2. No generalized models, rendering or timing claim.'}

if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'pmd_arguments')
        print(json.dumps(run(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,TypeError,KeyError,UnicodeError,struct.error) as e:
        reason=str(e); clean=reason.startswith('pmd_') and len(reason)<72 and all(c in 'abcdefghijklmnopqrstuvwxyz_' for c in reason)
        print(json.dumps({'status':'owned_pmd_legacy_stock_vmd2_unqualified','gate':reason if clean else 'pmd_packet'},separators=(',',':')))
        sys.exit(2)
