"""Join private packed reader evidence with exact always-tail-on primary proof."""
import json,os,struct,sys
from pathlib import Path
import reduce_owned_vmd_tape as primary

PACK=struct.Struct('<8s32s8I10q')
MAGIC=b'DTDVPK01'
SEAL=b'DTDVPEND'
COUNT=PACK.size+len(SEAL)
CASES=(('off-a1',0),('on-b',1),('off-a2',0))
SAMPLES=188
MAX_I64=(1<<63)-1
need=primary.need
bounded_int=primary.bounded_int

def read(path,maximum,exact=None):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),
         'private_file_identity')
    def ident(st):
        return st.st_dev,st.st_ino,st.st_size,st.st_mtime_ns
    st=path.stat()
    need(0<st.st_size<=maximum and (exact is None or st.st_size==exact),'private_file_size')
    with path.open('rb') as f:
        a=os.fstat(f.fileno()); blob=f.read(maximum+1); z=os.fstat(f.fileno())
    need(len(blob)==st.st_size and ident(st)==ident(a)==ident(z)==ident(path.stat()),'private_file_changed')
    return blob

def parse_pack(blob,m,mode,outer,clock):
    need(type(blob) is bytes and len(blob)==COUNT and blob[PACK.size:]==SEAL,'packed_size_or_seal')
    magic,nonce,pid,tid,requested,packed,pc,gc,hits,admit,hz,begin,end,psum,gsum,pmax,gmax,sz,b0,b1=PACK.unpack_from(blob)
    need(magic==MAGIC and type(m['nonce']) is str and nonce==m['nonce'].encode('ascii') and
         (pid,tid,hz)==(m['pid'],m['tid'],m['frequency']),'packed_identity')
    need((requested,packed,pc,gc,hits,admit,sz,b0,b1)==
         (mode,12000*mode,SAMPLES,SAMPLES,11999,1,1332074,54,1332054),'packed_route_or_ordinal')
    opened,count,pbegin,pend,cert=clock
    lo,hi=outer
    need(lo<=opened<=count<=pbegin<=begin<end<=pend<=cert<=hi,'packed_primary_clock_join')
    full=end-begin
    for total,maximum in ((psum,pmax),(gsum,gmax)):
        need(0<=maximum<=min(total,10**12) and total<=SAMPLES*maximum<=MAX_I64,
             'packed_sample_bounds')
    need(psum+gsum<=full,'packed_sample_overlap')
    scale=1000/hz
    return dict(packed_mode=requested,packed_records=packed,tail_hint_hits=hits,
                parser_samples=pc,registrar_samples=gc,
                logical_record_read_calls=packed+26*(12000-packed),
                bone_loop_ms=full*scale,sampled_parser_total_ms=psum*scale,
                sampled_registrar_total_ms=gsum*scale,parser_sample_max_ms=pmax*scale,
                registrar_sample_max_ms=gmax*scale)

def reduce(manifest,fetch):
    need(type(manifest) is dict and set(manifest)=={n for n,_ in CASES},'case_set')
    exe=None;prior_outer=0;prior_birth=0;frequency=None;identities=set();nonces=set();bags=[];baseline=None
    for name,mode in CASES:
        m=manifest[name]
        need(type(m) is dict and set(m)==primary.META,'case_metadata')
        need(m['pmx']==m['pmx_after']==primary.PMX and m['vmd']==m['vmd_after']==primary.VMD and
             type(m['pe']) is str and primary.DIGEST.fullmatch(m['pe']) and m['pe']==m['pe_after'],
             'asset_continuity')
        exe=m['pe'] if exe is None else exe
        need(m['pe']==exe,'not_identical_exe')
        p,t,b=(m[k] for k in ('pid','tid','birth'))
        need(bounded_int(p,1,primary.UINT32) and bounded_int(t,1,primary.UINT32) and
             bounded_int(b,prior_birth+1,MAX_I64) and (p,b) not in identities,'process_generation')
        n=m['nonce']
        need(type(n) is str and primary.NONCE.fullmatch(n) and int(n,16)!=0 and n not in nonces,'nonce_scope')
        lo,hi,hz=(m[k] for k in ('import_begin','import_end','frequency'))
        need(bounded_int(lo,prior_outer+1,MAX_I64) and bounded_int(hi,lo+1,MAX_I64) and
             bounded_int(hz,1000,10**10) and hi-lo<=180*hz,'import_envelope')
        frequency=hz if frequency is None else frequency
        need(hz==frequency,'qpc_frequency_changed')
        pri=fetch(name,'vmd-load.bin',primary.TOTAL)
        # PACK mode varies; tail mode must be proven ON in all cases.
        ref=primary.parse_tape(pri,n,1)
        need((ref['pid'],ref['tid'],ref['hz'])==(p,t,hz) and lo<=ref['first']<ref['last']<=hi,
             'primary_process_scope')
        baseline=ref['hashes'] if baseline is None else baseline
        need(ref['hashes']==baseline,'bone_undo_or_pose_parity')
        original_hz,opened,count,pbegin,pend,cert,*_=primary.HEADER.unpack_from(pri)[-8:]
        need(original_hz==hz,'primary_clock_scope')
        bags.append(parse_pack(fetch(name,'vmd-pack.bin',COUNT),m,mode,(lo,hi),
                               (opened,count,pbegin,pend,cert)))
        identities.add((p,b));nonces.add(n);prior_outer=hi;prior_birth=b
    metrics=('bone_loop_ms','sampled_parser_total_ms','sampled_registrar_total_ms')
    def compare(key):
        a1,b,a2=(row[key] for row in bags)
        drift=abs(a1-a2); delta=b-(a1+a2)/2
        return dict(control_drift_ms=round(drift,6),b_minus_control_mean_ms=round(delta,6),
                    b_outside_controls='lower' if b<min(a1,a2) else 'higher' if b>max(a1,a2) else 'inside_or_equal',
                    delta_exceeds_control_drift=abs(delta)>drift)
    return dict(status='owned_vmd_packed_comparison_qualified',exact_bone_graph=True,
                exact_undo_pose=True,exact_ordered_undo_slots=True,
                cases=[{k:round(v,6) if type(v) is float else v for k,v in row.items()} for row in bags],
                paired={key:compare(key) for key in metrics},
                qualification='Same-runner owned VMD bone-loop elapsed time, tail hint enabled in all cases. Sample sums are not totals. Logical CRT reads are not OS I/O. No whole-load, CPU, FPS, or idle inference.')

def path_run(root):
    need(root.is_dir() and not root.is_symlink(),'private_root')
    manifest=json.loads(read(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=primary.obj)
    def fetch(name,file,size):
        case=root/name
        need(case.is_dir() and not case.is_symlink() and case.resolve().parent==root.resolve(),'private_case')
        return read(case/file,size,size)
    return reduce(manifest,fetch)

if __name__=='__main__':
    try:
        need(len(sys.argv)==2,'arguments')
        print(json.dumps(path_run(Path(sys.argv[1])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,KeyError,TypeError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_packed_evidence_unverified"}')
        sys.exit(2)
