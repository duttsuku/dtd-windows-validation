import copy
from pathlib import Path
import tempfile
import unittest
import geometry_fixture as g
import geometry_summary as s

def tape(vertices=32768,mtl=1,draws=1,ntri=7938,playing=None,wrong=False,shadow=False):
    rows=[]
    for i in range(20):
        # First 9 are fully covered by the paused interval; next 9 playing.
        t=1000+1000*i
        phase=int(i>=10) if playing is None else playing
        streams=[draws,draws,ntri,0,0,0,0,0,0,0,0,0,0,0,0]
        if shadow: streams[6:9]=[1,1,2]
        rows.append([i,t,t+900,phase,vertices,mtl,1,0 if wrong else 1,4,4,*streams])
    return "dtd_geo_draw_v1,44,55,1000,20,0\n" + "\n".join(",".join(map(str,row)) for row in rows)+"\nend,20\n"

def meta():
    a={"label":"ray-off-stopped","pid":44,"window_tid":55,"frequency":1000,"process_cpu":13.4,
       "observed_model_movement_px":.1,"outer_begin":1000,"inner_begin":1000,
       "inner_end":9000,"outer_end":10000}
    b=dict(a,label="ray-off-play-b",inner_begin=11000,inner_end=19000,outer_begin=11000,
           outer_end=20000,observed_model_movement_px=8)
    return {"pid":44,"process_created_100ns":1234,"residual_windows":[a,b]}

class Geometry(unittest.TestCase):
    def test_generator_readback_and_bytes(self):
        for k in g.MODELS:
            self.assertEqual(g.pmx(k),g.pmx(k))
        cases={k:g.inspect(g.pmx(k)) for k in g.MODELS}
        g.check_family(cases)
        self.assertEqual(len(g.motion()),407)
        self.assertEqual(len(cases["T"].triangles),4*len(cases["A"].triangles))
        with self.assertRaises(ValueError): g.inspect(g.pmx("A")[:-1])
        bad=cases.copy()
        bad["T"]=cases["M"]
        with self.assertRaises(ValueError): g.check_family(bad)
    def parsed(self,data):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"geom.csv"
            p.write_text(data,encoding="utf-8")
            return s.read_draw(p)
    def test_actual_triangle_and_subset_evidence(self):
        for k,nv,mtl,tri in [("A",32768,1,7938),("V",49152,1,7938),("T",32768,1,31752),("M",32768,16,7938)]:
            fixture={"vertices":nv,"materials":mtl,"nonempty_subsets":mtl,"triangles":tri}
            out=s.analyze_draw(self.parsed(tape(nv,mtl,mtl,tri)),meta(),fixture)
            self.assertEqual(out["ray-off-stopped"]["submitted_triangles_per_frame"],tri)
            self.assertEqual(out["ray-off-play-b"]["subsets_per_frame"],mtl)
    def test_bad_actual_work_and_api(self):
        x={"vertices":32768,"materials":1,"nonempty_subsets":1,"triangles":7938}
        for altered in (tape(playing=1),tape(ntri=999),tape(draws=16),tape(vertices=4096),
                        tape(wrong=True),tape(shadow=True)):
            with self.subTest(altered=altered.splitlines()[1]),self.assertRaises(ValueError):
                s.analyze_draw(self.parsed(altered),meta(),x)
        with self.assertRaises(ValueError): self.parsed(tape().replace("end,20","end,19"))
        m=meta()
        m["residual_windows"][1]["observed_model_movement_px"]=0
        with self.assertRaises(ValueError): s.analyze_draw(self.parsed(tape()),m,x)
    def test_global_same_exe_and_coverage_fail_closed(self):
        with tempfile.TemporaryDirectory() as d:
            manifest=g.build(Path(d)/"geos",True)
        x={"vertices":32768,"materials":1,"nonempty_subsets":1,"triangles":7938}
        windows=s.analyze_draw(self.parsed(tape()),meta(),x)
        pixel={"green_samples":300,"sha256":"test-green-raster"}
        cases=[{"case":k,"pid":i,"creation_100ns":1,"exe_sha256":"same","vmd_sha256":manifest["vmd"],
                "pmx_sha256":manifest["cases"][k]["sha256"],"fixed_initial_green_mask":pixel,"windows":windows}
              for i,k in enumerate(s.EXTENDED_ORDER,1)]
        out=s.evaluate(manifest,cases)
        self.assertIn("not compositor FPS",out["qualifier"])
        for k,v in [("exe_sha256","other"),("fixed_initial_green_mask",{"green_samples":301,"sha256":"other"})]:
            alt=copy.deepcopy(cases)
            alt[3][k]=v
            with self.assertRaises(ValueError): s.evaluate(manifest,alt)

if __name__=="__main__":
    unittest.main(verbosity=2)
