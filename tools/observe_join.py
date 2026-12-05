"""Join ordinary UI observations, loader tape, and independent caller tape."""
from pathlib import Path
import json,struct,sys
import join_wire as loader
import qualify_sections as q
CALLER=struct.Struct('<8s32s6I2q')
CALLER_SEAL=b'DTDVCEND'
CALLER_SIZE=CALLER.size+8
OUTER=set('mode nonce pid tid birth frequency import_begin import_end pmx pmx_after vmd vmd_after pe pe_after ui_begin ui_end exit_end ui_witnesses dirty_quit_confirmed'.split())
UI=[{'frame':42,'visible':1,'goal_ik':0},{'frame':45,'lift':.875},{'frame':46,'visible':0,'goal_ik':1}]

def parse_caller(raw,c,pri):
    q.need(type(raw) is bytes and len(raw)==CALLER_SIZE and raw[-8:]==CALLER_SEAL,'caller_size_seal')
    magic,nonce,pid,tid,frame,dirty,physics,camera,hz,stamp=CALLER.unpack_from(raw)
    q.need(magic==b'DTDVMC01' and nonce==c['nonce'].encode('ascii') and
           (pid,tid,hz)==(c['pid'],c['tid'],c['frequency']),'caller_identity')
    q.need((frame,dirty,physics,camera)==(37,1,1,0),'caller_flags')
    q.need(c['import_begin']<=pri['capture_qpc']<=stamp<=c['import_end'],'caller_not_after_same_load')
    return dict(dirty_after=True,physics_pending_after=True,running_camera_mode=False)

def reduce(rootmeta,fetch):
    q.need(type(rootmeta) is dict and set(rootmeta)==set(q.CASES),'case_set')
    merged={};prior=0
    for name in q.CASES:
        c=rootmeta[name]
        q.need(type(c) is dict and c.keys()==OUTER,'ui_manifest_fields')
        q.need(q.normalized_eq(c['ui_witnesses'],UI) and c['dirty_quit_confirmed'] is True,'ui_witnesses')
        a,z,quit=c['ui_begin'],c['ui_end'],c['exit_end']
        q.need(q.natural(c['import_begin'],prior+1,q.I63) and q.natural(a,c['import_end'],q.I63) and
               q.natural(z,a+1,q.I63) and q.natural(quit,z+1,q.I63) and
               q.natural(c['frequency'],1000,10**10) and quit-c['import_end']<=45*c['frequency'],
               'private_ui_clock')
        pri=loader.parse(fetch(name,'vmd-multisection.bin',loader.SIZE),c)
        flags=parse_caller(fetch(name,'vmd-multisection.bin.caller',CALLER_SIZE),c,pri)
        staged={k:v for k,v in c.items() if k in q.FIELDS}
        merged[name]={**staged,**pri,**flags, 'model_bones':5, 'ik_chains':1,
                      'loader_completed':True,'tail_requested':False,'declined_records':0,
                      'undo_operation':2,'witnesses':q.WITNESSES}
        prior=quit
    passed=q.reduce(merged)
    return dict(passed,independent_ui_morph_ik_visibility=True,caller_dirty_and_physics_flags=True,
                bone_values_from_native_key_records=True,render_checked=False,
                qualification='Owned valid VMD 2.0 editor witnesses; no camera, viewport, timing or generic parser claim.')

def main(root):
    q.need(root.is_dir() and not root.is_symlink(),'private_root')
    rootmeta=json.loads(loader.private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=q.unique)
    def fetch(name,leaf,size):
        case=root/name
        q.need(case.is_dir() and not case.is_symlink() and case.resolve().parent==root.resolve(),'private_case')
        return loader.private(case/leaf,size)
    return reduce(rootmeta,fetch)

if __name__=='__main__':
    try:
        q.need(len(sys.argv)==2,'argument')
        print(json.dumps(main(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (ValueError,OSError,KeyError,TypeError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_multisection_ui_unverified"}')
        sys.exit(2)
