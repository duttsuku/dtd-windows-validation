import unittest
from owned_draw_compare import gate_replay


class Replay(unittest.TestCase):
    def fixture(self, mode="submit", route=3, bad_stop=False):
        hz=1000
        phases=[dict(label=n,inner_begin=a,inner_end=b) for n,a,b in [
            ("ray-off-play-a",100,11100),("ray-off-stopped",12100,23100),("ray-off-play-b",24100,35100)]]
        data=[f"DTD_MAIN_DRAW_GATE_V1,10,20,1000,{mode}"]
        idx=0
        for j,p in enumerate(phases):
            for i in range(20):
                idx+=1
                t=p["inner_begin"]+50+i*550
                cursor=50_000*i+(1_000_000*j) if j!=1 or bad_stop else 1_000_000
                data.append(f"{idx},{t},{t+1},{route}," + ("1,00000000" if mode=="submit" else "2,-") + f",{cursor}")
        data.append(f"end,{idx},0,0,1")
        return ('\n'.join(data)+'\n').encode(),(10,20,hz),phases,mode

    def test_accept_route3_and_cursor(self):
        for mode in ("submit","omit"):
            out=gate_replay(*self.fixture(mode))
            self.assertEqual(out["ray-off-stopped"]["target_draw_omitted"],20 if mode=="omit" else 0)
            self.assertEqual(out["ray-off-play-b"]["direct_route"],3)
            self.assertGreater(out["ray-off-play-a"]["cursor_range_s"],.25)

    def test_reject_unqualified_observation_and_wrong_cursor(self):
        for args in (self.fixture(route=0), self.fixture(bad_stop=True)):
            with self.assertRaises(ValueError):
                gate_replay(*args)
        raw,match,phases,mode=self.fixture()
        for change in (raw.replace(b"end,60,0,0,1",b"end,60,1,0,1"),
                       raw.replace(b"3,1,00000000",b"3,1,0876086c")):
            with self.assertRaises(ValueError):
                gate_replay(change,match,phases,mode)
