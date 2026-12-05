import itertools
import struct
from tempfile import TemporaryDirectory
from pathlib import Path
import unittest
from normalize_pacing_campaign import ORDER, PMX, MOTION, qualify
from pacing_common_ingest import COLS
from pacing_reduce import Invalid

def bits(f): return struct.unpack("<I",struct.pack("<f",f))[0]

def set_up(root):
    file=lambda i:root/f"arm-{i:02d}"
    arms=[]
    for i,(role,mode) in enumerate(ORDER,1):
        d=file(i);d.mkdir()
        t=1000+50000*i;n=800
        p,tid,birth=10+i,11+i,100000+i
        a={"ordinal":i,"folder":d.name,"role":role,"mode":mode,
           "pid":p,"ui_tid":tid,"birth_filetime":birth,"hwnd":100+i,
           "width":400,"height":500,"raw_branch":1,"normal_exit":True,
           "pe_sha256":"a"*64,"pmx_sha256":PMX[role],"motion_sha256":MOTION,
           "owned_asset_hashes_verified":True,"ordinary_single_play":True,"forced_kill":False,
           "play_post_qpc":t-1,"quiet_begin_qpc":t-1,"quiet_end_qpc":t+42005,
           "stop_post_qpc":t+42006,"viewport_guard":{k:{"client_width":800,"client_height":560,"x":8,"y":8,"centroid_x_milli":x} for k,x in (("pose0",90000),("pose1350",92100),("reset0",90000))},"visual_verified":True}
        arms.append(a)
        v,tris=(64,98) if role=="small" else (16384,32258)
        raw=[f"DTD_PACING_COMMON_V1,{p},{tid},{birth},1000,{n},8192,0,0",",".join(COLS)]
        v2=[f"DTD_PACING_V2,{p},{tid},1000,{n*7},16384,0,0,{birth},{t-2}","seq,kind,begin_qpc,end_qpc,a,b,c,d"]
        for j in range(n):
            o=t+j*20;sec=j/50
            r=(o+11,o+19,o+17,100+i,1,1,1,0x42700000,bits(sec),bits(sec/30),v,tris,4,1,1,1,1,0,400,500)
            raw.append(",".join(map(str,r)))
            for k,x,y,av,bv,cv,dv in [
                ("frame",1,20,1,0,0,0),("sleep",2,9,6,0,0,0),
                ("driver",10,19,0,0,0,0),("scene",11,13,0,0,0,0),
                ("catchup",13,14,bits(sec),bits((j+1)/50),j,j+1),
                ("physics",14,15,0,0,0,0),("present",16,18,0,0,0,0)]:
                v2.append(f'{j+1},{k},{o+x},{o+y},{av},{bv},{cv},{dv}')
        (d/"common.csv").write_text("\n".join(raw)+"\n")
        if mode=="on":(d/"v2.csv").write_text("\n".join(v2)+"\n")
    return {"schema":"DTD-stock-pacing-launcher/1","pe_sha256":"a"*64,
            "runtime_manifest_sha256":"b"*64,"adapter_inventory_sha256":"c"*64,
            "runner_scope_sha256":"d"*64,"launcher_qpc_hz":1000,"arms":arms}

class Campaign(unittest.TestCase):
    def test_real_synthetic_files_and_bad_generation(self):
        with TemporaryDirectory() as d:
            p=Path(d)
            meta=set_up(p)
            for _ in range(2):  # no one-shot ordering state between calls
                z=qualify(p,meta)
                self.assertEqual([a["api_present_hz"] for a in z["arms"]],[50]*6)
                self.assertIsNone(z["actual_display_fps"])
                self.assertEqual(z["arms"][1]["v2_wall_phases"]["slow_median_ms"]["sleep_wall_excess"],1)
            (p/"arm-02/v2.csv").write_text("broken")
            mixed=qualify(p,meta)
            self.assertEqual(mixed["status"],"owned_stock_pacing_common_baseline_only")
            self.assertNotIn("arms",mixed)
            self.assertEqual(set(mixed["common_off_baselines"]),{"small","deep"})
            (p/"arm-01/common.csv").write_text("broken")
            mixed=qualify(p,meta)
            self.assertEqual(set(mixed["common_off_baselines"]),{"deep"})
            (p/"arm-04/common.csv").write_text("broken")
            self.assertEqual(qualify(p,meta)["status"],"owned_stock_pacing_not_qualified")
            meta["arms"][1]["birth_filetime"]=meta["arms"][0]["birth_filetime"]
            with self.assertRaises(Invalid):qualify(p,meta)
