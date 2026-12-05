import hashlib,json,unittest
from bind_owned_etw_modules import merge
from test_bind_execution_frames import Test
class MergeTest(unittest.TestCase):
    def setUp(self):
        p=Test();p.setUp();self.addCleanup(p.doCleanups)
        self.stage=p.root;self.mods=p.m['modules']
        self.man=dict(pid=7,birth=33,trace=[50,220],phase=[100,200],modules=self.mods,
                      clock='raw_qpc_anchors_verified',both_zero=True,known_loss=False)
        self.rows=[dict(type='thread_start',qpc=70,pid=7,tid=91),dict(type='thread_end',qpc=210,pid=7,tid=91),
                   dict(type='sample',qpc=110,tid=91,ip=0x301010),
                   dict(type='stack',qpc=110,tid=91,pid=7,frames=[0x301010,0x201020])]
        for p in self.mods:
            self.rows.append(dict(type='image_load',qpc=75,pid=7,base=p['before'][0],size=p['before'][1]))
    def invoke(self):
        raw=('\n'.join(map(json.dumps,self.rows))+'\n').encode()
        self.man['raw_sha']=hashlib.sha256(raw).hexdigest()
        return merge(self.man,raw,self.stage)
    def test_positive_separate_warp_parent(self):
        a=self.invoke()
        self.assertEqual(a['leaf_module_counts']['ntdll'],1)
        self.assertEqual(a['above_leaf_module_presence']['warp'],1)
    def test_unload_excludes_warp(self):
        self.rows.append(dict(type='image_unload',qpc=105,pid=7,base=0x200000,size=0x3000))
        a=self.invoke()
        self.assertEqual(a['above_leaf_module_presence']['warp'],0)
    def test_no_valid_lifetime_no_modules(self):
        self.rows.pop(0)
        self.assertEqual(self.invoke()['status'],'no_exact_stack_rows')
    def test_unknown_clock_rejects(self):
        self.man['clock']='unknown'
        with self.assertRaises(ValueError):self.invoke()
