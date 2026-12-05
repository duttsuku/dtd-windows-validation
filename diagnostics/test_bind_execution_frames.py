import hashlib,struct,tempfile,unittest
from pathlib import Path
from bind_execution_frames import PE, bind
def minimal_pe():
    b=bytearray(1536)
    b[:2]=b'MZ';b[64:68]=b'PE\0\0'
    def put(p,f,*v):struct.pack_into(f,b,p,*v)
    put(60,'<I',64);put(68,'<HHIIIHH',0x8664,2,0,0,0,240,0)
    o=88
    put(o,'<H',0x20b);put(o+56,'<II',0x3000,0x200);put(o+108,'<I',16)
    put(o+112,'<II',0x2000,0x60);put(o+112+24,'<II',0x2080,12)
    put(o+240+8,'<IIII',512,0x1000,512,0x200);put(o+240+36,'<I',0x20000000)
    put(o+280+8,'<IIII',512,0x2000,512,0x400)
    put(0x400,'<IIHHIIIIIII',0,0,0,0,0,1,1,1,0x2030,0x2040,0x2050)
    put(0x430,'<I',0x1010);put(0x440,'<I',0x2060);put(0x450,'<H',0)
    put(0x480,'<III',0x1010,0x1080,0x2090)
    return bytes(b)
class Test(unittest.TestCase):
    def setUp(self):
        self.t=tempfile.TemporaryDirectory()
        self.addCleanup(self.t.cleanup)
        self.root=Path(self.t.name);self.raw=minimal_pe();self.sha=hashlib.sha256(self.raw).hexdigest()
        self.m={'schema':1,'source':'etw_raw_stack','pid':7,'birth':33,'epoch':'verified_unchanged','phase':[100,200],
                'modules':[],'frames_sha256':'irrelevant_in_unit'}
        for i,name in enumerate(('mikudancestudio.exe','d3d10warp.dll','ntdll.dll'),1):
            (self.root/(name+'.pe')).write_bytes(self.raw)
            identity=[i*0x100000,0x3000,self.sha]
            self.m['modules'].append(dict(image=name,attestation='pinned_dtd' if i==1 else 'microsoft_signed',
                before=identity,after=list(identity),load=[95,7,i*0x100000,0x3000],unloaded=False,pe_key=name))
        self.r={'kind':'etw_raw_stack','pid':7,'process_birth':33,'tgen':42,'qpc':120,
                'frames':[0x301010,0x201020,0x201030],'exact_join':True}
    def test_export_and_unwind_are_distinct(self):
        pe=PE(self.raw)
        self.assertEqual(pe.quality(0x1010),'exact_export_entry')
        self.assertEqual(pe.quality(0x1015),'unwind_range_only')
        self.assertEqual(pe.quality(0x1085),'executable_only')
        self.assertEqual(pe.quality(0x2010),'unknown')
    def test_engine_above_leaf_not_leaf(self):
        r=bind(self.m,[self.r],self.root)
        self.assertEqual(r['leaf_module_counts']['warp'],0)
        self.assertEqual(r['leaf_module_counts']['ntdll'],1)
        self.assertEqual(r['above_leaf_module_presence']['warp'],1)
        self.assertEqual(r['above_leaf_resolution']['unwind_range_only'],2)
        self.assertNotIn('301010',str(r))
    def test_stale_hash_rejected(self):
        self.m['modules'][1]['after'][-1]='f'*64
        with self.assertRaises(ValueError):bind(self.m,[self.r],self.root)
    def test_reloaded_or_unjoined_rejected(self):
        self.m['modules'][1]['unloaded']=True
        with self.assertRaises(ValueError):bind(self.m,[self.r],self.root)
        self.m['modules'][1]['unloaded']=False;self.r['exact_join']=False
        with self.assertRaises(ValueError):bind(self.m,[self.r],self.root)
    def test_pss_has_no_caller(self):
        self.m['source']='pss_rip';self.r['kind']='pss_rip';self.r['frames']=self.r['frames'][:1]
        for x in self.m['modules']:x['load']=x['unloaded']=None
        self.assertIsNone(bind(self.m,[self.r],self.root)['above_leaf_module_presence'])
