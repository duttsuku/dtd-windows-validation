from verify_owned_uv_edit import *
import copy,unittest
from qualify_uv_load import HEAD,FOOT
def make():
    d={'schema':'DTD_OWNED_UV_EDIT_ABA_V1','untimed_owned':True,'exe':'a'*64,'fixture':PIN,'runs':[]};out=[]
    for i,mode in enumerate((0,3,0)):
        p,t,b,hz=10+i,40+i,500+i,1000000
        nonce=f'{i+1:032x}';time=100+1000*i
        items=[]
        for fam,verts in ((1,[2,0,2,1,1]),(2,[2,2,0])):
            for v in verts:
                a=ref(0)[8*v+4*(fam-1):8*v+4*fam]
                items.append(struct.pack('<i4I',v,*a))
        raw=HEAD.pack(b'DTDPUV01',nonce.encode(),p,t,mode,5,3,hz,*range(time,time+6))+b''.join(items)+FOOT
        meta=dict(pid=p,ui_tid=t,process_created_100ns=b,nonce=nonce,qpc_hz=hz,mode=mode,child_exit_ok=True,
                  fixture=PIN,fixture_after=PIN,exe=d['exe'],exe_after=d['exe'],stages=[],
                  initial_pixels=dict(width=461,height=320,hits=120,mask_rgb_sha256='2'*64))
        samples=[]
        for j,name in enumerate(LABELS):
            q=time+100+j*100
            a=['uv_edit_v1',nonce,str(p),str(t),str(hz),str(j),'0',str(q),str(q+2),'00000000','00000000','ffffffff','0','1']
            a+=list(map(lambda x:f'{x:08x}', weight(j)+ref(j)+ref(j)))
            samples.append((','.join(a)+'\n').encode())
            meta['stages'].append(dict(label=name,frame=0,slider=50 if j in (1,4) else 0,request_qpc=[q-2,q+5]))
        d['runs'].append(meta);out.append((raw,samples))
    return d,out
class T(unittest.TestCase):
    def test_pass(self):
        d,v=make();z=verify(d,v);self.assertEqual(z['status'],'pass');self.assertFalse(z['display_or_gpu_sampling_claim'])
        self.assertEqual(ref(1)[8:12],tuple(map(fbits,(.125,-.2421875,-.25,.125))))
        self.assertEqual(ref(4)[20:24],tuple(map(fbits,(.125,-.234375,.75,.125))))
    def test_false_passes(self):
        def bite(v,j,index,x):
            r=v[1][1]
            a=r[j].decode().strip().split(',');a[index]=x;r[j]=(','.join(a)+'\n').encode()
        tests=[
          ('restore_or_cpu_store_mismatch',lambda d,v:bite(v,2,18,'00000000')), # restored negative zero erased
          ('restore_or_cpu_store_mismatch',lambda d,v:bite(v,4,70,'00000000')), # packed store only
          ('unlock_failed_or_missing_packed_writes',lambda d,v:bite(v,4,9,'8876086c')),
          ('unlock_failed_or_missing_packed_writes',lambda d,v:bite(v,4,11,'fffffffe')),
          ('not_a_held_matching_request',lambda d,v:d['runs'][1]['stages'][1].update(request_qpc=[1,2])),
          ('not_fresh_process_or_nonce',lambda d,v:d['runs'][1].update(nonce=d['runs'][0]['nonce'])),
          ('not_a_held_matching_request',lambda d,v:bite(v,3,6,'1')),
          ('not_actual_one_worker',lambda d,v:bite(v,4,13,'2')),
          ('initial_owned_pixels_drift',lambda d,v:d['runs'][1]['initial_pixels'].update(hits=121)),
          ('unsealed tape or identity',lambda d,v:v.__setitem__(1,(v[0][0],v[1][1]))),
        ]
        for reason,mutate in tests:
            d,v=make();mutate(d,v)
            with self.subTest(reason=reason),self.assertRaisesRegex(ValueError,reason):
                verify(d,v)
if __name__=='__main__':unittest.main()
