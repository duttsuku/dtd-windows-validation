"""Offline qualifier for a future native owned multi-section VMD receipt."""
from pathlib import Path
import json,os,re,sys
import make_sections as fixture
CASES=('off','on')
FIELDS=set('mode nonce pid tid birth frequency import_begin import_end capture_qpc pmx pmx_after vmd vmd_after pe pe_after current_frame model_bones ik_chains running_camera_mode loader_completed tail_requested packed_records declined_records offsets observed byte_sha undo_operation dirty_after physics_pending_after witnesses'.split())
SECTIONS=('bone_keys','ordered_undo_bone_keys','undo_bone_pose','morph_keys','display_ik_keys')
WITNESSES=[{'frame':42,'root_x':.5,'visible':1,'goal_ik':0},
           {'frame':45,'lift':.875,'goal_x':.375},
           {'frame':46,'root_x':-.75,'visible':0,'goal_ik':1}]
I63=(1<<63)-1

def need(value,name):
    if not value:raise ValueError(name)
def natural(n,lo,hi):return type(n) is int and lo<=n<=hi
def sha(s):return type(s) is str and bool(re.fullmatch('[0-9a-f]{64}',s)) and int(s,16)!=0
def normalized_eq(a,b):
    if type(a) is not type(b):
        return False
    if isinstance(a,dict):
        return a.keys()==b.keys() and all(normalized_eq(a[k],b[k]) for k in a)
    if isinstance(a,list):
        return len(a)==len(b) and all(normalized_eq(x,y) for x,y in zip(a,b))
    return a==b

def reduce(raw):
    _,_,want=fixture.get()
    need(type(raw) is dict and set(raw)==set(CASES),'cases')
    prior_end=0;prior_birth=0;uids=set();nonces=set();hz=None;image=None;hashes=None
    for i,name in enumerate(CASES):
        c=raw[name]
        need(type(c) is dict and set(c)==FIELDS,'receipt_fields')
        need(natural(c['mode'],i,i) and natural(c['packed_records'],9*i,9*i) and
             natural(c['declined_records'],0,0) and c['tail_requested'] is False,'packed_route')
        need(c['pmx']==c['pmx_after']==want['pmx'] and c['vmd']==c['vmd_after']==want['vmd'] and
             sha(c['pe']) and c['pe']==c['pe_after'],'asset_continuity')
        image=c['pe'] if image is None else image
        need(image==c['pe'],'exe_mismatch')
        p,t,birth=(c[k] for k in ('pid','tid','birth'))
        nonce=c['nonce']
        need(type(nonce) is str and re.fullmatch('[0-9a-f]{32}',nonce) and int(nonce,16)!=0 and nonce not in nonces and
             natural(p,1,(1<<32)-1) and natural(t,1,(1<<32)-1) and
             natural(birth,prior_birth+1,I63) and (p,birth) not in uids,'fresh_child')
        begin,end,cert,clock=(c[k] for k in ('import_begin','import_end','capture_qpc','frequency'))
        hz=clock if hz is None else hz
        need(natural(clock,1000,10**10) and clock==hz and natural(begin,prior_end+1,I63) and
             natural(end,begin+1,I63) and natural(cert,begin,end) and end-begin<=180*clock,'qpc_scope')
        need(natural(c['current_frame'],37,37) and natural(c['model_bones'],5,5) and
             natural(c['ik_chains'],1,1) and c['running_camera_mode'] is False and
             c['loader_completed'] is True and c['dirty_after'] is True and
             c['physics_pending_after'] is True and natural(c['undo_operation'],2,2),'caller_or_model')
        need(normalized_eq(c['offsets'],want['offsets']),'later_section_cursor')
        need(normalized_eq(c['observed'],want['expected']),'effective_section_keys')
        need(normalized_eq(c['witnesses'],WITNESSES),'live_pose_morph_visibility_ik')
        need(type(c['byte_sha']) is dict and set(c['byte_sha'])==set(SECTIONS) and
             all(sha(c['byte_sha'][k]) for k in SECTIONS),'native_slot_payload_scope')
        hashes=c['byte_sha'] if hashes is None else hashes
        need(hashes==c['byte_sha'],'native_slot_payload_parity')
        nonces.add(nonce);uids.add((p,birth));prior_end=end;prior_birth=birth
    return {'status':'owned_vmd_multisection_qualified','cases':2,'packed_bones_on':9,
            'morph_keys_match':3,'display_ik_keys_match':4,'section_cursors_match':True,
            'exact_bone_undo_match':True,'live_pose_match':True,
            'qualification':'Owned valid VMD 2.0 multi-section fixture; no performance or generic parser inference.'}

def unique(pairs):
    d={}
    for k,v in pairs:
        need(k not in d,'duplicate_json')
        d[k]=v
    return d

def through_file(file):
    need(file.is_file() and not file.is_symlink() and 0<file.stat().st_size<=32768,'receipt_path')
    with file.open('rb') as f:
        a=os.fstat(f.fileno());x=f.read(32769);z=os.fstat(f.fileno())
    need(a.st_size==z.st_size==len(x) and a.st_mtime_ns==z.st_mtime_ns,'receipt_changed')
    return reduce(json.loads(x.decode('utf-8-sig'),object_pairs_hook=unique))
if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'args')
        print(json.dumps(through_file(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (ValueError,TypeError,KeyError,OSError,UnicodeError,OverflowError):
        print('{"status":"owned_vmd_multisection_unverified"}')
        sys.exit(2)
