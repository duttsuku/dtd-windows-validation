"""Seal and bind only exact stopped-window raw ETW sample/stack joins; private inputs."""
import hashlib,json,struct,sys
from collections import defaultdict
from pathlib import Path
from bind_execution_frames import bind, integer, obj, req

def read(path,size):
    req(0<path.stat().st_size<=size)
    return path.read_bytes()

def merge(m, raw, stage):
    req(type(m) is dict and m.keys()=={'pid','birth','trace','phase','modules','raw_sha','clock','both_zero','known_loss'})
    req(m['clock']=='raw_qpc_anchors_verified' and m['both_zero'] is True and m['known_loss'] is False)
    req(hashlib.sha256(raw).hexdigest()==m['raw_sha'] and raw.endswith(b'\n'))
    pid=integer(m['pid'],2**32-1);birth=integer(m['birth'])
    base,end=map(integer,m['trace']);lo,hi=map(integer,m['phase'])
    req(base<lo<hi<end)
    starts=defaultdict(list);ends=defaultdict(list);stacks=defaultdict(list);ims=defaultdict(list);samples={}
    for i,line in enumerate(raw.splitlines()):
        req(i<100000 and len(line)<=5000)
        r=json.loads(line,object_pairs_hook=obj)
        q=integer(r['qpc']);typ=r['type'];req(base<=q<end)
        if typ in ('image_load','image_unload'):
            req(integer(r['pid'],2**32-1)==pid)
            ims[integer(r['base'])].append((q,integer(r['size']),typ))
            continue
        tid=integer(r['tid'],2**32-1)
        if typ in ('thread_start','thread_end'):
            req(integer(r['pid'],2**32-1)==pid)
            (starts if typ=='thread_start' else ends)[tid].append(q)
            continue
        if not lo<=q<hi:continue
        if typ=='sample':
            req((tid,q) not in samples)
            samples[tid,q]=integer(r['ip'])
        elif typ=='stack':
            req(integer(r['pid'],2**32-1)==pid and type(r['frames']) is list and 1<=len(r['frames'])<=192)
            req(len(stacks[tid,q])<8)
            stacks[tid,q].append(tuple(map(integer,r['frames'])))
        else:raise ValueError
    n_badgen=0;n_bad_stack=0;joined=[]
    for (tid,q),ip in samples.items():
        a=starts[tid];b=ends[tid]
        if len(a)!=1 or len(b)!=1 or not a[0]<q<b[0]:n_badgen+=1;continue
        exact=[fs for fs in stacks[tid,q] if fs[0]==ip]
        if len(exact)!=1:n_bad_stack+=1;continue
        joined.append(dict(kind='etw_raw_stack',pid=pid,process_birth=birth,tgen=tid,qpc=q,frames=list(exact[0]),exact_join=True))
    out={'sample_subset':'deterministic_hash_one_eighth','profile_rows':len(samples),'exact_leaf_matches':len(joined),'generation_unknown':n_badgen,
         'stack_missing_or_ambiguous':n_bad_stack}
    if not joined:return dict(status='no_exact_stack_rows',**out)
    identity=[]
    for row in m['modules']:
        image_base,size,_=row['before']
        ev=sorted(ims[image_base]);l=[q for q,n,t in ev if q<lo and n==size and t=='image_load']
        if len(l)!=1 or len([q for q,n,t in ev if q<hi])!=1:continue
        identity.append(dict(row,load=[l[0],pid,image_base,size],unloaded=False))
    if not any(x['image']=='mikudancestudio.exe' for x in identity):
        return dict(status='no_exact_loaded_image_mapping',**out)
    attached=dict(schema=1,source='etw_raw_stack',pid=pid,birth=birth,epoch='verified_unchanged',phase=[lo,hi],
                  modules=identity,frames_sha256='already_sealed_in_memory')
    return dict(bind(attached,joined,stage),**out)

def main():
    try:
        req(len(sys.argv)==4)
        m,raw,stage=map(Path,sys.argv[1:])
        out=merge(json.loads(read(m,32768).decode('utf-8-sig'),object_pairs_hook=obj),read(raw,12*1024**2),stage)
    except (ValueError,KeyError,TypeError,OSError,OverflowError,struct.error):
        out={'status':'unverified_owned_module_binding'}
    print(json.dumps(out,separators=(',',':')))
    return 0
if __name__=='__main__':raise SystemExit(main())
