"""Sanitized equivalence over escrowed CPU UV and actual packed-store values."""
import argparse,hashlib,json,re,struct
from pathlib import Path
from qualify_uv_load import parse_tape
PIN='0773fa52679a4ad33e5fd3d30c38ab82c252f0cccf1c3c3994744761c0df2c5c'
RESTORE=((5,'2b6a0372362c6385813d313682c323496872480c935bb7dc95acc33c5c00a06b'),
         (3,'206a228008dbb556442057dd5ff983bdfe810e47433014779d7bb50a1a6a85ba'))
LABELS=('uv1-base','uv1-weighted','uv1-restored','uv2-base','uv2-weighted','uv2-restored')
HEX8=re.compile('[0-9a-f]{8}'); H=re.compile('[0-9a-f]{64}'); N=re.compile('[0-9a-f]{32}')
def need(ok,msg):
    if not ok:raise ValueError(msg)
def fbits(x):return struct.unpack('<I',struct.pack('<f',x))[0]
def ref(i):
    d1={0:1,1:2,2:1} if i==1 else {}
    d2={0:1,2:2} if i==4 else {}
    z=[]
    for v in range(4):
        for ds,c in ((d1,-.25),(d2,.75)):
            x=-0.0 if v%2==0 else 0.0
            y=(v%131)/128
            if v in ds: x+=ds[v]*.0625;y-=ds[v]*.125
            z.extend(map(fbits,(x,y,c,.125)))
    return tuple(z)
def weight(i):
    return (0,fbits(.5) if i==4 else 0,fbits(.5) if i==1 else 0,0)
def unique(p):
    d={}
    for k,v in p:need(k not in d,'duplicate_manifest_field');d[k]=v
    return d
def read_case(c,load,raws):
    nonce=c['nonce']; need(bool(N.fullmatch(nonce)) and int(nonce,16)>0,'bad_nonce')
    p,t,hz,b=(c[x] for x in ('pid','ui_tid','qpc_hz','process_created_100ns'))
    need(all(type(v) is int and v>0 for v in (p,t,hz,b)) and c['child_exit_ok'] is True,'process_identity')
    lp=parse_tape(load,nonce,c['mode'])
    need((lp['pid'],lp['tid'],lp['frequency'])==(p,t,hz) and lp['records']==RESTORE,'load_identity_or_fast_path')
    last=lp['end_qpc']; frames=set(); arrays=[]
    for i,(x,s) in enumerate(zip(raws,c['stages'],strict=True)):
        need(len(x)<1024 and x.endswith(b'\n') and x.count(b'\n')==1,'bad_snapshot_shape')
        a=x.decode('ascii').strip().split(',')
        need(len(a)==82 and a[:2]==['uv_edit_v1',nonce],'snapshot_identity')
        need(all(v.isascii() and v.isdecimal() and len(v)<=19 for v in a[2:9]),'clock_or_integer')
        p1,t1,h1,j,frame,q0,q1=map(int,a[2:9])
        need((p1,t1,h1,j)==(p,t,hz,i) and 0<=frame<=12000,'native_owner_or_stage')
        frames.add(frame)
        need(a[9:13]==['00000000','00000000','ffffffff','0'],'unlock_failed_or_missing_packed_writes')
        need(a[13]=='1','not_actual_one_worker')
        need(all(HEX8.fullmatch(v) for v in a[14:]),'semantic_fields')
        w,cpu,store=tuple(map(lambda v:int(v,16),a[14:18])),tuple(map(lambda v:int(v,16),a[18:50])),tuple(map(lambda v:int(v,16),a[50:82]))
        lo,hi=s['request_qpc']
        need(s['label']==LABELS[i] and s['frame']==frame and s['slider']==(50 if i in (1,4) else 0) and
             0<last<lo<=q0<q1<=hi and hi-lo<=5*hz,'not_a_held_matching_request')
        need(w==weight(i) and cpu==ref(i) and store==cpu,'restore_or_cpu_store_mismatch')
        arrays.append((w,cpu,store))
        last=hi
    need(len(raws)==len(c['stages'])==6 and len(frames)==1,'held_frame_not_fixed')
    return arrays,frames.pop(),last
def verify(d,cases):
    need(d['schema']=='DTD_OWNED_UV_EDIT_ABA_V1' and d['untimed_owned'] is True,'schema_scope')
    need(bool(H.fullmatch(d['exe'])) and d['fixture']==PIN,'fixture_or_executable')
    need(len(cases)==len(d['runs'])==3 and [x['mode'] for x in d['runs']]==[0,3,0],'mode_order')
    gd=set();nd=set();fc=set();rows=[];prev=-1
    for r,case in zip(d['runs'],cases):
        need(r['fixture']==r['fixture_after']==PIN and r['exe']==r['exe_after']==d['exe'],'changed_inputs')
        k=(r['pid'],r['process_created_100ns'])
        need(k not in gd and r['nonce'] not in nd,'not_fresh_process_or_nonce')
        gd.add(k);nd.add(r['nonce'])
        obs,frame,end=read_case(r,*case)
        need(prev<r['stages'][0]['request_qpc'][0] and end>prev,'overlapping_runs')
        prev=end;fc.add(frame);rows.append(obs)
    need(len(fc)==1 and rows[0]==rows[1]==rows[2],'not_matched_aba')
    pixels=[r['initial_pixels'] for r in d['runs']]
    for px in pixels:
        need(px['width']>0 and px['height']>0 and px['hits']>=120 and bool(H.fullmatch(px['mask_rgb_sha256'])),'initial_pixels_missing')
    need(pixels[0]==pixels[1]==pixels[2],'initial_owned_pixels_drift')
    return {'status':'pass','tiny_additional_uv_cpu_and_packed_store_exact':True,
            'successful_vb_unlocks':True,'same_frame_restoration_including_signed_zero':True,
            'native_candidate_load_route_verified':True,'display_or_gpu_sampling_claim':False}
def get(p,lim):
    need(not p.is_symlink() and p.is_file(),'missing_regular_evidence_file')
    with p.open('rb') as f: b=f.read(lim+1)
    need(len(b)<=lim,'evidence_size')
    return b
def main():
    a=argparse.ArgumentParser();a.add_argument('root',type=Path)
    p=a.parse_args().root
    try:
        d=json.loads(get(p/'manifest.json',256*1024).decode('utf-8-sig'),object_pairs_hook=unique)
        inp=[]
        for name in ('a1','b','a2'):
            dir=p/name
            inp.append((get(dir/'uv-load.bin',8192),[get(dir/f'uv-edit-{n}.csv',1024) for n in range(6)]))
        print(json.dumps(verify(d,inp)));return 0
    except (ValueError,TypeError,AttributeError,OSError,KeyError,IndexError,struct.error) as e:
        s=str(e)
        print(json.dumps(dict(status='unqualified',reason=s if re.fullmatch(r'[a-z_]{1,90}',s) else 'invalid_owned_evidence')))
        return 2
if __name__=='__main__':raise SystemExit(main())
