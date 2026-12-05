"""Held private normalized Root-history reducer for the isolated f45c3ac6 clone."""
import json
from pathlib import Path
import struct
import sys
import reduce_representative_admission as admission

WIRE=struct.Struct('<8s32s7I5q')
SAMPLE=struct.Struct('<14I32s')
ROOT_LEN=WIRE.size+4*SAMPLE.size+8
BEFORE=(3,7,0x3e000000,0x3f000000,0xbf400000,0xffffffff,0xffffffff,0xffffffff,
        0,0,1,0xffffffff,0xffffffff,0xffffffff)
AFTER=(5993,63,0x3e000000,0x3fe00000,0xbf900000,0x3fb00000,0xbf000000,0xbfc00000,
       0,1,0,1,0,0)

def check(raw,route,arm,mode,hz):
    admission.observe(route,arm,mode,hz)
    need=admission.need
    need(len(raw)==ROOT_LEN and raw.endswith(b'DTDROEND'),'root_unsealed')
    magic,nonce,pid,tid,requested,frame,pre,post,records,hz_,q0,q1,q2,q3=WIRE.unpack_from(raw)
    need(magic==b'DTDROR01' and nonce==arm['nonce'].encode('ascii') and
         (pid,tid,requested,frame,hz_)==(arm['pid'],arm['tid'],mode,41,hz),'root_ownership')
    need(pre<30 and post==(pre+1)%30 and 0<records<=54000,'root_bonekeys_ring')
    w=admission.WIRE.unpack_from(route)
    start,end=w[14:16]
    a=arm['action']
    need(a['begin']<=start<=q0<end<=q1<=a['ready']<q2<q3<arm['exit_end'],
         'root_action_time')
    rows=[SAMPLE.unpack_from(raw,WIRE.size+i*SAMPLE.size) for i in range(4)]
    need(all(row[:-1]==(BEFORE if i in (0,2) else AFTER) and any(row[-1])
             for i,row in enumerate(rows)), 'root_replay_value_presence')
    need(rows[0][-1]==rows[2][-1] and rows[1][-1]==rows[3][-1] and rows[0][-1]!=rows[1][-1],
         'root_replay_digest')
    return (rows[0][-1],rows[1][-1],records)

def run(case,exe,fixture):
    admission.run(case,exe,fixture)
    manifest=json.loads(admission.path_read(case/'representative-admission.private.json',32768).decode('utf-8-sig'),
                        object_pairs_hook=admission.no_duplicates)
    before_after=[]
    for mode,tag in enumerate(('off','on')):
        path=case/tag
        raw=admission.path_read(path/'vmd-root-witness.bin',ROOT_LEN)
        route=admission.path_read(path/'vmd-representative-route.bin',192)
        before_after.append(check(raw,route,manifest['arms'][tag],mode,manifest['clock_frequency']))
    admission.need(before_after[0]==before_after[1], 'root_off_on_parity')
    return {'status':'root_storage_and_native_undo_redo_qualified',
            'scope':'exact_18k_owned_import_untimed_native_windows_only',
            'original_controls':['seed38','seed_collision42','seed_collision46'],
            'late_restored_presence':[6881,6883,8033],
            'native_bonekeys_records':before_after[0][2],
            'elapsed_comparison':False}

if __name__=='__main__':
    try:
        if len(sys.argv)!=4: raise ValueError('arguments')
        result=run(*(Path(x) for x in sys.argv[1:]))
        print(json.dumps(result,sort_keys=True,separators=(',',':')))
    except (OSError,ValueError,KeyError,struct.error) as e:
        raise SystemExit('18k native Root witness did not qualify; no accepted result.') from e
