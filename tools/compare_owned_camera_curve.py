"""Private camera cleanup OFF/ON/OFF: validates actual RGB, UI and work before exporting."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
from make_public_dense_camera_fixture import PINNED, make
from read_owned_camera_import import exact_record

NAMES=("tail_close","panel_paint","curve_reeval","reload_camera","refresh_light","refresh_shadow","gravity")
CASES=("off-a1","on-b","off-a2")
def need(ok):
    if not ok:raise ValueError("native camera cleanup proof rejected")
def observe_cleanup(t,on):
    x=t["cleanup_step_qpc"];hz=t["qpc_frequency"];duration=t["cleanup_qpc"]
    need(type(x) is list and len(x)==7 and all(type(v) is int and v>=0 for v in x) and
         type(hz) is int and hz>0 and type(duration) is int and duration>0 and
         x[2]>0 and sum(x)<=duration and duration-sum(x)<=max(hz//200,duration//20))
    c=t["curve"]; keys=("compact_requested","channel","curves","moves","lines","skipped","move_failures","line_failures")
    need(type(c) is dict and set(c)==set(keys) and all(type(c[k]) is int and c[k]>=0 for k in keys))
    need(c["compact_requested"]==int(on) and c["channel"]<=6 and 0<c["curves"]<=60000 and
         c["lines"]==99*c["curves"] and c["lines"]==c["moves"]+c["skipped"] and
         c["moves"]>=c["curves"] and c["skipped"]<=98*c["curves"] and
         c["line_failures"]==c["move_failures"]==0)
    need(bool(c["skipped"])==on)
    p=t["raster"];pk=("ok","buttons","uniform","control","x","y","flush_qpc")
    need(type(p) is dict and set(p)==set(pk) and all(type(p[k]) is int for k in pk) and
         p["ok"]==1 and 0<=p["buttons"]<=7 and 0<=p["uniform"]<=1 and 0<=p["control"]<=0xffffffff and
         -8192<=p["x"]<=8192 and -8192<=p["y"]<=8192 and 0<=p["flush_qpc"]<=2*hz)
    safe={"cleanup_steps_ms":{k:1000*v/hz for k,v in zip(NAMES,x)},
          "curve_reeval_share":x[2]/duration,"curve_commands":dict(c),
          "curve_flush_ms":1000*p["flush_qpc"]/hz}
    return safe,tuple(p[k] for k in ("buttons","uniform","control","x","y"))

def private(path,max_bytes):
    need(path.is_file() and not path.is_symlink() and 0<path.stat().st_size<=max_bytes)
    return path.read_bytes()
def release(results,rasters,controls,ids):
    need(len(results)==len(rasters)==len(controls)==len(ids)==3 and len(set(ids))==3)
    need(len(set(rasters))==1 and all(len(v)==128*128*3 for v in rasters) and len(set(controls))==1)
    same_shape=lambda r:(r["curve_commands"]["channel"],r["curve_commands"]["curves"],r["curve_commands"]["lines"])
    need(len({same_shape(x) for x in results})==1)
    a,b,c=(r["cleanup_steps_ms"]["curve_reeval"]+r["curve_flush_ms"] for r in results)
    drift=abs(a-c)
    if drift>.1*(a+c)/2:status="parity_only_control_drift"
    elif min(a,c)-b>max(.05*min(a,c),10.0,2*drift):status="qualified_owned_curve_repaint_improvement"
    else:status="parity_only_no_effect_resolved"
    return {"status":status,"full_128x128_private_rgb_exact":True,"native_control_and_current_point_exact":True,
            "selection_plus_queue_drain_ms":[a,b,c],"measurements":results,
            "qualification":"Same authored ascending scene and instrumented UI. No renderer/real model/FPS claim."}

def compare(root,exe,motion):
    exe_pin=sha256(private(exe,64*1024*1024)).hexdigest()
    asset=private(motion,600000)
    need(motion.name=="camera-8000-asc.vmd" and sha256(asset).hexdigest()==PINNED[motion.name])
    manifests=json.loads(private(root/"manifest.json",8192))
    need(set(manifests)==set(CASES))
    results=[];rasters=[];controls=[];ids=[]
    for i,name in enumerate(CASES):
        m=manifests[name];need(m["exe_sha256"]==exe_pin and m["motion_sha256"]==PINNED[motion.name] and
            type(m["process_created_100ns"]) is int and m["process_created_100ns"]>0)
        case=root/name
        t=json.loads(private(case/"camera-import.json",8192))
        accepted=exact_record(t,asset,m["pid"],m["ui_tid"],8000,False)
        row,flags=observe_cleanup(t,i==1)
        row.update(order=name,base=accepted)
        results.append(row);controls.append(flags);ids.append((m["pid"],m["process_created_100ns"]))
        rasters.append(private(case/"curve-rgb.private",49152))
    need(len({i[1] for i in ids})==3)
    return release(results,rasters,controls,ids)

def selftest():
    rs=[];ys=[]
    for i in range(3):
        t=dict(cleanup_step_qpc=[5,5,80 if i==1 else 200,5,5,5,5],
               cleanup_qpc=110 if i==1 else 230,qpc_frequency=1000,
               curve=dict(compact_requested=int(i==1),channel=6,curves=100,moves=100 if i==1 else 9900,
                          lines=9900,skipped=9800 if i==1 else 0,move_failures=0,line_failures=0),
               raster=dict(ok=1,buttons=2,uniform=0,control=17,x=7,y=11,flush_qpc=0))
        x,y=observe_cleanup(t,i==1);rs.append(x);ys.append(y)
    pixels=bytes(49152)
    ids=[(10,1),(20,2),(30,3)]
    assert release(rs,[pixels]*3,ys,ids)["status"]=="qualified_owned_curve_repaint_improvement"
    wrong=list(ys);wrong[-1]=(3,*wrong[-1][1:])
    for ps,cs in (([pixels,pixels[:-1]+b"\1",pixels],ys),([pixels]*3,wrong)):
        try:release(rs,ps,cs,ids)
        except ValueError:continue
        raise AssertionError("clipped or changed private RGB/control witness accepted")
    print("PASS native camera cleanup: route, timing and exact pixel/control rejects")
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("root",nargs="?",type=Path);p.add_argument("exe",nargs="?",type=Path);p.add_argument("motion",nargs="?",type=Path)
    a=p.parse_args()
    if a.self_test:selftest()
    else:
        try:print(json.dumps(compare(a.root,a.exe,a.motion),allow_nan=False))
        except (AttributeError,ValueError,KeyError,IndexError,TypeError,OSError,OverflowError):
            p.exit(2,"Owned camera cleanup rejected private native raster, counters or timing.\n")
