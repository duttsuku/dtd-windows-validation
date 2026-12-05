#!/usr/bin/env python3
"""Strict automatic pair bytes and native receipt, no images."""
from pathlib import Path
import hashlib, json, ntpath, re, sys

PMX='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
FX='cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852'
CAP=16*1024*1024
def need(x, why):
    if not x: raise ValueError(why)
def read(p, cap=CAP):
    need(not p.is_symlink() and p.is_file() and 0<p.stat().st_size<=cap,'owned_file')
    b=p.read_bytes()
    need(0<len(b)<=cap,'owned_bound')
    return b
def emm(b,model,fx):
    need(b.isascii() and not any(x<32 and x not in (10,13) for x in b),'emm_ascii')
    parts={}; section=None
    for l in b.decode('ascii').splitlines():
        if not l:continue
        if l in ('[Info]','[Object]','[Effect]'):
            need(l not in parts,'duplicate_section');section=l;parts[l]={};continue
        need(section is not None and ' = ' in l,'emm_line')
        k,v=l.split(' = ',1)
        need(k not in parts[section],'duplicate_row');parts[section][k]=v
    need(list(parts)==['[Info]','[Object]','[Effect]'] and parts['[Info]']=={'Version':'3'},'emm_sections')
    obj=parts['[Object]'];effect=parts['[Effect]']
    need(len(obj)==1,'emm_object_count')
    slot,path=next(iter(obj.items()))
    def path_exact(got,want):
        return re.fullmatch(r'[A-Za-z]:[\\/][ -~]+',got) and ntpath.normcase(ntpath.normpath(got))==ntpath.normcase(ntpath.normpath(want)) and '..' not in re.split(r'[\\/]',got)
    need(re.fullmatch(r'Pmd(?:0|[1-9][0-9]{0,2})',slot) and path_exact(path,model),'emm_object_identity')
    need(set(effect) in ({'Default',slot},{'Default',slot,slot+'.show'}) and effect['Default']=='none' and path_exact(effect[slot],fx)
         and effect.get(slot+'.show','true')=='true','emm_effect_identity')
def pair(root, negative):
    model=root/'model/UvColorProbe.pmx';fx=root/'effect/UvColorProbe.fx'
    need(not model.with_suffix('.fx').exists(),'adjacent_fx')
    need(hashlib.sha256(read(model)).hexdigest()==PMX and hashlib.sha256(read(fx)).hexdigest()==FX,'owned_assets')
    p=read(root/'project/positive.pmm')
    need(p.startswith(b'Polygon Movie maker 0002'),'pmm_magic')
    emm(read(root/'project/positive.emm',32768),str(model),str(fx))
    if negative:
        need(p==read(root/'control/positive.pmm') and not (root/'control/positive.emm').exists(),'pair_control')

def unique(rows):
    result={}
    for k,v in rows:
        need(k not in result,'duplicate_json_key')
        result[k]=v
    return result

KEYS=set('schema nonce lane outcome pid tid birth notified consumed enabled model assignment live other_live subset default_fx main_callbacks authored_walks authored_ok authored_fail default_ok default_fail frame stopped closed_scene'.split())
COUNTERS=set('main_callbacks authored_walks authored_ok authored_fail default_ok default_fail'.split())
def receipt(data, nonce, pid, tid, birth, expect):
    need(len(data)<=4096,'receipt_bound')
    r=json.loads(data,object_pairs_hook=unique)
    need(type(r) is dict and set(r)==KEYS,'receipt_shape')
    need(type(r['nonce']) is str and re.fullmatch(r'[a-f0-9]{32}',nonce) and r['nonce']==nonce,'nonce')
    need(all(type(r[k]) is int and 0<=r[k]<=2**64-1 for k in KEYS-{'nonce'}),'receipt_types')
    need((r['pid'],r['tid'],r['birth'])==(pid,tid,birth) and 0<pid<2**32 and 0<tid<2**32 and birth>0,'actor')
    need(r['lane']==expect and r['outcome']==expect,'route_or_autoload')
    need(all(r[k]==1 for k in 'schema notified consumed enabled model stopped closed_scene'.split()),'lifecycle')
    need(all(r[k]==0 for k in 'other_live subset default_fx frame authored_fail default_fail'.split()),'no_other_paths')
    need(all(r[k]<=128 for k in COUNTERS) and r['main_callbacks']>0,'counter_bounds')
    if expect==1:
        need(r['assignment']==r['live']==1 and 0<r['authored_ok'] and 0<r['authored_walks']<=r['main_callbacks'] and r['default_ok']==0,'authored_positive')
    else:
        need(r['assignment']==r['live']==r['authored_ok']==r['authored_walks']==0 and 0<r['default_ok']<=r['main_callbacks'],'rendered_negative')
    return r

def main():
    mode=sys.argv[1]
    root=Path(sys.argv[2])
    if mode=='pair' and len(sys.argv)==3:
        pair(root,False)
        return {'status':'core01_exact_saved_pair'}
    need(mode=='join' and len(sys.argv)==11,'usage')
    pair(root,True)
    identities=[]
    for phase,j in ((1,3),(2,7)):
        nonce=sys.argv[j]
        need(re.fullmatch(r'[a-f0-9]{32}',nonce),'nonce')
        pid,tid,birth=map(int,sys.argv[j+1:j+4])
        r=receipt(read(root/'renders'/f'native-{nonce}.json',4096),nonce,pid,tid,birth,phase)
        identities.append((r,nonce,pid,birth))
    a,b=identities
    need(a[1]!=b[1] and a[3]!=b[3],'fresh_control_generation')
    return {'status':'core01_native_reopen_draw_join','authored_ok':a[0]['authored_ok'],'default_ok':b[0]['default_ok']}

if __name__=='__main__':
    try:
        print(json.dumps(main(),separators=(',',':')))
    except (ValueError,OSError,TypeError,KeyError,IndexError):
        print('{"status":"core01_native_reopen_not_qualified"}')
        raise SystemExit(2)
