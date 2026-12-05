#!/usr/bin/env python3
"""Exact three-arm VGN03 route reducer; graph ONLY from real old A-OFF tape."""
import hashlib,json,struct,sys
from pathlib import Path
import dtd_vmd_vgn03_stockgraph as graph
import dtd_vmd_vgn03_route as route
C=(('a-off','a-stock','A','a','canonical-a.vmd',0),
   ('a-on','a-whole','A','a','canonical-a.vmd',1),
   ('full15-on','full15-whole-denied','F','full15','late-full15.vmd',1))
PMX='e5c3ac29be7800bc44d906acdc32d4ba5e393c86fcdb83378f99e0fbf4d0f2a2'
def run(corpus,root,fixture):
    def need(ok,code):graph.need(ok,code)
    def meta(p,cap):return json.loads(graph.private(p,cap).decode('utf-8-sig'),object_pairs_hook=graph.unique)
    def fetch(arm,leaf,cap):
        d=root/arm
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'private arm')
        return graph.private(d/leaf,cap)
    need(root.is_dir() and fixture.is_dir() and not root.is_symlink() and not fixture.is_symlink(),'scoped roots')
    need(hashlib.sha256(graph.private(corpus,131072)).hexdigest()==graph.CORPUS_SHA,'corpus SHA')
    auth=meta(corpus,131072);m=meta(root/'manifest.json',32768)
    need(type(m) is dict and set(m)=={x[0] for x in C},'exact three arm set')
    ref=graph.reduce(auth,{'a-off':m['a-off']},fetch)['joins']['a-off']
    pids=set();birth=set();nonces=set();last=0
    pmx=graph.private(fixture/'owned-admission.pmx',1330)
    need(len(pmx)==1330 and hashlib.sha256(pmx).hexdigest()==PMX,'exact authored model')
    statuses=[]
    for arm,case,label,profile,filename,mode in C:
        d=m[arm]
        need(type(d) is dict and set(d)==graph.FIELDS and graph.number(d['mode'],mode,mode)
             and (d['case'],d['profile'],d['history_profile'],d['seed_case'])==(arm,profile,label,'seed-for-a'),
             'case identity')
        need(graph.number(d['frame'],37,37) and graph.number(d['reopened_frame'],37,37)
             and d['initial_undo'] is False and d['initial_redo'] is False,'native reopen baseline')
        need(d['pmx']==d['pmx_after']==PMX and d['frequency']==ref['frequency']
             and d['pmm']==d['pmm_after']==m['a-off']['pmm']
             and d['pe']==d['pe_after']==m['a-off']['pe'],'same seed/PE')
        pp=(d['pid'],d['birth'])
        need(pp not in pids and d['birth'] not in birth and d['nonce'] not in nonces,'fresh editor process')
        pids.add(pp);birth.add(d['birth']);nonces.add(d['nonce'])
        need(type(d['actions']) is list and len(d['actions'])==3,'UI sequence length')
        for tag,e in enumerate(d['actions'],1):
            need(type(e) is dict and set(e)==graph.ROW and graph.number(e['tag'],tag,tag)
                 and graph.number(e['before_frame'],42 if tag==2 else 37,42 if tag==2 else 37)
                 and graph.number(e['after_frame'],37,37) and e['owned_editor'] is True and e['modal_free'] is True
                 and e['undo_enabled'] is (tag!=2) and e['redo_enabled'] is (tag==2)
                 and graph.number(e['begin'],last+1,graph.I63) and graph.number(e['end'],e['begin']+1,graph.I63)
                 and e['end']-e['begin']<=180*d['frequency'],'ordinary GUI transaction')
            last=e['end']
        need(graph.number(d['exit_end'],last+1,graph.I63),'sequential fresh process')
        last=d['exit_end'];a=d['actions'][0]
        raw=fetch(arm,'vmd-generic-route.bin',236)
        binding=route.Binding(d['nonce'],d['pid'],d['tid'],d['birth'],d['frequency'],a['begin'],a['end'],
                             d['vmd'],d['vmd_after'],d['pe'],d['pe_after'],route.PINS[label] if mode else None)
        statuses.append(route.validate(case,raw,graph.private(fixture/filename,1285),binding))
        if mode:
            for suffix in ('','.caller','.undo','.redo'):
                p=root/arm/('vmd-generic-history.bin'+suffix)
                need(not p.exists() and not p.is_symlink(),'old graph artifact in ON')
        else:
            q0,q1=route.WIRE.unpack_from(raw)[14:16]
            need(a['begin']<=q0<=ref['core']<=q1<=ref['caller']<=a['end'],'actual stock receipt/graph causal join')
    return {'status':'owned_vgn03_three_native_routes_qualified','arms':3,
       'a_off':'actual_stock_storage_and_undo_redo',
       'a_on':'whole_image_route_only','full15_on':'authorized_full15_stock_decline_ordinal_7',
       'b_import_candidate_untested':True,'on_native_graph':'unmeasured','performance':'unmeasured'}
if __name__=='__main__':
    try:
        graph.need(len(sys.argv)==4,'args')
        print(json.dumps(run(*map(Path,sys.argv[1:])),separators=(',',':')))
    except (OSError,ValueError,TypeError,KeyError,AttributeError,UnicodeError,struct.error):
        print('{"status":"owned_vgn03_native_unverified"}')
        sys.exit(2)
