#!/usr/bin/env python3
"""Require exact native route, independent graph, and actual ordinary GUI history."""
import json
from pathlib import Path
import struct
import sys
import dtd_vmd_generic_storage as graph

WIRE = struct.Struct('<8s32s32s10I9q')
ROWS = {
    'a-off': (0,0,0,0,0xffffffff,0,0),
    'a-on': (1,1,1,0,0xffffffff,9,1285),
    'b-off': (0,0,0,0,0xffffffff,0,0),
    'b-on': (1,1,1,0,0xffffffff,9,1285),
    'full15-off': (0,0,0,0,0xffffffff,0,0),
    'full15-on': (1,0,0,9,7,0,1285),
}
GATES = frozenset({
    'route seal','route independent identity','route requested/actual/reason/count',
    'route original fd cursor','route/graph action join','route case set','arguments',
    'wire seal or length','empty native digest','six sibling arms','case metadata','held assets',
    'same matching native seed','fresh binaries and UI','reopened history','loader graph phase',
    'authored scene did not change all regions','ordered UI history','UI history state',
    'action time enclosure','native actual action','loader before GUI caller',
    'historical morph and display survival','normalized preexisting bone restored',
    'exact committed or redone state','owned process did not exit after history',
    'sibling graph, ordered Undo or action payload mismatch','distinct held A/B native seeds',
    'sequential owned children','duplicate metadata','private file boundary',
    'unexpected evidence file size or change','pinned authored corpus','private root','private arm boundary',
})

def route(raw, name, join, want_sha):
    graph.need(len(raw)==192 and raw[184:]==b'DTDVGEND','route seal')
    (magic,nonce,digest,pid,tid,requested,prepared,engaged,reason,ordinal,declared,decoded,
     bytes_read,hz,q0,q1,initial,post_prepare,commit,bone_end,closing,file_len)=WIRE.unpack_from(raw)
    graph.need((magic,nonce,pid,tid,hz,digest)==(b'DTDVGN01',join['nonce'].encode(),join['pid'],
            join['tid'],join['frequency'],bytes.fromhex(want_sha)), 'route independent identity')
    graph.need((requested,prepared,engaged,reason,ordinal,decoded,bytes_read)==ROWS[name],
        'route requested/actual/reason/count')
    graph.need((declared,initial,post_prepare,commit,bone_end,closing,file_len)==
            (9,54,54,1053 if engaged else 54,1053,1285,1285),'route original fd cursor')
    graph.need(join['begin']<=q0<=q1<=join['end'],'route/graph action join')
    if 'core' in join:
        graph.need(q0<=join['core']<=q1<=join['caller'],'route/graph action join')

def routes_only(corpus, root):
    import hashlib
    raw=graph.private(corpus,131072)
    graph.need(hashlib.sha256(raw).hexdigest()==graph.CORPUS_SHA,'pinned authored corpus')
    known=json.loads(raw)['fixtures']
    actual=json.loads(graph.private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=graph.unique)
    graph.need(set(actual)==set(ROWS),'route case set')
    for name, c in actual.items():
        base=name.rsplit('-',1)[0]
        expected=known[{'a':'canonical-a','b':'canonical-b','full15':'late-full15'}[base]]['sha']
        graph.need(c['vmd']==c['vmd_after']==expected,'held assets')
        a=c['actions'][0]
        trace=graph.private(root/name/'vmd-generic-route.bin',192)
        route(trace,name,dict(nonce=c['nonce'],pid=c['pid'],tid=c['tid'],frequency=c['frequency'],
                   begin=a['begin'],end=a['end']),expected)
    return {'status':'owned_generic_actual_routes_and_cursors_only','windows_cases':6,
            'snapshot_rows_in_each_canonical_on':9,'authorized_full15_fallback_actual':True,
            'storage_history_required_separately':True}

def run(corpus, root):
    out=graph.run(corpus,root)
    actual=json.loads(graph.private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=graph.unique)
    joins=out.pop('joins')
    graph.need(set(joins)==set(ROWS),'route case set')
    for name, pin in joins.items():
        route(graph.private(root/name/'vmd-generic-route.bin',192),name,pin,actual[name]['vmd'])
    return {'status':'owned_generic_vmd_six_native_arms_qualified','windows_cases':6,
            'actual_snapshot_records_each':{'canonical-a':9,'canonical-b':9},
            'authorized_late_full15_fallback_at_ordinal':7,'late_full15_decoded_records':0,
            'normal_pmm_save_reopen_and_exact_undo_redo':True,
            'scope':'Owned authored PMX/VMD and native storage only. No general compatibility, rendered pose, timing, or FPS claim.'}

if __name__=='__main__':
    try:
        graph.need(len(sys.argv)==3,'arguments')
        args=tuple(map(Path,sys.argv[1:]))
        print(json.dumps(routes_only(*args),separators=(',',':')),flush=True)
        print(json.dumps(run(*args),separators=(',',':')))
    except (OSError,ValueError,TypeError,KeyError,UnicodeError,struct.error) as exc:
        # Only stable, evidence-shape reasons are permitted in public output.
        reason = str(exc) if type(exc) is ValueError and str(exc) in GATES else 'storage_or_envelope'
        print(json.dumps({'status':'owned_generic_vmd_unverified','gate':reason},separators=(',',':')))
        sys.exit(2)
