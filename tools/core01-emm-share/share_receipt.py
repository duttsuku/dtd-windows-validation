#!/usr/bin/env python3
"""Validate exact stock EMM open/return receipts and source/control EMMs."""
from pathlib import Path
import json,re,hashlib,sys


def require(x):
    if not x: raise ValueError('receipt predicate')


def unique(pairs):
    d={}
    for k,v in pairs:
        require(k not in d)
        d[k]=v
    return d


def read(path,cap):
    require(path.is_file() and not path.is_symlink() and 20<=path.stat().st_size<=cap)
    data=path.read_bytes()
    require(20<=len(data)<=cap)
    return data


def receipt(data,nonce,lane,pid,tid,birth,stage):
    a=json.loads(data,object_pairs_hook=unique)
    keys=set('schema nonce lane stage pid tid birth notified begin_dequeue crt dos opened returned stock_ok'.split())
    require(type(a) is dict and set(a)==keys)
    require(type(a['nonce']) is str and re.fullmatch(r'[0-9a-f]{32}',nonce) and a['nonce']==nonce)
    require(all(type(a[k]) is int and 0<=a[k]<=2**64-1 for k in keys-{'nonce'}))
    require((a['lane'],a['pid'],a['tid'],a['birth'],a['stage'])==(lane,pid,tid,birth,stage))
    require((a['schema'],a['notified'],a['begin_dequeue'],a['returned'])==(1,1,1,stage))
    if lane==3:
        require(0<a['crt']<=0xffffffff and a['dos']==32 and a['opened']==a['stock_ok']==0)
    else:
        require(a['crt']==a['dos']==0 and a['opened']==1 and a['stock_ok']==stage)
    return a


def emm(data,model,fx):
    require(data.isascii())
    lines={}
    for raw in data.decode().splitlines():
        if not raw:continue
        if raw in ('[Info]','[Object]','[Effect]'):
            require(raw not in lines)
            current=lines[raw]={}
        else:
            k,v=raw.split(' = ',1)
            require(k not in current)
            current[k]=v
    require(list(lines)==['[Info]','[Object]','[Effect]'] and lines['[Info]']=={'Version':'3'})
    require(len(lines['[Object]'])==1)
    slot,path=next(iter(lines['[Object]'].items()))
    require(re.fullmatch(r'Pmd(?:0|[1-9][0-9]{0,2})',slot))
    canonical=lambda t:t.replace('/','\\').lower()
    require(canonical(path)==canonical(model))
    effect=lines['[Effect]']
    require(effect['Default']=='none' and effect.get(slot+'.show','true')=='true')
    if fx:
        require(set(effect) in ({'Default',slot},{'Default',slot,slot+'.show'}))
        require(canonical(effect[slot])==canonical(fx))
    else:
        # Stock may serialize an unmapped slot explicitly as 'none' (or omit it).
        require(set(effect)<=set(('Default',slot,slot+'.show')) and effect.get(slot,'none')=='none')


def main():
    op, root_s, lane_s=sys.argv[1:4]
    root=Path(root_s)
    lane=int(lane_s)
    require(lane in (1,2,3))
    location=('seed/unmapped','unlocked/save-as','locked/save-as')[lane-1]
    if op in ('attempt','return'):
        nonce,pid,tid,birth=sys.argv[4:8]
        require(re.fullmatch(r'[0-9a-f]{32}',nonce))
        receipt(read(root/'proof'/f'{op}-{nonce}.json',4096),nonce,lane,int(pid),int(tid),int(birth),int(op=='return'))
        return
    if op=='boundary':
        require(lane==3 and len(sys.argv)==13)
        nonce,pid,tid,birth,pmm_sha,attempt_sha,held_sha,seed_sha,probe=sys.argv[4:]
        require(re.fullmatch(r'[0-9a-f]{32}',nonce))
        require(all(re.fullmatch(r'[0-9a-f]{64}',h) for h in (pmm_sha,attempt_sha,held_sha,seed_sha)))
        pmm=read(root/(location+'.pmm'),16777216)
        require(len(pmm)>=128 and pmm.startswith(b'Polygon Movie maker 0002') and hashlib.sha256(pmm).hexdigest()==pmm_sha)
        raw=read(root/'proof'/f'attempt-{nonce}.json',4096)
        require(hashlib.sha256(raw).hexdigest()==attempt_sha)
        receipt(raw,nonce,3,int(pid),int(tid),int(birth),0)
        seed=read(root/'seed/unmapped.emm',32768)
        emm(seed,str(root/'model/UvColorProbe.pmx'),None)
        require(hashlib.sha256(seed).hexdigest()==seed_sha==held_sha and probe=='32')
        print('core01_boundary_bytes_and_native_attempt_verified')
        return
    require(op=='bytes')
    require(read(root/(location+'.pmm'),16777216).startswith(b'Polygon Movie maker 0002'))
    data=read(root/(location+'.emm'),32768)
    model=str(root/'model/UvColorProbe.pmx')
    fx=str(root/'effect/UvColorProbe.fx')
    emm(data,model,fx if lane==2 else None)
    if lane!=1:
        seed=read(root/'seed/unmapped.emm',32768)
        require((data==seed)==(lane==3))
    print(hashlib.sha256(data).hexdigest())


if __name__=='__main__':
    try:
        main()
    except (ValueError,TypeError,KeyError,IndexError,OSError,UnboundLocalError):
        print('core01_share_receipt_or_bytes_not_qualified',file=sys.stderr)
        raise SystemExit(2)
