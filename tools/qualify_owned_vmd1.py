#!/usr/bin/env python3
"""Held DTDVV101 admission + actual GUI readback reducer; no Undo/timing claim."""
import hashlib,json,struct,sys,math,re
from pathlib import Path
W=struct.Struct('<8s32s32s17I13q4i')
PMX='8df3229c05540a326d41fdb77026d88a6b1f0a8e87c5c6ca317f479878543d44'
VMD='c70a60a3a5a04a1d575f63fc3d1d17492559ba5aad03e5b1dea7c0362f136849'
HEX=re.compile(r'[0-9a-f]{64}\Z')
NONCE=re.compile(r'[0-9a-f]{32}\Z')
LIMIT=(1<<63)-1
def must(ok,why):
    if not ok:raise ValueError(why)
def integer(v,lo=1,hi=LIMIT):return type(v) is int and lo<=v<=hi
def uniq(rows):
    d={}
    for k,v in rows:must(k not in d,'duplicate');d[k]=v
    return d
def file(p,n):
    must(p.is_file() and not p.is_symlink() and p.resolve().parent==p.parent.resolve(),'owned evidence')
    with p.open('rb') as f:data=f.read(n+1)
    must(0<len(data)<=n,'evidence width')
    return data
def validate(raw,m,mode,pins):
    must(type(m) is dict and set(m)=={'pid','tid','birth','frequency','reopened_frame','initial_undo','initial_redo',
        'actions','root','lift','exit_end','nonce','mode','pmx','pmx_after','vmd','vmd_after',
        'pe','pe_after','seed','seed_after'},'owned manifest')
    must(type(m['mode']) is int and m['mode']==mode and
        all(m[k]==m[k+'_after']==v for k,v in pins.items()),'native pin readback')
    must(type(m['nonce']) is str and NONCE.fullmatch(m['nonce']) and int(m['nonce'],16)>0 and
        integer(m['birth']) and integer(m['pid'],1,2**32-1) and integer(m['tid'],1,2**32-1) and
        integer(m['frequency'],1000,10**10),'native process binding')
    must(m['reopened_frame']==37 and m['initial_undo'] is False and m['initial_redo'] is False,
         'native clean selected reopen')
    must(type(m['actions']) is list and len(m['actions'])==1,'one ordinary import')
    a=m['actions'][0]
    must(type(a) is dict and set(a)=={'tag','begin','end','before_frame','after_frame','undo_enabled',
        'redo_enabled','owned_editor','modal_free'} and
        a['tag']==1 and a['before_frame']==a['after_frame']==37 and
        all(a[k] is True for k in ('owned_editor','modal_free','undo_enabled')) and
        a['redo_enabled'] is False and integer(a['begin']) and integer(a['end']) and
        integer(m['exit_end']) and a['begin']<a['end']<m['exit_end'],'normal import endpoint')
    must(type(raw) is bytes and len(raw)==268 and raw[-8:]==b'DTDV1END','v1 receipt seal')
    (magic,nonce,digest,pid,tid,requested,ver,names,count,reason,staged,engaged,decoded,
     byte_reads,boneok,morphok,root,signedzero,morph,signed_input,
     hz,q0,q1,pre,prep,commit,bone_end,morph_end,p0,p1,p2,p3,closing,n0,n1,n2,n3)=W.unpack_from(raw)
    must((magic,nonce,digest,pid,tid,hz)==(b'DTDVV101',m['nonce'].encode(),bytes.fromhex(VMD),
           m['pid'],m['tid'],m['frequency']) and a['begin']<=q0<q1<=a['end'],'bound v1 receipt')
    must((requested,ver,names,count,reason,staged,engaged,decoded,byte_reads)==(mode,1,10,4,mode,0,0,0,0),
         'actual v1 stock exclusion')
    must((pre,prep,commit,bone_end,morph_end,p0,p1,p2,p3,closing,n0,n1,n2,n3)==
         (44,44,44,488,515,519,523,523,523,523,4,4,0,0),'native v1 cursor and EOF')
    must((boneok,morphok,root,morph)==(1,1,1,1),'native v1 root and morph graph')
    must((signedzero,signed_input)==(1,4),'v1 signed-zero stored and parsed separately')
    rows=m['root']
    must(type(rows) is list and len(rows)==3,'root control coverage')
    for record,frame,want in zip(rows,(38,42,46),(.125,-.875,1.25)):
        must(type(record) is dict and set(record)=={'frame','x'} and record['frame']==frame and
             type(record['x']) in (float,int) and math.isfinite(record['x']) and
             abs(record['x']-want)<=.0051,'actual root control')
    must(type(m['lift']) in (float,int) and math.isfinite(m['lift']) and abs(m['lift']-.625)<=.0051,'actual Lift control')
    return tuple(row['x'] for row in rows),m['lift']
def run(root):
    m=json.loads(file(root/'manifest.json',16384).decode('utf-8'),object_pairs_hook=uniq)
    must(set(m)=={'off','on'},'fresh two-case set')
    pe,seed=m['off']['pe'],m['off']['seed']
    must(HEX.fullmatch(pe) and HEX.fullmatch(seed) and
         m['off']['pid']!=m['on']['pid'] and
         m['off']['birth']!=m['on']['birth'] and m['off']['nonce']!=m['on']['nonce'] and
         m['off']['exit_end']<m['on']['actions'][0]['begin'],'fresh serialized children')
    pins={'pmx':PMX,'vmd':VMD,'pe':pe,'seed':seed}
    result=[]
    for mode,k in enumerate(('off','on')):
        child=root/k;must(child.is_dir() and not child.is_symlink(),'owned evidence directory')
        result.append(validate(file(child/'vmd1-route.bin',268),m[k],mode,pins))
    must(result[0]==result[1],'matching actual UI controls')
    return {'status':'owned_vmd1_stock_route_native_qualified','cases':2,'version':1,
        'reader':'unchanged_stock','route_reason':'version_excluded_on_request',
        'root_and_morph_graph':True,'signed_zero_stored':True,'native_ui_root_lift':True,
        'undo_redo':'unmeasured','performance':'unmeasured'}
if __name__=='__main__':
    try:
        if len(sys.argv)!=2:raise ValueError('arguments')
        print(json.dumps(run(Path(sys.argv[1])),separators=(',',':')))
    except (ValueError, OSError, TypeError, IndexError, KeyError, struct.error):
        print('{"status":"owned_vmd1_native_unverified"}')
        sys.exit(2)
