"""Validate private native blend, verified Present, and fixed-fixture pixels."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import re
from PIL import Image
import pipeline_replay
from dtd_blend_pixels import verify, is_tile

CASES=("opaque-a1","opaque-a2","trans-a1","trans-b","trans-a2")
def need(ok,why):
    if not ok: raise ValueError(why)

def read(file,max_size):
    need(file.is_file() and not file.is_symlink() and 0<file.stat().st_size<=max_size,"invalid private runner file")
    return file.read_bytes()
def json_read(file): return json.loads(read(file,250000).decode("utf-8-sig"))

def tape_rows(raw,w,on,opaque):
    need(raw.endswith(b"\n"),"blend tape truncated")
    lines=raw.decode("ascii").splitlines()
    need(2<=len(lines)<=8194,"blend tape bound")
    m=re.fullmatch(r"header,1,(\d+),(\d+)",lines[0])
    need(m and tuple(map(int,m.groups()))==(w["pid"],w["frequency"]),"blend tape process or clock")
    need(lines[-1]==f"footer,{len(lines)-2},0","blend incomplete or dropped")
    rows=[]
    prev=-1
    for line in lines[1:-1]:
        need(re.fullmatch(r"row,"+r"\d+,"*8+r"\d+",line),"blend malformed row")
        q,tid,mode,eligible,prefix,repeat,retry_ok,omitted,op=map(int,line.split(",")[1:])
        need(q>=prev and tid==w["window_tid"],"blend wrong owner/order")
        prev=q
        need(mode==int(on) and eligible+op==120 and (op==120)==opaque,"unmatched case or material topology")
        need(prefix==eligible*3 and repeat+omitted==eligible*3 and retry_ok==repeat,"imbalance in actual setter counts")
        need(omitted==(prefix if on else 0),"actual omission != successful writes in branch")
        rows.append((q,eligible,prefix,repeat,retry_ok,omitted,op))
    return rows

def fixed_pixels(case,w,rows,pipeline_bytes):
    fixed=json_read(case/"fixed.json")
    need([fixed[x] for x in ("pid","tid","birth","frequency")]==[w[x] for x in
              ("pid","window_tid","process_created_100ns","frequency")],"pixel process / birth")
    cs=fixed["captures"]
    need(len(cs)==2 and cs[0]["begin"]<=cs[0]["end"]<cs[1]["begin"]<=cs[1]["end"]<w["inner_begin"] and
         cs[0]["layout"]==cs[1]["layout"],"pixel clock or layout")
    mid=(cs[0]["end"],cs[1]["begin"])
    need(any(mid[0]<=r[0]<=mid[1] for r in rows),"no proven compatible model draw between samples")
    need(any(m and m[2]=="present" and m[5]=="0x00000000" and mid[0]<=int(m[3])<=int(m[4])<=mid[1]
             for m in (pipeline_replay.EVENT.fullmatch(line) for line in pipeline_bytes.decode("ascii").splitlines())),
         "no successful Present between samples")
    images=[]
    for i,c in enumerate(cs):
        png=case/f"fixed-{i}.png"
        need(sha256(read(png,8_000_000)).hexdigest()==c["sha"],"pixel hash mismatch")
        with Image.open(png) as f:
            need(f.format=="PNG" and 128<=f.width<=1024 and 120<=f.height<=1024,"pixel PNG scope")
            images.append(f.convert("RGB"))
    need(images[0].size==images[1].size and images[0].tobytes()==images[1].tobytes(),"fixed pixels differ between Presents")
    return images[0],cs[0]["layout"]

def crop_for(im):
    width,height=im.size
    found=[(i%width,i//width) for i,rgb in enumerate(im.getdata()) if is_tile(rgb)]
    need(len(found)>2000,"calibration lost model")
    x0=min(x for x,y in found);y0=min(y for x,y in found)
    x1=max(x for x,y in found)+1;y1=max(y for x,y in found)+1
    padx=round((x1-x0)*0.13/(12-0.26));pady=round((y1-y0)*0.13/(10-0.26))
    result=(x0-padx,y0-pady,x1+padx,y1+pady)
    need(1<=result[0] and 1<=result[1] and result[2]<width-1 and result[3]<height-1,"clipped/not frontal tile ROI")
    return result

def reduce(root,sha):
    imgs=[];layouts=[];metrics=[];ids=[]
    manifest=json_read(root/"checks.json")
    need(set(manifest)==set(CASES),"unexpected case set")
    for name in CASES:
        mode=name=="trans-b";opaque=name.startswith("opaque")
        case=root/name; meta=json_read(case/"window.json")
        windows=meta["residual_windows"]
        need([s["label"] for s in windows]==["ray-off-play-a","ray-off-stopped","ray-off-play-b"],"CPU phases")
        w=windows[1];ids.append((w["pid"],w["process_created_100ns"]))
        need(w["observed_model_movement_px"]<=1 and w["frequency"]>0 and
             w["inner_begin"]<w["inner_end"] and w["outer_begin"]<=w["inner_begin"] and
             w["inner_end"]<=w["outer_end"],"stopped timing didn't validate")
        q0,q1=w["inner_begin"],w["inner_end"]
        raw=read(case/"blend-native.csv",800_000)
        pipeline=read(case/"pipeline.csv",4_000_000)
        identity=manifest[name]
        need(identity["exe"]==sha["exe"] and identity["pmx"]==sha["opaque" if opaque else "trans"] and
             identity["vmd"]==sha["vmd"] and identity["blend"]==sha256(raw).hexdigest() and
             identity["pipeline"]==sha256(pipeline).hexdigest(),"file identity changed or digest mismatch")
        rowset=tape_rows(raw,w,mode,opaque)
        stable=[r for r in rowset if q0<=r[0]<=q1]
        need(len(stable)>=60 and stable[-1][0]-stable[0][0]>=0.85*(q1-q0),"material tape coverage")
        eligibility,prefix,repeat,retry_ok,omitted,op=(sum(r[idx] for r in stable) for idx in range(1,7))
        if mode: need(eligibility>0 and omitted>=0.95*3*eligibility,"B did not omit enough observed eligible calls")
        else: need(omitted==0,"control omitted calls")
        pipe=pipeline_replay.replay(pipeline,{"child_exit_ok":True,"sealed_tape_sha256":identity["pipeline"],
           "pid":w["pid"],"ui_tid":w["window_tid"],"qpc_frequency":w["frequency"],
           "stable_windows":[{"name":"ray-off-stopped","begin_qpc":q0,"end_qpc":q1}]})
        stop=pipe["phases"]["ray-off-stopped"]
        need(stop["status"]=="ok" and stop["present_api_d3d_ok_per_s"]>0,"stopped Present unavailable")
        image,layout=fixed_pixels(case,w,rowset,pipeline)
        imgs.append(image);layouts.append(layout)
        rate=w["process_cpu"]*w["frequency"]/(w["outer_end"]-w["outer_begin"])
        need(math.isfinite(rate) and 0<rate<=64,"bad process CPU")
        metrics.append({"name":name,"rows":len(stable),"eligible_materials":eligibility,
                        "prefix_successes":prefix,"repeat_calls":repeat,"repeat_successes":retry_ok,
                        "actual_omissions":omitted,"opaque_materials":op,"process_logical_cores":rate,
                        "draw_wall_ms":stop["stage_wall_spans"]["draw_models"],
                        "present_api_d3d_ok_per_s":stop["present_api_d3d_ok_per_s"]})
    need(len(set(ids))==5 and len(set(layouts))==1 and len({im.size for im in imgs})==1,
         "fresh processes and identical view layout required")
    crop=crop_for(imgs[0])
    w,h=crop[2]-crop[0],crop[3]-crop[1]
    parity=verify(w,h,*(i.crop(crop).tobytes() for i in imgs))
    return {"status":"ok","pixels":parity,"comparisons":metrics,
            "qualification":"One same-host run, synthetic material workload; no claim of graphics root cause or displayed FPS."}

def selftest():
    w={"pid":11,"frequency":1000,"window_tid":12}
    for line,on,opaque in (("row,10,12,1,120,360,0,0,360,0",True,False),
                           ("row,10,12,0,120,360,360,360,0,0",False,False),
                           ("row,10,12,0,0,0,0,0,0,120",False,True)):
        raw=("header,1,11,1000\n"+line+"\nfooter,1,0\n").encode()
        assert len(tape_rows(raw,w,on,opaque))==1
        for mutated in (raw.replace(b"footer,1,0",b"footer,1,1"),
                        raw.replace(b"header,1,11",b"header,1,10"),
                        raw.replace(b"row,10,12",b"row,10,13")):
            try: tape_rows(mutated,w,on,opaque)
            except ValueError: continue
            raise AssertionError("invalid tape accepted")
    for line, on in (("row,10,12,1,120,359,1,1,359,0",True),
                     ("row,10,12,0,120,360,360,0,0,0",False)):
        raw=("header,1,11,1000\n"+line+"\nfooter,1,0\n").encode()
        try: tape_rows(raw,w,on,False)
        except ValueError: continue
        raise AssertionError("accepted failed native setter")
    print("PASS omission tape: actual B, A and opaque plus 11 fail-closed rejects")

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("root",nargs="?",type=Path)
    p.add_argument("hashes",nargs="?")
    args=p.parse_args()
    if args.self_test: selftest()
    else:
        try: print(json.dumps(reduce(args.root,json.loads(args.hashes)),allow_nan=False))
        except (AssertionError,AttributeError,KeyError,IndexError,OSError,TypeError,ValueError,ZeroDivisionError):
            p.exit(2,"Owned blend comparison rejected private counters, identity or fixed pixel parity.\n")
