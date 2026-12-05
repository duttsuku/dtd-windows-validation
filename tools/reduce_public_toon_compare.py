"""Private native toon safety/readback, for independent dispatch-only scout."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import re
from PIL import Image
import pipeline_replay
from dtd_blend_pixels import is_tile

CASES={"off-a1":0,"shadow":2,"on-b":1,"off-a2":0}
GATE_CODE={
    "CPU phases": "CPU_PHASES",
    "OFF actually cached": "OFF_ACTUALLY_CACHED",
    "ON not an isolated computation cache": "ON_NOT_AN_ISOLATED_COMPUTATION_CACHE",
    "artifact digest changed": "ARTIFACT_DIGEST_CHANGED",
    "bad process CPU": "BAD_PROCESS_CPU",
    "calibration lost model": "CALIBRATION_LOST_MODEL",
    "clipped/not frontal tile ROI": "CLIPPED_NOT_FRONTAL_TILE_ROI",
    "did not resolve intended material reuse": "DID_NOT_RESOLVE_INTENDED_MATERIAL_REUSE",
    "failed Present or device recovery in scored phase": "FAILED_PRESENT_OR_DEVICE_RECOVERY_IN_SCORED_PHASE",
    "fixed native RGB mismatch": "FIXED_NATIVE_RGB_MISMATCH",
    "fixed pixels differ between Presents": "FIXED_PIXELS_DIFFER_BETWEEN_PRESENTS",
    "frontal fixture clipped": "FRONTAL_FIXTURE_CLIPPED",
    "inexact ordered phase set": "INEXACT_ORDERED_PHASE_SET",
    "invalid private runner file": "INVALID_PRIVATE_RUNNER_FILE",
    "known fixed material pixels not present": "KNOWN_FIXED_MATERIAL_PIXELS_NOT_PRESENT",
    "native shadow matrix diff or FP change": "NATIVE_SHADOW_MATRIX_DIFF_OR_FP_CHANGE",
    "no proven compatible model draw between samples": "NO_PROVEN_COMPATIBLE_MODEL_DRAW_BETWEEN_SAMPLES",
    "no successful Present between samples": "NO_SUCCESSFUL_PRESENT_BETWEEN_SAMPLES",
    "not an owned stopped phase": "NOT_AN_OWNED_STOPPED_PHASE",
    "owned process, phase geometry/light/matrix or layout mismatch": "OWNED_PROCESS_PHASE_GEOMETRY_LIGHT_MATRIX_OR_LAYOUT_MISMATCH",
    "pixel PNG scope": "PIXEL_PNG_SCOPE",
    "pixel clock or layout": "PIXEL_CLOCK_OR_LAYOUT",
    "pixel hash mismatch": "PIXEL_HASH_MISMATCH",
    "pixel process / birth": "PIXEL_PROCESS_BIRTH",
    "private light or matrix fingerprint drift": "PRIVATE_LIGHT_OR_MATRIX_FINGERPRINT_DRIFT",
    "shadow missing native recompute": "SHADOW_MISSING_NATIVE_RECOMPUTE",
    "toon draw coverage": "TOON_DRAW_COVERAGE",
    "toon mode, owner, expected material count or fingerprint cadence": "TOON_MODE_OWNER_EXPECTED_MATERIAL_COUNT_OR_FINGERPRINT_CADENCE",
    "toon tape malformed row": "TOON_TAPE_MALFORMED_ROW",
    "toon tape ownership or completeness": "TOON_TAPE_OWNERSHIP_OR_COMPLETENESS",
    "toon tape size": "TOON_TAPE_SIZE",
    "toon tape truncated": "TOON_TAPE_TRUNCATED",
    "unexpected private fingerprint": "UNEXPECTED_PRIVATE_FINGERPRINT",
}
_case="setup"
SAFE_CASES=frozenset(CASES)|{"setup","pair"}
SAFE_GATES=frozenset((*GATE_CODE.values(),"PIPELINE_PAYLOAD","REJECT_UNCLASSIFIED"))

class GateReject(ValueError):
    def __init__(self, code):
        self.label=code if code in SAFE_GATES else "REJECT_UNCLASSIFIED"
        self.case=_case if _case in SAFE_CASES else "setup"
    def safe_line(self):
        return f"Owned toon comparison rejected: case={self.case}; gate={self.label}."

def replay_checked(*args):
    try: return pipeline_replay.replay(*args)
    except (AttributeError,IndexError,KeyError,OSError,TypeError,ValueError,ZeroDivisionError):
        raise GateReject("PIPELINE_PAYLOAD") from None

def need(ok,why):
    if not ok: raise GateReject(GATE_CODE.get(why,'REJECT_UNCLASSIFIED'))

def read(file,max_size):
    need(file.is_file() and not file.is_symlink() and 0<file.stat().st_size<=max_size,"invalid private runner file")
    return file.read_bytes()
def json_read(file): return json.loads(read(file,250000).decode("utf-8-sig"))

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


def tape_rows(raw,w,mode):
    need(raw.endswith(b"\n"),"toon tape truncated")
    ls=raw.decode("ascii").splitlines()
    need(2<=len(ls)<=8194,"toon tape size")
    need(ls[0]==f'header,1,{w["pid"]},{w["frequency"]}' and ls[-1]==f"footer,{len(ls)-2},0",
         "toon tape ownership or completeness")
    last=-1;out=[]
    for j,s in enumerate(ls[1:-1]):
        m=re.fullmatch(r"row,"+r"\d+,"*9+r"[0-9a-f]{16},[0-9a-f]{16}",s)
        need(m,"toon tape malformed row")
        x=s.split(",")
        q,tid,kind,calls,build,hits,audit,bad,has=map(int,x[1:10])
        lh,mh=x[10:]
        need(q>=last and tid==w["window_tid"] and kind==mode and calls==120 and 0<=hits<=119 and has==int(j%8==0),
             "toon mode, owner, expected material count or fingerprint cadence")
        need(bad==0,"native shadow matrix diff or FP change")
        if mode==0: need(build==calls and hits==audit==0,"OFF actually cached")
        elif mode==2: need(build==calls and audit==hits,"shadow missing native recompute")
        else: need(build+hits==calls and audit==0,"ON not an isolated computation cache")
        need((lh!=16*"0" and mh!=16*"0") if has else lh==mh==16*"0","unexpected private fingerprint")
        out.append((q,build,hits,audit,lh,mh,has));last=q
    return out

def proof_ticks(w,frequency):
    q0,q1 = w["inner_begin"],w["inner_end"]
    need(w["observed_model_movement_px"]<=1 and frequency>0 and
         w["outer_begin"]<=q0<q1<=w["outer_end"],"not an owned stopped phase")
    return q0,q1

def read_case(root,name,expected,all_identities):
    global _case
    _case=name
    mode=CASES[name]
    case=root/name; meta=json_read(case/"window.json")
    windows=meta["residual_windows"]
    need([s["label"] for s in windows]==["ray-off-play-a","ray-off-stopped","ray-off-play-b"],"CPU phases")
    w=windows[1];fre=w["frequency"];q0,q1=proof_ticks(w,fre)
    raw=read(case/"toon-native.csv",800000)
    pipeline=read(case/"pipeline.csv",4_000_000)
    identity=all_identities[name]
    need(identity["exe"]==expected["exe"] and identity["pmx"]==expected["pmx"] and identity["vmd"]==expected["vmd"] and
         identity["toon"]==sha256(raw).hexdigest() and identity["pipeline"]==sha256(pipeline).hexdigest(),"artifact digest changed")
    rows=tape_rows(raw,w,mode);stable=[r for r in rows if q0<=r[0]<=q1]
    need(len(stable)>=60 and stable[-1][0]-stable[0][0]>=.85*(q1-q0),"toon draw coverage")
    fps=[(r[4],r[5]) for r in stable if r[6]]
    need(len(fps)>=6 and len(set(fps))==1,"private light or matrix fingerprint drift")
    # Shadow must exercise reuse and actually recompute all reported hits
    # **before** ON is started by the supervising script.
    hit=sum(r[2] for r in stable); audits=sum(r[3] for r in stable)
    need((hit>=.9*119*len(stable)) if mode else hit==0,"did not resolve intended material reuse")
    stats=replay_checked(pipeline,{"child_exit_ok":True,"sealed_tape_sha256":identity["pipeline"],
        "pid":w["pid"],"ui_tid":w["window_tid"],"qpc_frequency":fre,
        "stable_windows":[{"name":"ray-off-stopped","begin_qpc":q0,"end_qpc":q1}]})["phases"]["ray-off-stopped"]
    present=stats["stage_hresult_counts"]["present"]
    need(stats["status"]=="ok" and set(present)=={"0x00000000"},"failed Present or device recovery in scored phase")
    img,layout=fixed_pixels(case,w,rows,pipeline)
    cp=w["process_cpu"]*fre/(w["outer_end"]-w["outer_begin"])
    need(math.isfinite(cp) and 0<cp<=64,"bad process CPU")
    out={"name":name,"rows":len(stable),"hits":hit,"builds":sum(r[1] for r in stable),"shadow_byte_checks":audits,
           "privately_joined_fingerprint_samples":len(fps),"process_logical_cores":cp,
           "draw_wall_ms":stats["stage_wall_spans"]["draw_models"],
           "present_successes_per_second":stats["present_api_d3d_ok_per_s"]}
    return (w["pid"],w["process_created_100ns"]),img,layout,fps[0],out

def reduce(job,expected,only_audit):
    global _case
    _case='setup'
    names=list(CASES)[:2] if only_audit else list(CASES)
    all_identities=json_read(job/"checks.json")
    need(set(all_identities)==set(names),"inexact ordered phase set")
    results=[read_case(job,id,expected,all_identities) for id in names]
    _case='pair'
    identities,imgs,layouts,fingerprints,measures=zip(*results)
    need(len(set(identities))==len(names) and len(set(layouts))==1 and len(set(fingerprints))==1 and
         len({i.size for i in imgs})==1,"owned process, phase geometry/light/matrix or layout mismatch")
    win=crop_for(imgs[0]);crops=[im.crop(win) for im in imgs]
    width,height=crops[0].size
    need(width>=128 and height>=120,"frontal fixture clipped")
    coords=[(int((col+.5)*width/12),int((row+.5)*height/10)) for row in range(10) for col in range(12)]
    need(all(is_tile(crops[0].getpixel(p)) for p in coords),"known fixed material pixels not present")
    packed=[c.tobytes() for c in crops]
    need(all(data==packed[0] for data in packed),"fixed native RGB mismatch")
    if only_audit:
        return {"status":"shadow_safe_to_enable","shadow_byte_checks":measures[1]["shadow_byte_checks"],
                "private_matrix_and_light_fingerprints_agree":True,"exact_private_RGB":True}
    # Shadow has extra native math and is never compared as a performance leg.
    a,b,c=[m for m in measures if m["name"]!="shadow"]; control=lambda key: (a[key],b[key],c[key])
    return {"status":"ok","exact_private_RGB":True,"private_matrix_and_light_fingerprints_agree":True,
            "shadow_byte_checks":measures[1]["shadow_byte_checks"],"performance_siblings":[a,b,c],
            "qualification":"Same-host conditional pilot; not displayed FPS or broad MME/device-reset validation."}

def selftest():
    w=dict(pid=11,frequency=1000,window_tid=10)
    for mode,counts in ((0,"120,120,0,0,0"),(1,"120,1,119,0,0"),(2,"120,120,119,119,0")):
        raw=f"header,1,11,1000\nrow,100,10,{mode},{counts},1,123456789abcdeff,123456789abcdeff\nfooter,1,0\n".encode()
        assert len(tape_rows(raw,w,mode))==1
        for changed in (raw.replace(b"footer,1,0",b"footer,1,1"),
                        raw.replace(b"row,100,10",b"row,100,11"),
                        raw.replace(b"123456789abcdeff",b"0000000000000000")):
            try: tape_rows(changed,w,mode)
            except ValueError: continue
            raise AssertionError("malformed toon evidence accepted")
    print("PASS toon audit rows: three modes, nine negative cases")

if __name__=="__main__":
    cli=argparse.ArgumentParser()
    cli.add_argument("--self-test",action="store_true")
    cli.add_argument("--audit-only",action="store_true")
    cli.add_argument("root",nargs="?",type=Path)
    cli.add_argument("expected",nargs="?")
    args=cli.parse_args()
    if args.self_test:selftest()
    else:
        try:print(json.dumps(reduce(args.root,json.loads(args.expected),args.audit_only),allow_nan=False))
        except GateReject as exc:
            cli.exit(2,exc.safe_line()+"\n")
        except (AttributeError,IndexError,KeyError,OSError,TypeError,ValueError,ZeroDivisionError):
            cli.exit(2,GateReject("REJECT_UNCLASSIFIED").safe_line()+"\n")
