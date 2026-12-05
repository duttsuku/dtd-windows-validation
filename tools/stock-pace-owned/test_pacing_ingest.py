import struct, unittest
from pacing_ingest import ingest
from pacing_reduce import Invalid,reduce_window
class Test(unittest.TestCase):
  def build(self):
    body=[]
    for i in range(3):
      o=20*i
      for k,s,e,a,b in [('frame',1,20,1,0),('sleep',2,9,6,0),('driver',10,19,0,0),
                        ('scene',10,13,0,0),('catchup',13,14,0,0),('physics',14,15,0,0),('present',16,18,0,0)]:
        c=d=0
        if k=="catchup":
          bits=lambda f:struct.unpack("<I",struct.pack("<f",f))[0]
          a,b,c,d=bits(i/2),bits((i+1)/2),i,i+1
        body.append(f'{i+1},{k},{o+s},{o+e},{a},{b},{c},{d}')
    head=lambda n: f'DTD_PACING_V2,7,8,1000,{n},16384,0,0,123,1\nseq,kind,begin_qpc,end_qpc,a,b,c,d\n'
    return head,body,{"pid":7,"ui_tid":8,"birth_filetime":123,"normal_exit":True,"with_verified_exe_and_donor":True,"owned_single_play_without_seek_loop_reset":True}
  def test_clean_fallback(self):
    h,b,owner=self.build()
    r=ingest(h(len(b))+'\n'.join(b)+'\n',owner,{"qualified":False},settle_count=0,measure_count=3)
    v=reduce_window(r,required_gaps=2,minimum_slow=2)
    self.assertEqual(v["gaps"],2)
    self.assertEqual(v["p95_ms"],20)
    self.assertIsNone(v["slow_median_ms"]["ready_delay"])
    self.assertEqual(v["slow_total_ms"]["sleep_wall_excess"],2)
  def test_fails_closed(self):
    for edit in (lambda b:b.append('0,dispatch,20,23,15,0,0,0'),
                 lambda b:b.__setitem__(13,'2,present,36,38,-5,0,0,0'),
                 lambda b:b.append('0,paint_driver,23,25,0,0,0,0'),
                 lambda b:b.__delitem__(12),
                 lambda b:b.append('0,paint_driver,1,2,2,0,0,0'),
                 lambda b:b.__setitem__(11,'2,catchup,33,34,0,0,0,0'),
                 lambda b:b.__setitem__(0,'1,frame,1,20,01,0,0,0')):
      h,b,owner=self.build();edit(b)
      with self.assertRaises(Invalid):
        ingest(h(len(b))+'\n'.join(b)+'\n',owner,{"qualified":False},settle_count=0,measure_count=3)
if __name__=='__main__':unittest.main()
