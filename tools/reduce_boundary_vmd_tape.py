"""Qualified private DTD valid two-bone boundary sidecar; no raw output."""
import json,os,re,struct,sys
from pathlib import Path

HEADER=struct.Struct('<8s32s13I6q')
MAGIC=b'DTDVPB01'
SEAL=b'DTDVBEND'
SIZE=HEADER.size+len(SEAL)
PMX='3a1063587d5061e97f1d2d31e930da8ab777f798b14e07947f26e9b1d6a9048d'
VMD='b9cc7fb6d163e00b216d08843c60a7f83af5c092aa990e09bd467341c91e63cd'
CASES=(('off',0),('on',1))
META=set('nonce pmx pmx_after vmd vmd_after pe pe_after pid tid birth import_begin import_end frequency'.split())
I63=(1<<63)-1
U32=(1<<32)-1

def need(ok,reason):
    if not ok:raise ValueError(reason)
def number(x,a,b):
    return type(x) is int and a<=x<=b
def unique(pairs):
    out={}
    for k,v in pairs:
        need(k not in out,'duplicate_field')
        out[k]=v
    return out

def private(path,maximum,exact=None):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),'private_file')
    def ident(s): return s.st_dev,s.st_ino,s.st_size,s.st_mtime_ns
    initial=path.stat()
    need(0<initial.st_size<=maximum and (exact is None or exact==initial.st_size),'file_size')
    with path.open('rb') as f:
        opened=os.fstat(f.fileno()); b=f.read(maximum+1);closed=os.fstat(f.fileno())
    need(len(b)==initial.st_size and ident(initial)==ident(opened)==ident(closed)==ident(path.stat()),
         'file_changed')
    return b

def parse(raw,m,mode):
    need(type(raw) is bytes and len(raw)==SIZE and raw[HEADER.size:]==SEAL,'length_or_seal')
    (magic,nonce,pid,tid,requested,count,reason,ordinal,slot,frame,x,y,z,physics,roots,
     hz,qpc,before,after,restored,final)=HEADER.unpack_from(raw)
    need(magic==MAGIC and nonce==m['nonce'].encode('ascii') and
         (pid,tid,hz)==(m['pid'],m['tid'],m['frequency']) and requested==mode,'native_owner_or_mode')
    need(m['import_begin']<=qpc<=m['import_end'],'outside_owned_import')
    need((slot,frame,x,y,z,physics,roots)==(6,5,0x3f200000,0x80000000,0x00000000,1,11999),
         'child_sign_or_ordinary_root_witness')
    start=54+4*111
    need(final==54+12000*111,'bone_end_cursor')
    if mode==1:
        need((count,reason,ordinal,before,after,restored)==(4,2,4,start,start+111,start),
             'signed_name_boundary_rewind')
    else:
        need((count,reason,ordinal,before,after,restored)==(0,0,0,0,0,0),'off_not_pure_control')
    return (slot,frame,x,y,z,physics,roots,final)

def reduce(m,fetch):
    need(type(m) is dict and set(m)=={name for name,_ in CASES},'case_set')
    nonce=set();uids=set();prev_end=0;prev_birth=0;hz=None;exe=None;ref=None
    for name,mode in CASES:
        a=m[name]
        need(type(a) is dict and set(a)==META,'case_metadata')
        need(a['pmx']==a['pmx_after']==PMX and a['vmd']==a['vmd_after']==VMD and
             type(a['pe']) is str and re.fullmatch('[0-9a-f]{64}',a['pe']) and a['pe']==a['pe_after'],
             'asset_continuity')
        exe=a['pe'] if exe is None else exe
        p,t,b=(a[k] for k in ('pid','tid','birth'))
        need(a['pe']==exe and number(p,1,U32) and number(t,1,U32) and number(b,prev_birth+1,I63)
             and (p,b) not in uids,'exe_or_child_generation')
        s=a['nonce']
        need(type(s) is str and re.fullmatch('[0-9a-f]{32}',s) and int(s,16)!=0 and s not in nonce,'nonce')
        first,last,clock=(a[k] for k in ('import_begin','import_end','frequency'))
        hz=clock if hz is None else hz
        need(number(first,prev_end+1,I63) and number(last,first+1,I63) and
             number(clock,1000,10**10) and clock==hz and last-first<=180*clock,'import_envelope')
        result=parse(fetch(name),a,mode)
        ref=result if ref is None else ref
        need(result==ref,'off_on_graph_certificate')
        nonce.add(s);uids.add((p,b));prev_end=last;prev_birth=b
    return {'status':'owned_vmd_boundary_qualified','cases':2,'native_cursor_restored':True,
            'native_final_cursor_matched':True,'child_signed_position_bits_matched':True,
            'root_graph_certified':True,'off_packed_records':0,'on_packed_records_before_decline':4,
            'qualification':'Authored valid two-bone CP932 boundary only; no timing or general VMD parser claim.'}

def path_run(root):
    need(root.is_dir() and not root.is_symlink(),'private_root')
    m=json.loads(private(root/'manifest.json',16384).decode('utf-8-sig'),object_pairs_hook=unique)
    def fetch(name):
        d=root/name
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'private_case')
        return private(d/'vmd-boundary.bin',SIZE,SIZE)
    return reduce(m,fetch)

if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'argument')
        print(json.dumps(path_run(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (ValueError,TypeError,KeyError,OSError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_boundary_evidence_unverified"}')
        sys.exit(2)
