import struct, unittest
from pacing_common_ingest import COLS, parse_common
from pacing_ingest import ingest
from pacing_reduce import Invalid
import test_pacing_ingest
class Common(unittest.TestCase):
  def sample(self):
    bids=lambda x:struct.unpack("<I",struct.pack("<f",x))[0]
    base={"pid":7,"ui_tid":8,"birth_filetime":123,"normal_exit":True,"role":"small","expected_dip_branch":1,
        "hwnd":100,"width":400,"height":500,"owned_single_play_without_seek_loop_reset":True,
        "with_verified_exe_and_donor":True}
    b=[]
    for i in range(3):
      o=i*20
      b.append([10+o,19+o,17+o,100,1,1,1,0x42700000,bids(i/2),bids(i/60),
          64,98,4,1,1,1,1,0,400,500])
    return base,b
  def parse(self,base,b):
    h=f'DTD_PACING_COMMON_V1,7,8,123,1000,{len(b)},8192,0,0\n'+','.join(COLS)+'\n'
    return parse_common(h+'\n'.join(','.join(map(str,r)) for r in b)+'\n',base,warm_count=0,warm_seconds=0,measure_count=3)
  def test_same_tape_join(self):
    owner,raw=self.sample(); c=self.parse(owner,raw)
    self.assertEqual(c["p95_ms"],20)
    self.assertIsNone(c["observed_display_fps"])
    h,b,_=test_pacing_ingest.Test().build();s=h(len(b))+'\n'.join(b)+'\n'
    o=ingest(s,owner,{"qualified":False},settle_count=0,measure_count=3,common=c)
    self.assertTrue(o["independent_stock_draw_joined"])
    c["rows"][1]["present_qpc"]-=3
    with self.assertRaises(Invalid):
      ingest(s,owner,{"qualified":False},settle_count=0,measure_count=3,common=c)
  def test_reject_ambiguous_or_wrong_tape(self):
    for mut in (
        lambda r:r[1].__setitem__(6,3),lambda r:r[1].__setitem__(5,2),lambda r:r[1].__setitem__(15,2),
        lambda r:r[1].__setitem__(14,0),lambda r:r[1].__setitem__(17,-123),
        lambda r:r[1].__setitem__(9,0x42c80000),lambda r:r[1].__setitem__(12,2)):
      owner,raw=self.sample();mut(raw)
      with self.assertRaises(Invalid):self.parse(owner,raw)
