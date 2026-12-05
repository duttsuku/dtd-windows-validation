"""Synthetic binary regression for joined packed reader reducer."""
from copy import deepcopy
import importlib.util,struct,sys
from pathlib import Path
p=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).with_name('reduce_packed_vmd_tape.py')
sys.path.insert(0,str(p.parent))
spec=importlib.util.spec_from_file_location('packed',p)
packed=importlib.util.module_from_spec(spec);spec.loader.exec_module(packed)
ref=packed.primary

def fixture():
    env={};blobs={}
    for j,(name,mode) in enumerate(packed.CASES):
        offset=10_000*(j+1)
        n='abc'[j]*32
        m={'nonce':n,'pmx':ref.PMX,'pmx_after':ref.PMX,'vmd':ref.VMD,'vmd_after':ref.VMD,
           'pe':'f'*64,'pe_after':'f'*64,'pid':70+j,'tid':80+j,'birth':9_000+j,
           'import_begin':offset,'import_end':offset+9_000,'frequency':1_000_000}
        env[name]=m
        args=(b'DTDVMD01',n.encode(),m['pid'],m['tid'],12000,1,12001,11999,1,47,12000,12000,0,2,
              m['frequency'],offset+5,offset+19,offset+35,offset+5_000,offset+5_030,30,1332074)
        header=ref.HEADER.pack(*args)
        body=bytearray(ref.UNDO_END-ref.HEADER.size)
        for i in range(ref.N):
            struct.pack_into('<III',body,i*60,i,max(i-1,0),i+1 if i+1<ref.N else 0)
            struct.pack_into('<iIII',body,ref.POSE_END-ref.HEADER.size+64*i,i,0,0,0)
        blobs[name,'vmd-load.bin']=header+body+ref.FOOTER
        full=(3900,2100,4100)[j]
        pack=packed.PACK.pack(packed.MAGIC,n.encode(),m['pid'],m['tid'],mode,12000*mode,188,188,
                              11999,1,m['frequency'],offset+100,offset+100+full,(700,400,650)[j],
                              550,100,35,1332074,54,1332054)
        blobs[name,'vmd-pack.bin']=pack+packed.SEAL
    return env,blobs

def putkey(tapes,case,file,index,data):
    a=bytearray(tapes[case,file]);a[index:index+len(data)]=data;tapes[case,file]=bytes(a)
def side(tapes,case,index,value):
    b=list(packed.PACK.unpack_from(tapes[case,'vmd-pack.bin']));b[index]=value
    tapes[case,'vmd-pack.bin']=packed.PACK.pack(*b)+packed.SEAL

def main():
    assert packed.PACK.size==152 and packed.COUNT==160
    env,b=fixture()
    def run(e,b):
        return packed.reduce(e,lambda c,f,n:b[c,f])
    a=run(env,b)
    assert a['exact_undo_pose'] and a['exact_ordered_undo_slots']
    assert [c['logical_record_read_calls'] for c in a['cases']]==[312000,12000,312000]
    assert all(c['tail_hint_hits']==11999 for c in a['cases'])
    assert a['paired']['bone_loop_ms']=={'control_drift_ms':.2,'b_minus_control_mean_ms':-1.9,
         'b_outside_controls':'lower','delta_exceeds_control_drift':True}
    mid=dict(b);side(mid,'on-b',12,24100)
    assert run(env,mid)['paired']['bone_loop_ms']['b_outside_controls']=='inside_or_equal'
    assert a['paired']['sampled_registrar_total_ms']['delta_exceeds_control_drift'] is False
    mutations={
        'no pack seal':lambda m,b:b.__setitem__(('on-b','vmd-pack.bin'),b['on-b','vmd-pack.bin'][:-1]),
        'extra pack byte':lambda m,b:b.__setitem__(('on-b','vmd-pack.bin'),b['on-b','vmd-pack.bin']+b'x'),
        'foreign pid':lambda m,b:side(b,'off-a2',2,70),
        'foreign tid':lambda m,b:side(b,'on-b',3,80),
        'foreign nonce':lambda m,b:side(b,'on-b',1,b'a'*32),
        'foreign frequency':lambda m,b:side(b,'on-b',10,999_999),
        'wrong requested mode':lambda m,b:side(b,'off-a1',4,1),
        'packed expected zero':lambda m,b:side(b,'off-a2',5,1),
        'partial block count':lambda m,b:side(b,'on-b',5,11999),
        'parser missing sample':lambda m,b:side(b,'on-b',6,187),
        'register missing sample':lambda m,b:side(b,'on-b',7,187),
        'lost tail hint':lambda m,b:side(b,'on-b',8,11998),
        'lost tail admit':lambda m,b:side(b,'off-a1',9,0),
        'loop starts before primary':lambda m,b:side(b,'on-b',11,20027),
        'loop ends after primary':lambda m,b:side(b,'on-b',12,25001),
        'empty loop':lambda m,b:side(b,'on-b',12,20100),
        'negative ticks':lambda m,b:side(b,'on-b',13,-1),
        'max greater than total':lambda m,b:side(b,'on-b',15,401),
        'sum greater than max times count':lambda m,b:side(b,'on-b',15,1),
        'sum greater than loop':lambda m,b:side(b,'on-b',14,2200),
        'wrong byte count':lambda m,b:side(b,'on-b',17,1332075),
        'wrong start ordinal':lambda m,b:side(b,'on-b',18,55),
        'wrong end ordinal':lambda m,b:side(b,'on-b',19,1332053),
        'original tail off in off-a1':lambda m,b:putkey(b,'off-a1','vmd-load.bin',60,struct.pack('<II',0,0)),
        'broken original graph':lambda m,b:putkey(b,'on-b','vmd-load.bin',ref.HEADER.size+60,struct.pack('<I',9)),
        'changed original key bytes with valid graph':lambda m,b:putkey(b,'on-b','vmd-load.bin',ref.HEADER.size+60+28,b'\xf0'),
        'changed original ordered undo with valid graph':lambda m,b:putkey(b,'off-a2','vmd-load.bin',ref.POSE_END+64+32,b'\xf0'),
        'old process generation':lambda m,b:m['off-a2'].__setitem__('birth',9000),
        'reused nonce':lambda m,b:m['off-a2'].__setitem__('nonce',m['on-b']['nonce']),
        'overlapping outer interval':lambda m,b:m['on-b'].__setitem__('import_begin',15000),
        'image replaced':lambda m,b:m['on-b'].__setitem__('pe_after','a'*64),
    }
    for name,mutate in mutations.items():
        bad=deepcopy(env);tapes=dict(b)
        mutate(bad,tapes)
        try: run(bad,tapes)
        except ValueError: continue
        raise AssertionError(f'accepted invalid {name}')
    print(f'PASS 2 paired shapes and {len(mutations)} negative controls; no native evidence claimed.')

if __name__=='__main__': main()
