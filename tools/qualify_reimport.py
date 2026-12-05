"""Qualify sealed native frame-41 reimport/caller/Undo/Redo on an exact held PMM."""
from pathlib import Path
import json,os,re,struct,sys
H=struct.Struct('<8s32s8I7q')
A=struct.Struct('<8s32s7I2q')
S=struct.Struct('<8s32s6I7q')
SEAL=b'DTDVREND'
PMX='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411'
VMD='d549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358'
CASES=('off','on')
FIELDS=set('mode nonce pid tid birth frequency pmx pmx_after vmd vmd_after pe pe_after pmm pmm_after reopened_frame initial_undo initial_redo actions exit_end'.split())
ROW=set('tag begin end before_frame after_frame undo_enabled redo_enabled owned_editor modal_free'.split())
I63=(1<<63)-1

def need(ok,why):
    if not ok:raise ValueError(why)
def number(v,lo,hi):
    return type(v) is int and lo<=v<=hi
def digest(v):
    return type(v) is str and re.fullmatch('[0-9a-f]{64}',v) and int(v,16)!=0

def body(raw,c):
    need(type(raw) is bytes and len(raw)==424 and raw[-8:]==SEAL,'loader_tape_bounds')
    (magic,nonce,pid,tid,mode,packed,frame,uc,selectors,ring,hz,stamp,*cur)=H.unpack_from(raw)
    need(magic==b'DTDVMR01' and nonce==c['nonce'].encode('ascii') and
         (pid,tid,mode,hz)==tuple(c[k] for k in ('pid','tid','mode','frequency')),'loader_identity')
    need(packed==mode*9 and frame==41 and 1<=uc<=27 and 1<=selectors<=6 and 0<=ring<30 and
         tuple(cur)==(54,1053,1149,1165,1285),'loader_scope')
    chunks=tuple(raw[H.size+32*i:H.size+32*(i+1)] for i in range(9))
    need(all(any(chunk) for chunk in chunks),'empty_section_digest')
    return stamp,ring,uc,selectors,chunks

def snapshot(raw,c,lo,core,mode):
    need(type(raw) is bytes and len(raw)==128 and raw[-8:]==SEAL,'snapshot_tape_bounds')
    (magic,nonce,pid,tid,req,mem,why,phase,hz,qpc,initial,prep,commit,bone_end,final)=S.unpack_from(raw)
    need(magic==b'DTDVSQ01' and nonce==c['nonce'].encode('ascii') and
         (pid,tid,req,hz)==(c['pid'],c['tid'],mode,c['frequency']),'snapshot_identity')
    need(lo<=qpc<=core and phase==5 and why==0 and mem==mode*9 and
         (initial,prep,commit,bone_end,final)==(54,54,1053 if mode else 54,1053,1285),'snapshot_memory_commit_scope')

def action(raw,c,tag,lo,hi,wanted_ring):
    need(type(raw) is bytes and len(raw)==188 and raw[-8:]==SEAL,'action_tape_bounds')
    magic,nonce,pid,tid,actual,fr,ring,a,b,hz,stamp=A.unpack_from(raw)
    need(magic==b'DTDVMR02' and nonce==c['nonce'].encode('ascii') and
         (pid,tid,actual,fr,ring,hz)==(c['pid'],c['tid'],tag,41,wanted_ring,c['frequency']),
         'history_owner_frame_ring')
    need((a,b)==((1,1) if tag==1 else (0,0)) and lo<=stamp<=hi,'actual_caller_or_action_scope')
    digests=tuple(raw[A.size+32*i:A.size+32*(i+1)] for i in range(3))
    need(all(any(blob) for blob in digests),'empty_action_digest')
    return stamp,digests

def reduce(m,fetch):
    need(type(m) is dict and set(m)==set(CASES),'cases')
    ref=None;last=0;born=0;hertz=None;pe=None;pmm=None;uids=set();nonces=set()
    for mode,name in enumerate(CASES):
        c=m[name];need(type(c) is dict and set(c)==FIELDS and number(c['mode'],mode,mode),'case_metadata')
        need(c['pmx']==c['pmx_after']==PMX and c['vmd']==c['vmd_after']==VMD and
             digest(c['pe']) and digest(c['pmm']) and c['pe_after']==c['pe'] and c['pmm_after']==c['pmm'],
             'held_assets')
        pe=c['pe'] if pe is None else pe
        pmm=c['pmm'] if pmm is None else pmm
        need(c['pe']==pe and c['pmm']==pmm,'same_reopened_pmm_and_exe')
        p,t,b=(c[k] for k in ('pid','tid','birth'));z=c['nonce'];hz=c['frequency']
        hertz=hz if hertz is None else hertz
        need(number(p,1,2**32-1) and number(t,1,2**32-1) and number(b,born+1,I63) and
             (p,b) not in uids and type(z) is str and re.fullmatch('[0-9a-f]{32}',z) and
             int(z,16)!=0 and z not in nonces and number(hz,1000,10**10) and hz==hertz,
             'fresh_process_qpc_nonce')
        need(number(c['reopened_frame'],37,37) and c['initial_undo'] is False and c['initial_redo'] is False,
             'fresh_reopened_history')
        uids.add((p,b));nonces.add(z);born=b
        core,cursor,n,sel,bytes8=body(fetch(name,'vmd-reimport.bin',424),c)
        pre=bytes8[:3];post=bytes8[3:6]
        need(all(x!=y for x,y in zip(pre,post)),'fixture_no_section_change')
        rows=c['actions']
        need(type(rows) is list and len(rows)==3,'ui_actions')
        seen=[]
        for tag,e in enumerate(rows,1):
            bf,af,u,r=((41,41,True,False),(46,41,False,True),(41,41,True,False))[tag-1]
            need(type(e) is dict and set(e)==ROW and number(e['tag'],tag,tag) and
                 number(e['before_frame'],bf,bf) and number(e['after_frame'],af,af) and e['undo_enabled'] is u and
                 e['redo_enabled'] is r and e['owned_editor'] is True and e['modal_free'] is True,'ui_state')
            lo,hi=e['begin'],e['end']
            need(number(lo,last+1,I63) and number(hi,lo+1,I63) and hi-lo<=180*hz,'ui_action_order')
            suffix=('.caller','.undo','.redo')[tag-1]
            stamp,state=action(fetch(name,'vmd-reimport.bin'+suffix,188),c,tag,lo,hi,
                               (cursor-1)%30 if tag==2 else cursor)
            if tag==1:
                need(lo<=core<=stamp<=hi,'loader_before_actual_caller')
                snapshot(fetch(name,'vmd-reimport.bin.snap',128),c,lo,core,mode)
            need(state[1:]==post[1:],'legacy_morph_display_survival')
            if tag==2:need(state[0]==bytes8[8] and state[0]!=post[0],'undo_missing_normalized_baseline')
            else:need(state==post,'committed_or_redone_storage')
            seen.append(state);last=hi
        quit=c['exit_end'];need(number(quit,last+1,I63),'process_exit_scope');last=quit
        evidence=(cursor,n,sel,bytes8,seen)
        ref=evidence if ref is None else ref
        need(evidence==ref,'off_on_exact_payload_mismatch')
    return {'status':'owned_vmd_preexisting_reimport_qualified','cases':2,'snapshot_memory_records_on':9,
            'native_section_cursors_match':True,'exact_preexisting_and_commit_match':True,
            'exact_bone_undo_redo_match':True,'legacy_morph_display_persistence_matched':True,
            'qualification':'Held reopened owned PMM only; no rendered, performance, or generic compatibility claim.'}

def unique(pairs):
    ret={}
    for k,v in pairs:
        need(k not in ret,'duplicate_meta')
        ret[k]=v
    return ret
def private(path,max_size):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),'private_path')
    with path.open('rb') as f:
        a=os.fstat(f.fileno());data=f.read(max_size+1);z=os.fstat(f.fileno())
    need(a.st_size==z.st_size==len(data) and 0<len(data)<=max_size and a.st_mtime_ns==z.st_mtime_ns,'file_changed')
    return data
def run(root):
    need(root.is_dir() and not root.is_symlink(),'private_root')
    m=json.loads(private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=unique)
    def fetch(name,leaf,size):
        d=root/name
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'private_case')
        return private(d/leaf,size)
    return reduce(m,fetch)
if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'args')
        print(json.dumps(run(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,KeyError,TypeError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_preexisting_reimport_unverified"}')
        sys.exit(2)
