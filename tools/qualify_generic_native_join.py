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
    graph.need(join['begin']<=q0<=join['core']<=q1<=join['caller']<=join['end'],'route/graph action join')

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
        print(json.dumps(run(*map(Path,sys.argv[1:])),separators=(',',':')))
    except (OSError,ValueError,TypeError,KeyError,UnicodeError,struct.error) as exc:
        # Only stable, evidence-shape reasons are permitted in public output.
        reason = str(exc) if type(exc) is ValueError and str(exc) in {
          'route seal','route independent identity','route requested/actual/reason/count',
          'route original fd cursor','route/graph action join','route case set','arguments'} else 'storage_or_envelope'
        print(json.dumps({'status':'owned_generic_vmd_unverified','gate':reason},separators=(',',':')))
        sys.exit(2)
