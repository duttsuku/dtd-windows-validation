"""Fail-closed geometry comparison, not display/FPS or GPU-internal work proof."""
from hashlib import sha256
import argparse
import json
from pathlib import Path
import statistics

CORE_ORDER=["A","V","A","M","A"]
EXTENDED_ORDER=["A","V","A","T","A","M","A"]
TRIANGLES_ORDER=["A","T","A"]
PHASES=["ray-off-stopped","ray-off-play-b"]
KINDS=["fixed","effect","shadow","outline","projected"]

def need(ok,msg):
    if not ok:
        raise ValueError(msg)

def number(s):
    need(s.isascii() and s.isdecimal() and len(s)<=20,"nondecimal field")
    n=int(s)
    need(n<=2**64-1,"numeric overflow")
    return n

def read_draw(path):
    need(path.is_file() and path.stat().st_size<=5_000_000,"missing/oversized draw tape")
    t=path.read_text(encoding="utf-8-sig")
    lines=t.splitlines()
    head=lines[0].split(",")
    need(len(head)==6 and head[0]=="dtd_geo_draw_v1","bad draw header")
    pid,tid,hz,rows,bad=map(number,head[1:])
    need(pid>0 and tid>0 and hz>0 and not bad and 0<rows<=32768 and rows==len(lines)-2 and
         lines[-1]==f"end,{rows}" and t.endswith("\n"),"incomplete draw tape")
    result=[]
    end=0
    for idx,text in enumerate(lines[1:-1]):
        f=tuple(map(number,text.split(",")))
        need(len(f)==10+3*len(KINDS) and f[0]==idx and f[3] in (0,1) and
             end<=f[1]<=f[2] and f[7]<=f[6],"bad draw row order/range")
        streams=dict(zip(KINDS,(f[i:i+3] for i in range(10,len(f),3))))
        need(all(0<=succ<=attempt and (succ>0 or tris==0) for attempt,succ,tris in streams.values()),
             "draw outcome contradictory")
        result.append((f,streams))
        end=f[2]
    return (pid,tid,hz),result

def analyze_draw(draw,meta,fixture):
    identity,rows=draw
    windows=meta["residual_windows"]
    need([w["label"] for w in windows]==PHASES,"wrong measured phases")
    need(windows[0]["inner_end"]<windows[1]["inner_begin"],"overlapping phase windows")
    ans={}
    for idx,w in enumerate(windows):
        pid,tid,hz=identity
        need((pid,tid,hz)==(w["pid"],w["window_tid"],w["frequency"]),"draw tape/window identity differs")
        lo,hi=w["inner_begin"],w["inner_end"]
        need(rows[0][0][1]<=lo<hi<=rows[-1][0][2] and 7.8<=(hi-lo)/hz<=9.3,
             "not bounded 8s phase")
        need(w["outer_end"]>=hi and w["outer_begin"]<=lo,"CPU/draw window ordering differs")
        motion=w.get("observed_model_movement_px")
        need(isinstance(motion,(int,float)) and (motion>=3 if idx else 0<=motion<=1),"model movement not verified")
        actual=[]
        teams=[]
        frame_ends=[]
        for f,streams in rows:
            if f[2]<=lo or f[1]>=hi:
                continue
            need(f[3]==idx,"motion transition inside a measured phase")
            if f[1]<lo or f[2]>hi:
                continue
            need((f[4],f[5])==(fixture["vertices"],fixture["materials"]),"actual render vertex/material counts differ")
            need(all(streams[k]==(0,0,0) for k in KINDS[2:]),"extra shadow/outline passes confound contrast")
            owned=[k for k in KINDS[:2] if streams[k][0]]
            need(len(owned)==1,"no owned geometry draw or mixed renderer")
            k=owned[0]
            expected=(fixture["nonempty_subsets"],fixture["nonempty_subsets"],fixture["triangles"])
            need(streams[k]==expected,"actual submitted/successful draws or triangles disagree")
            need(f[6:8]==(1,1),"unexpected Present attempts/failures")
            need(1<=f[9]<=f[8]<=4,"missing or invalid PMX actual team witness")
            teams.append(f[8:10])
            actual.append(k)
            frame_ends.append(f[2])
        need(len(actual)>=8 and len(set(actual))==1 and len(set(teams))==1,"insufficient or mixed validated draw observations")
        dt=(w["outer_end"]-w["outer_begin"])/hz
        need(dt>0 and w["process_cpu"]>=0,"invalid process CPU")
        frame_gaps=sorted((b-a)*1000/hz for a,b in zip(frame_ends,frame_ends[1:]))
        def pct(q): return frame_gaps[min(len(frame_gaps)-1,round(q*(len(frame_gaps)-1)))]
        ans[PHASES[idx]]={"complete_frames_with_draw_and_api_present":len(actual),
                         "lower_bound_api_present_per_second":len(actual)*hz/(hi-lo),
                         "process_cpu_cores":w["process_cpu"]/dt,"fixed_or_effect":actual[0],
                         "subsets_per_frame":fixture["nonempty_subsets"],
                         "submitted_triangles_per_frame":fixture["triangles"],
                         "movement_px":motion,"observed_team":teams[0],
                         "app_frame_end_gap_p95_ms":pct(.95),"app_frame_end_gap_p99_ms":pct(.99),
                         "duration_s":(hi-lo)/hz}
    return ans

def evaluate(manifest, cases):
    order=list(manifest["order"])
    need(order in (CORE_ORDER,EXTENDED_ORDER,TRIANGLES_ORDER) and [c["case"] for c in cases]==order,"not a sealed geometry order")
    need(len({(c["pid"],c["creation_100ns"]) for c in cases})==len(order),"reused launch")
    need(len({c["exe_sha256"] for c in cases})==1,"different EXE")
    need(all(c["vmd_sha256"]==manifest["vmd"] and c["pmx_sha256"]==manifest["cases"][c["case"]]["sha256"]
             for c in cases),"input digest mismatch")
    p=cases[0]["fixed_initial_green_mask"]
    need(p["green_samples"]>=120 and all(c["fixed_initial_green_mask"]==p for c in cases),
         "initial raster evidence not matched")
    need(all(all(c["windows"][name]["fixed_or_effect"]==cases[0]["windows"][name]["fixed_or_effect"]
             for name in PHASES) for c in cases),"renderer path changed")
    need(len({tuple(c["windows"][n]["observed_team"]) for c in cases for n in PHASES})==1,
         "observed PMX worker cap/team differed across cases or phases")
    observations={}
    for phase in PHASES:
        rows=[c["windows"][phase] for c in cases]
        out={}
        for i in range(1,len(order),2):
            l,b,r=[rows[j] for j in (i-1,i,i+1)]
            cpu=[x["process_cpu_cores"] for x in (l,b,r)]
            api=[x["lower_bound_api_present_per_second"] for x in (l,b,r)]
            movement=[x["movement_px"] for x in (l,b,r)]
            out[cases[i]["case"]]={"abc_cpu":cpu,"cpu_change_vs_bookend_mean":cpu[1]-statistics.mean(cpu[::2]),
                                     "bookend_cpu_range":abs(cpu[2]-cpu[0]),
                                     "abc_api_present_rate_lower_bound":api,
                                     "api_rate_within_10pct":max(api)-min(api)<=.10*max(api),
                                     "play_motion_within_15pct_or_1px":max(movement)-min(movement)<=max(1,.15*max(movement)),
                                     "observed_work":[[x["subsets_per_frame"],x["submitted_triangles_per_frame"]]
                                                      for x in (l,b,r)]}
        observations[phase]=out
    return {"qualifier":"virtual Windows same-EXE synthetic model draw and observed API Present only; "
                        "not compositor FPS, per-primitive GPU work or original scene cause",
            "observed_team_requested_actual":cases[0]["windows"][PHASES[0]]["observed_team"],
            "cautions":["V changes loaded vertices and can change allocation/cache workload; requested and observed teams were checked",
                        "T duplicates nondegenerate indexed triangles; changes possible depth/overdraw/cache work",
                        "M uses more identical nonempty materials; increases draw calls with same triangles",
                        "matched initial sampled green raster, not full image equality or temporal visibility",
                        "if API rate/motion varies or A bookends drift, do not attribute CPU changes alone"],
            "comparisons":observations}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("fixture",type=Path)
    p.add_argument("results",type=Path)
    p.add_argument("exe_sha256")
    p.add_argument("--compact-treatment",action="store_true")
    p.add_argument("--common-cap-30",action="store_true")
    p.add_argument("--negative-repeat-guard",action="store_true")
    a=p.parse_args()
    manifest=json.loads((a.fixture/"geometry.json").read_text(encoding="utf-8-sig"))
    if a.compact_treatment:
        need(manifest["order"]==TRIANGLES_ORDER and manifest["cases"]["T"]["triangles"]==31752,"wrong duplicate fixture")
        dense=dict(manifest["cases"]["T"])
        manifest["cases"]["A"]=dense
        if a.negative_repeat_guard:
            need(manifest.get("negative_repeat_guard")=="same_winding_last_triangle_rotation","negative fixture proof absent")
        else:
            need(manifest.get("negative_repeat_guard") is None,"unexpected negative fixture")
        manifest["cases"]["T"]=dict(dense,triangles=31752 if a.negative_repeat_guard else 7938)
    cases=[]
    for idx,k in enumerate(manifest["order"],1):
        result=a.results/f"case-{idx}"
        m=json.loads((result/"window.json").read_text(encoding="utf-8-sig"))
        seal=json.loads((a.results/f"case-{idx}.identity.json").read_text(encoding="utf-8-sig"))
        need(seal["case"]==k and seal["exe_sha256"]==a.exe_sha256,"wrapper launch seal mismatch")
        for asset,hashname in ((manifest["cases"][k]["name"],"pmx_sha256"),(manifest["motion"],"vmd_sha256")):
            need(sha256((a.fixture/asset).read_bytes()).hexdigest()==seal[hashname],"asset changed after observation")
        if a.compact_treatment:
            need(seal["compact"] is (k=="T"),"renderer treatment intent mismatch")
            crop=m["geometry_pixel_evidence"].get("central_exact_rgb_sha256","")
            need(len(crop)==64 and all(c in "0123456789abcdef" for c in crop),"missing stationary central pixels")
        if a.common_cap_30:
            need(all(w.get("geometry_common_cap")==30 for w in m["residual_windows"]),"missing matched FPS menu proof")
        d=read_draw(result/"geometry-draw.csv")
        cases.append(dict(seal,pid=m["pid"],creation_100ns=m["process_created_100ns"],
                          fixed_initial_green_mask=m["geometry_pixel_evidence"],
                          windows=analyze_draw(d,m,manifest["cases"][k])))
    value=evaluate(manifest,cases)
    if a.compact_treatment:
        value["mode"]="same_ready_duplicate_triangles_compact_runtime"
        value["exact_stationary_central_color_equal"]=True
        if a.negative_repeat_guard:
            value["mode"]="native_guard_kept_full_submission_after_single_nonrepeat_triangle"
    if a.common_cap_30:
        matches=all(row["api_rate_within_10pct"] is True and all(25<=r<=34 for r in row["abc_api_present_rate_lower_bound"])
                    for phase in value["comparisons"].values() for row in phase.values())
        value["comparison_cap_30_matched"]=matches
        value["app_frame_end_gaps_ms"]=[{phase:[row["app_frame_end_gap_p95_ms"],row["app_frame_end_gap_p99_ms"]]
                                          for phase,row in c["windows"].items()} for c in cases]
    print(json.dumps(value,sort_keys=True))
if __name__=="__main__": main()
