"""Join authenticated snapshot and native bone/pose/Undo evidence."""
import json,os,struct,sys
from pathlib import Path
import reduce_owned_vmd_tape as primary

PACK=struct.Struct('<8s32s10I12q')
MAGIC=b'DTDVSN01'
SEAL=b'DTDVSEND'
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

class QualifiedReject(ValueError):
    def __init__(self, code):
        super().__init__("native_snapshot_route_reject")
        self.code=code

def parse_snapshot(blob,m,mode,outer,clock):
    need(type(blob) is bytes and len(blob)==COUNT and blob[PACK.size:]==SEAL,"snapshot_size_or_seal")
    (magic,nonce,pid,tid,requested,engaged,reason,ordinal,packed,samples,calls,owned,
     hz,q0,q1,q2,q3,copy0,copy1,rsum,rmax,initial,prepared,final)=PACK.unpack_from(blob)
    need(magic==MAGIC and nonce==m["nonce"].encode("ascii") and
         (pid,tid,hz,requested,owned)==(m["pid"],m["tid"],m["frequency"],mode,1),"snapshot_identity")
    opened,count,pbegin,pend,cert=clock
    lo,hi=outer
    need(lo<=opened<=count<=q0<=q1<=hi, "snapshot_outer_clock")
    if reason!=0:
        need(1<=reason<=12 and initial==54 and ordinal==0xffffffff,"snapshot_reject_shape")
        raise QualifiedReject(reason)
    need((engaged,packed,samples,calls,ordinal,initial,prepared,final,copy0,copy1)==
         (mode,12000*mode,188,12000,0xffffffff,54,1332054 if mode else 54,1332054,0,0),"snapshot_route")
    need(q1<=pbegin<=q2<q3<=pend<=cert<=hi and q3-q0<=120*hz and
         0<=rmax<=rsum<=min(188*rmax,q3-q2),"snapshot_phase_order")
    scale=1000/hz
    return dict(snapshot_mode=requested,packed_records=packed,tail_hint_hits=11999,
                registrar_samples=samples,
                bone_total_including_preflight_ms=(q3-q0)*scale,
                auth_read_inspect_and_commit_ms=(q1-q0)*scale,
                undo_prepare_ms=(q2-q1)*scale,bone_loop_ms=(q3-q2)*scale,
                sampled_registrar_total_ms=rsum*scale,registrar_sample_max_ms=rmax*scale)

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
        bags.append(parse_snapshot(fetch(name,'vmd-snapshot.bin',COUNT),m,mode,(lo,hi),
                               (opened,count,pbegin,pend,cert)))
        identities.add((p,b));nonces.add(n);prior_outer=hi;prior_birth=b
    metrics=('bone_total_including_preflight_ms','auth_read_inspect_and_commit_ms','bone_loop_ms','sampled_registrar_total_ms')
    def compare(key):
        a1,b,a2=(row[key] for row in bags)
        drift=abs(a1-a2); delta=b-(a1+a2)/2
        return dict(control_drift_ms=round(drift,6),b_minus_control_mean_ms=round(delta,6),
                    b_outside_controls='lower' if b<min(a1,a2) else 'higher' if b>max(a1,a2) else 'inside_or_equal',
                    delta_exceeds_control_drift=abs(delta)>drift)
    return dict(status='owned_vmd_snapshot_comparison_qualified',exact_bone_graph=True,
                exact_undo_pose=True,exact_ordered_undo_slots=True,
                cases=[{k:round(v,6) if type(v) is float else v for k,v in row.items()} for row in bags],
                paired={key:compare(key) for key in metrics},
                qualification='Same-runner owned VMD elapsed time from before authentication and snapshot through bone registration, tail hint enabled in all cases. Sample sums are not totals; no whole-load, CPU or FPS claim.')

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
    except QualifiedReject as e:
        print(json.dumps({"status":"owned_vmd_snapshot_route_rejected","reason_enum":e.code}))
        sys.exit(2)
    except (OSError,ValueError,KeyError,TypeError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_snapshot_evidence_unverified"}')
        sys.exit(2)
