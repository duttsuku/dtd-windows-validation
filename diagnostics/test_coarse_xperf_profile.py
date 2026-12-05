import unittest
from coarse_xperf_profile import clock, scoped
class Gate(unittest.TestCase):
    token='9'*32
    marks=[(1000000,1010000),(2000000,2010000),(16000000,16010000),(17000000,17010000)]
    def lines(self,div=1,extra=0):
        return [f'Mark,{(a+5000+extra)/div}, test "dtd-{self.token}-{i}"' for i,(a,_) in enumerate(self.marks,1)]
    def runclock(self,rows): return clock(rows,self.token,self.marks,2100000,15800000,1000000)
    def test_units_and_exact_dup(self):
        self.assertEqual(self.runclock(self.lines()+self.lines()),
                         self.runclock(self.lines(1000)))
        self.assertGreater(self.runclock(self.lines())['end_us'],15000000)
    def test_missing_and_competing(self):
        for lines in (self.lines()[:3],self.lines()+self.lines(extra=400000),self.lines()[::-1]+self.lines(extra=950000)):
            with self.assertRaises(ValueError):self.runclock(lines)
    def test_required_outer_brackets(self):
        with self.assertRaises(ValueError):clock(self.lines(),self.token,self.marks,2010000,15800000,1000000)
    def test_aggregation(self):
        p=scoped([' MikuDanceStudio.exe (20), 200, 40.5, "vcomp140.dll"',
                  ' MikuDanceStudio.exe (20), 300, 60.0, "C:\\Hidden\\WARP\\d3d10warp.dll"',
                  ' MikuDanceStudio.exe (20), 100, 10.0, "C:\\Private\\potato.dll"',
                  ' MikuDanceStudio.exe (30), 100, 10.0, ntdll.dll'],20)
        self.assertEqual(p['weights'],dict(vcomp=200,warp=300,d3d9=0,ntdll=0,unknown=100))
        self.assertNotIn('Private',str(p))
    def test_reject_unscoped_or_duplicate(self):
        rows=['MikuDanceStudio.exe (21), 200, 40.5, "vcomp140.dll"']
        for inp,pid in ((rows,20),(rows*2,21)):
            with self.assertRaises(ValueError):scoped(inp,pid)
