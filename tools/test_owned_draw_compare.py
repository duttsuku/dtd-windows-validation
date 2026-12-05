import unittest
from owned_draw_compare import gate_replay

DENSE=48514
SMALL=2
class PlanarReplay(unittest.TestCase):
    def sample(self, mode="dense", corrupt=()):
        # Captures happen only while stationary, before the first timed window.
        h="a"*64
        def shot(a): return dict(hash=h,w=300,h=250,begin_qpc=a,end_qpc=a+1)
        parity=dict(pre=[shot(20),shot(32)],post=[shot(80),shot(90)],arm_before=40,arm_after=42)
        hz=1000
        phases=[dict(label=n,inner_begin=a,inner_end=b) for n,a,b in [
            ("ray-off-play-a",100,11100),("ray-off-stopped",12100,23100),("ray-off-play-b",24100,35100)]]
        data=[f"DTD_OWNED_PLANAR_V1,10,20,1000,{mode}"]
        status,prim=(1,DENSE) if mode=="dense" else (2,SMALL)
        idx=1
        data.append(f"1,60,61,3,{status},00000000,0,{prim}")
        for j,p in enumerate(phases):
            for i in range(20):
                idx+=1
                t=p["inner_begin"]+50+i*550
                cursor=50_000*i+(1_000_000*j) if j!=1 else 1_000_000
                data.append(f"{idx},{t},{t+1},3,{status},00000000,{cursor},{prim}")
        data.append(f"end,{idx},0,0,1")
        raw=("\n".join(data)+"\n").encode()
        for a,b in corrupt: raw=raw.replace(a,b)
        return raw,(10,20,hz),phases,mode,parity

    def test_both_are_real_successful_dips(self):
        for mode,n in (("dense",DENSE),("compact",SMALL)):
            x=gate_replay(*self.sample(mode))["ray-off-stopped"]
            self.assertEqual((x["direct_draw_submitted"],x["primitives_per_native_color_draw"]),(20,n))
            self.assertEqual(x["cursor_range_s"],0)

    def test_reject_unproven_parity_and_wrong_topology(self):
        case=self.sample("compact")
        for field,value in (("hash","b"*64),("begin_qpc",55)):
            raw,ids,phases,mode,parity=self.sample("compact")
            parity["post"][0][field]=value
            with self.assertRaises(ValueError):
                gate_replay(raw,ids,phases,mode,parity)
        for replacement in ((b"00000000",b"0876086c"),(b",2\n",b",48514\n"),(b"1,60,61",b"1,39,40")):
            with self.assertRaises(ValueError):
                gate_replay(*self.sample("compact",(replacement,)))
