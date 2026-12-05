from join_stage import join
import unittest

N="1234567890abcdef1234567890abcdef"
D=dict(nonce=N,pid=123,tid=44,mode=1)
P=dict(frequency=1000,begin=50,end=299,playing=False)
B="\n".join((f"DTD_PHYS/1,{N},123,44,1000,20,400,1,2000000,2,0",
        "F,1,100,110,1,0,2,1,1,0,1,1,1,00000000,00000000,0,1,1,1,0",
        "F,2,200,210,1,0,2,1,1,1,1,1,1,3f000000,3f000000,0,1,1,1,1","END"))
S="\n".join((f"DTD_HOUR_UI_CPU/1,{N},123,44,1000,1,8,2",
        "S,1,100,110,1,0,0,0,0,0,0,0,1","S,1,100,110,1,0,1,1,0,0,0,0,1","S,1,100,110,1,0,2,1,1,1,1,90,1",
        "S,2,200,210,1,0,0,1,0,0,0,0,1","S,2,200,210,1,0,1,1,0,0,0,0,1","S,2,200,210,1,0,2,1,1,1,0,0,1","END"))

class Test(unittest.TestCase):
    def test_valid(self):
        r=join(S,B,D,P)
        self.assertEqual(r["stages"]["actual_bullet_step"]["calls"],1)
        a=r["stages"]["pmx_deformation"]
        self.assertEqual(a["raw_sampled_clock_units"],90)
        self.assertIsNone(a["resolved_sampled_lower_clock_units"])
    def test_count_only_and_cycle_labels(self):
        off=S.replace("1000,1,8","1000,0,8").replace(",2,1,1,1,1,90,1",",2,1,0,0,0,0,1").replace(",2,1,1,1,0,0,1",",2,1,0,0,0,0,1")
        r=join(off,B,dict(D,mode=0),P)
        self.assertEqual(r["mode"],"count_only")
        self.assertEqual(r["stages"]["pmx_deformation"]["calls"],2)
        self.assertIsNone(r["stages"]["pmx_deformation"]["raw_sampled_clock_units"])
        r=join(S.replace("1000,1,8","1000,2,8"),B,dict(D,mode=2),P)
        self.assertEqual(r["mode"],"ui_thread_raw_cycles")
    def test_reject_identity_count_and_phase(self):
        for s in (S.replace("123,44","123,45"),S.replace("100,110","100,111"),
                  S.replace("2,200,210,1,0,0,1","2,200,210,1,0,0,0"),S.replace("END",""),
                  S.replace("1,100,110,1,0,1,1","1,100,110,1,0,1,0")):
            with self.subTest(s=s),self.assertRaises(ValueError): join(s,B,D,P)

if __name__=="__main__": unittest.main()
