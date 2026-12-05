"""Reduce private four-stage VMD keyboard/control witness; no raw exports."""
import json,math,os,re,struct,sys
from pathlib import Path

HEAD=struct.Struct('<8s32s12I2q')
KEY=struct.Struct('<III16s7f4B')
SNAP=struct.Struct('<i60s')
SEAL=b'DTDVTEND'
MAGIC=b'DTDVTN01'
PMX='2abdae8d082cad899a7fd8fa959fd468313a498563c781ccfc5f41bd45ca590f'
VMD='f50da2bd8b269775132dcfc33835d91a9044c3af7b2cca79964f67433b9ddbb4'
CASES={'off':0,'on':1}
UI={
    1:(37,37,True,False),2:(45,37,False,True),
    3:(37,37,True,False),4:(100,100,True,False),
}
SIZES=(1512,652,652,972)
ORDER=(0,1,3,2,4,5,7,6,8)
FRAMES=(0,39,42,45,48,102,105,108,111)
VALUES=(0,.125,.5,-.75,.875,.125,.5,-.75,.875)
CURVES=bytes((20,)*8+(107,)*8)
META=set('nonce pmx pmx_after vmd vmd_after pe pe_after pid tid birth boot boot_after frequency launch_begin exit_end valid_exit ui'.split())
EVENT=set('tag begin end before_frame after_frame undo_enabled redo_enabled owned_model modal_free'.split())
ID31=(1<<32)-1
I63=(1<<63)-1

def need(ok,tag):
    if not ok: raise ValueError(tag)
def integer(x,a,b):
    return type(x) is int and a<=x<=b
def pair_obj(pairs):
    out={}
    for k,v in pairs:
        need(k not in out,'duplicate_json_key')
        out[k]=v
    return out

def private_read(path,size=None,maximum=32768):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),'private_file')
    st=path.stat()
    need(0<st.st_size<=maximum and (size is None or st.st_size==size),'private_file_size')
    def ident(info): return (info.st_dev,info.st_ino,info.st_size,info.st_mtime_ns)
    with path.open('rb') as f:
        a=os.fstat(f.fileno()); b=f.read(maximum+1); z=os.fstat(f.fileno())
    need(len(b)==st.st_size and ident(st)==ident(a)==ident(z)==ident(path.stat()),'private_file_changed')
    return b

def parse(raw,tag,m,mode):
    need(type(raw) is bytes and len(raw)==SIZES[tag-1] and raw.endswith(SEAL),'tape_size_or_seal')
    magic,n,pid,tid,t,fast,admit,hits,frame,cursor,latest,nkeys,npre,nsnap,hz,qpc=HEAD.unpack_from(raw)
    need(magic==MAGIC and n==m['nonce'].encode('ascii') and (pid,tid,t,fast)==(m['pid'],m['tid'],tag,mode),'tape_identity')
    ao=int(mode==1 and tag==1)
    need((admit,hits)==(ao,ao),'tail_route')
    need(frame==UI[tag][1] and 0<=cursor<30 and 0<=latest<30,'frame_or_cursor')
    need(hz==m['frequency'] and 0<qpc<=I63,'tape_clock')
    need((nkeys,npre,nsnap)==(9,9 if tag==1 else 0,5 if tag in (1,4) else 0),'tape_counts')
    at=HEAD.size
    keys=tuple(raw[at+i*KEY.size:at+(i+1)*KEY.size] for i in range(nkeys))
    at+=nkeys*KEY.size
    pre=tuple(raw[at+i*KEY.size:at+(i+1)*KEY.size] for i in range(npre))
    at+=npre*KEY.size
    snaps=tuple(SNAP.unpack_from(raw,at+SNAP.size*i) for i in range(nsnap))
    need(at+nsnap*SNAP.size+len(SEAL)==len(raw),'section_overflow')
    return (qpc,cursor,latest,keys,pre,snaps,hits)

def same_alloc_cleared(key,new_next=None):
    b=bytearray(key)
    b[56]=0
    if new_next is not None: struct.pack_into('<I',b,8,new_next)
    return bytes(b)

def graph(block,occupied,initial=False):
    for j,i in enumerate(ORDER[:occupied]):
        f,p,n,c,x,y,z,qx,qy,qz,qw,allocated,physics,r1,r2=KEY.unpack(block[i])
        need((f,p,n)==(FRAMES[j],ORDER[j-1] if j else 0,ORDER[j+1] if j+1<occupied else 0)
             and all(math.isfinite(e) for e in (x,y,z,qx,qy,qz,qw))
             and (r1,r2)==(0,0) and allocated in (0,1) and physics in (0,1),'graph_link_or_field')
        if j:
            want=int(occupied==5 or j>=5)
            need((x,y,z,qx,qy,qz,qw,c,allocated,physics)==(VALUES[j],0,0,0,0,0,1,CURVES,want,0),'fixture_payload')
        if initial:
            need(allocated==0,'initial_allocation')
    for i in ORDER[occupied:]:
        f,p,n,c,x,y,z,qx,qy,qz,qw,allocated,physics,r1,r2=KEY.unpack(block[i])
        need((f,p,n,allocated,r1,r2)==(0,0,0,0,0,0) and
             all(math.isfinite(e) for e in (x,y,z,qx,qy,qz,qw)),'unused_slot')

def reduce(env,fetch):
    need(type(env) is dict and set(env)==set(CASES),'case_set')
    pairs=set();nonces=set();previous_end=0;hz=None;boot=None;image=None;observed=[]
    for name,mode in CASES.items():
        m=env[name]
        need(type(m) is dict and set(m)==META,'case_fields')
        need(m['pmx']==m['pmx_after']==PMX and m['vmd']==m['vmd_after']==VMD and
             type(m['pe']) is str and re.fullmatch('[0-9a-f]{64}',m['pe']) and m['pe']==m['pe_after'],'asset_continuity')
        need(type(m['nonce']) is str and re.fullmatch('[0-9a-f]{32}',m['nonce']) and
             int(m['nonce'],16)>0 and m['nonce'] not in nonces,'nonce_scope')
        p,t,b=m['pid'],m['tid'],m['birth']
        boot=m['boot'] if boot is None else boot
        need(integer(m['boot'],1,I63) and m['boot']==boot==m['boot_after'] and integer(b,boot+1,I63),
             'device_boot_identity')
        need(integer(p,1,ID31) and integer(t,1,ID31) and integer(b,1,I63) and
             (p,b) not in pairs and (not pairs or b>max(x[1] for x in pairs)),'process_generation')
        pairs.add((p,b));nonces.add(m['nonce'])
        image=m['pe'] if image is None else image
        hz=m['frequency'] if hz is None else hz
        low,high=m['launch_begin'],m['exit_end']
        need(m['pe']==image and integer(m['frequency'],1000,10**10) and m['frequency']==hz and
             m['valid_exit'] is True and integer(low,previous_end+1,I63) and
             integer(high,low+1,I63) and high-low<=hz*180,'process_clock_envelope')
        previous_end=high
        need(type(m['ui']) is list and len(m['ui'])==4,'ui_count')
        last=low
        stages=[]
        for tag,event in enumerate(m['ui'],1):
            need(type(event) is dict and set(event)==EVENT and integer(event['tag'],tag,tag),'ui_shape')
            bf,af,u,r=UI[tag]
            need(integer(event['before_frame'],bf,bf) and integer(event['after_frame'],af,af) and
                 event['undo_enabled'] is u and event['redo_enabled'] is r and
                 event['owned_model'] is True and event['modal_free'] is True,'ui_readback')
            begin,end=event['begin'],event['end']
            need(integer(begin,last+1,high-2) and integer(end,begin+1,high-1),'ui_qpc_scope')
            stage=parse(fetch(name,tag),tag,m,mode)
            need(begin<=stage[0]<=end,'ui_tape_join')
            stages.append(stage);last=end
        s1,s2,s3,s4=stages
        c=s1[1]
        need((s1[2],s2[1],s2[2],s3[1],s3[2],s4[1],s4[2])==
             (c,(c-1)%30,c,c,c,(c+1)%30,(c+1)%30),'undo_ring_sequence')
        first,pre=s1[3:5]
        undone,redone,second=s2[3],s3[3],s4[3]
        graph(pre,1,True);graph(first,5);graph(undone,1,True);graph(redone,5);graph(second,9)
        need(undone==pre and redone==first,'undo_redo_bytes')
        need(tuple((i,pre[i]) for i in range(5))==s1[5],'first_snapshot_bytes')
        need(tuple((i,same_alloc_cleared(redone[i])) for i in range(4,9))==s4[5],'second_snapshot_bytes')
        need(tuple(same_alloc_cleared(first[i],5 if i==4 else None) for i in range(5))==second[:5],
             'preexisting_key_continuity')
        observed.append((tuple(stage[1:6] for stage in stages),s1[6],s4[6]))
    need(observed[0][0]==observed[1][0],'off_on_storage_bytes')
    return {'status':'passed','cases':2,'stages_per_case':4,'undo_redo_bytes_match':True,
            'preexisting_keys_preserved':True,'on_first_hint_hits':observed[1][1],
            'on_second_hint_hits':observed[1][2],'qualification':'Owned Windows UI/byte parity; no speed result.'}

def path_run(root):
    need(root.is_dir() and not root.is_symlink(),'private_root')
    env=json.loads(private_read(root/'envelope.json').decode('utf-8-sig'),object_pairs_hook=pair_obj)
    def fetch(name,tag):
        case=root/name
        need(case.is_dir() and not case.is_symlink() and case.resolve().parent==root.resolve(),'private_case')
        return private_read(case/f'tiny.{tag}',SIZES[tag-1])
    return reduce(env,fetch)

if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'argument')
        print(json.dumps(path_run(Path(sys.argv[1])),separators=(',',':')))
    except (ValueError,KeyError,OSError,TypeError,struct.error,UnicodeError) as e:
        # Print an allowlisted class, not a raw error that can include paths/identifiers.
        print('Owned tiny VMD evidence rejected.',file=sys.stderr)
        sys.exit(2)
