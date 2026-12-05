"""Private VMD bone-import A/B/A reducer; no raw evidence or identifiers in stdout."""
import hashlib
import json
import re
import struct
import sys
from pathlib import Path

HEADER=struct.Struct('<8s32s8Ii3I8q')
FOOTER=b'DTDVMEND'
N=12001
KEY_END=HEADER.size+N*60
POSE_END=KEY_END+36
UNDO_END=POSE_END+N*64
TOTAL=UNDO_END+len(FOOTER)
CASES=(('off-a1',0),('on-b',1),('off-a2',0))
PMX='2abdae8d082cad899a7fd8fa959fd468313a498563c781ccfc5f41bd45ca590f'
VMD='5996fcc9a75b978863f69a1f8dc8d3e115ed9e35e7470e59a0d6e3f7b3962f5c'
DIGEST=re.compile(r'[0-9a-f]{64}\Z')
NONCE=re.compile(r'[0-9a-f]{32}\Z')
META={'nonce','pmx','pmx_after','vmd','vmd_after','pe','pe_after','pid','tid','birth','import_begin','import_end','frequency'}
UINT32=2**32-1

def need(ok,reason):
    if not ok:raise ValueError(reason)

def bounded_int(x,lo,hi):
    return type(x) is int and lo<=x<=hi

def obj(pairs):
    ret={}
    for k,v in pairs:
        need(k not in ret,'manifest_duplicate_field')
        ret[k]=v
    return ret

def hash_bytes(b):
    return hashlib.sha256(b).hexdigest()

def check_graph(b):
    for i in range(N):
        at=HEADER.size+60*i
        need(struct.unpack_from('<III',b,at)==(i,max(i-1,0),i+1 if i+1<N else 0) and
             b[at+58:at+60]==b'\0\0','bone_graph')
        u=POSE_END+64*i
        need(struct.unpack_from('<iIII',b,u)==(i,0,0,0) and
             b[u+62:u+64]==b'\0\0','undo_graph')
    need(struct.unpack_from('<i',b,KEY_END)==(0,) and b[KEY_END+33:POSE_END]==bytes(3),
         'bone_pose_layout')

def parse_tape(raw,nonce,mode):
    need(type(raw) is bytes and len(raw)==TOTAL and raw[UNDO_END:]==FOOTER,'tape_size_or_footer')
    need(type(nonce) is str and NONCE.fullmatch(nonce) and int(nonce,16)!=0,'invalid_nonce')
    need(bounded_int(mode,0,1),'unknown_case_mode')
    (magic,n,pid,tid,records,bones,undoc,hits,admit,samples,cursor,maxf,undof,op,
      hz,opened,count,begin,end,cert,read_ticks,size)=HEADER.unpack_from(raw)
    need(magic==b'DTDVMD01' and n==nonce.encode('ascii') and 0<pid<=UINT32 and 0<tid<=UINT32,'tape_identity')
    need((records,bones,undoc,samples,cursor,maxf,undof,op,size)==
         (12000,1,12001,47,12000,12000,0,2,1332074),'tape_invariants')
    need((admit,hits)==(0,0) if mode==0 else (admit,hits)==(1,11999),'tail_route_unverified')
    need(1000<=hz<=10**10 and 0<opened<=count<=begin<end<=cert and
         cert-opened<=120*hz and 0<read_ticks<=end-begin,'qpc_scope')
    check_graph(raw)
    sections=(hash_bytes(raw[HEADER.size:KEY_END]),hash_bytes(raw[KEY_END:POSE_END]),
              hash_bytes(raw[POSE_END:UNDO_END]))
    return dict(pid=pid,tid=tid,first=opened,last=cert,hz=hz,hashes=sections,records=records,undo_entries=undoc,
                hint_hits=hits,read_samples=samples,open_to_certificate_ms=(cert-opened)*1000/hz,
                header_count_ms=(count-opened)*1000/hz,pre_loop_ms=(begin-count)*1000/hz,
                bone_loop_ms=(end-begin)*1000/hz,sampled_parse_total_ms=read_ticks*1000/hz)

def private_file(path,maximum,exact=None):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),
         'private_file_identity')
    size=path.stat().st_size
    need(0<size<=maximum and (exact is None or size==exact),'private_file_size')
    with path.open('rb') as h:
        buf=h.read(maximum+1)
    need(len(buf)==size,'private_file_changed')
    return buf

def reduce(root,manifest):
    need(root.is_dir() and not root.is_symlink() and type(manifest) is dict and
         set(manifest)=={name for name,_ in CASES},'case_set')
    exe=None;prior_end=0;freq=None;identities=set();nonces=set();bags=[]
    for tag,mode in CASES:
        m=manifest[tag]
        need(type(m) is dict and set(m)==META,'case_metadata')
        need(m['pmx']==m['pmx_after']==PMX and m['vmd']==m['vmd_after']==VMD and
             type(m['pe']) is str and DIGEST.fullmatch(m['pe']) and m['pe']==m['pe_after'],
             'fixture_image_continuity')
        exe=m['pe'] if exe is None else exe
        need(m['pe']==exe,'not_identical_exe')
        p,t,b=(m[k] for k in ('pid','tid','birth'))
        need(bounded_int(p,1,UINT32) and bounded_int(t,1,UINT32) and bounded_int(b,1,2**63-1)
             and (p,b) not in identities,'foreground_generation')
        need(type(m['nonce']) is str and m['nonce'] not in nonces,'nonce_reuse')
        d=root/tag
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'private_case_directory')
        start,end,clock=(m[k] for k in ('import_begin','import_end','frequency'))
        need(bounded_int(start,1,2**63-1) and bounded_int(end,start+1,2**63-1) and
             bounded_int(clock,1000,10**10) and end-start<=180*clock,'owned_import_witness')
        r=parse_tape(private_file(d/'vmd-load.bin',TOTAL,TOTAL),m['nonce'],mode)
        need(start<=r['first']<r['last']<=end and r['hz']==clock,'outside_owned_import')

        need((r['pid'],r['tid'])==(p,t) and r['first']>prior_end,'tape_owner_or_order')
        freq=r['hz'] if freq is None else freq
        need(r['hz']==freq,'qpc_frequency_changed')
        prior_end=r['last']
        identities.add((p,b));nonces.add(m['nonce']);bags.append(r)
    need(all(r['hashes']==bags[0]['hashes'] for r in bags),'bone_undo_or_pose_parity')
    labels=('records','undo_entries','hint_hits','read_samples','open_to_certificate_ms',
            'header_count_ms','pre_loop_ms','bone_loop_ms','sampled_parse_total_ms')
    return dict(status='owned_vmd_tail_comparison_qualified',exact_bone_graph=True,exact_undo_pose=True,
                exact_ordered_undo_slots=True,cases=[
                   dict(mode=mode,**{k:round(r[k],6) if type(r[k]) is float else r[k] for k in labels})
                   for (_,mode),r in zip(CASES,bags)],
                qualification='Native owned VMD bone import wall-time; sampled read is not total parse time. No FPS, core CPU or whole-load inference.')

def main():
    try:
        need(len(sys.argv)==2,'arguments')
        root=Path(sys.argv[1])
        data=private_file(root/'manifest.json',32768).decode('utf-8-sig')
        result=reduce(root,json.loads(data,object_pairs_hook=obj))
    except (OSError,ValueError,KeyError,TypeError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_evidence_unverified"}')
        return 2
    print(json.dumps(result,separators=(',',':'),allow_nan=False))
    return 0
if __name__=='__main__':raise SystemExit(main())
