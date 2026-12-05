#!/usr/bin/env python3
"""Scoped, aggregate-only hosted DTD pacing reducer; no scheduler qualification."""
from argparse import ArgumentParser
import json
from pathlib import Path
import re
import stat
from pacing_common_ingest import parse_common
from pacing_ingest import ingest
from pacing_reduce import require,reduce_window

MOTION="eb857d6339617b2da1d4a02010aee76d53f59c9251c873a93967c7169832a8c1"
PMX={"small":"8cbb4ba16a30527bbd2d6610e6b77c2e52aae96022b090600fb751947959a759",
     "deep":"a19bcb5f9531c38648d924e6c7289a505cae855846d77cebbc9b6183f4911e02"}
ORDER=tuple((role,mode) for role in ("small","deep") for mode in ("off","on","off"))
HEX=re.compile(r"[0-9a-f]{64}\Z")

def plain(p, kind):
    s=p.lstat()
    require(not p.is_symlink() and
            not (getattr(s,"st_file_attributes",0)&getattr(stat,"FILE_ATTRIBUTE_REPARSE_POINT",1024)) and
            (stat.S_ISREG(s.st_mode) if kind=="file" else stat.S_ISDIR(s.st_mode)), "unowned staging entry")
    return s
def read(p, cap=7_999_999):
    s=plain(p,"file")
    require(0<s.st_size<=cap,"invalid file size")
    return p.read_text(encoding="ascii",errors="strict")
def unique(pairs):
    r={}
    for k,v in pairs:
        require(k not in r,"duplicate receipt key")
        r[k]=v
    return r

def qualify(staging, metadata, parse=parse_common, detailed=ingest, reduce=reduce_window):
    require(metadata["schema"]=="DTD-stock-pacing-launcher/1","wrong launcher schema")
    ids=[metadata[k] for k in ("pe_sha256","runtime_manifest_sha256","adapter_inventory_sha256","runner_scope_sha256")]
    require(all(type(x) is str and HEX.fullmatch(x) for x in ids),"unverified setup fingerprint")
    hz=metadata["launcher_qpc_hz"]
    require(type(hz) is int and 1000<=hz<=1_000_000_000,"invalid launcher QPC")
    all_arms=metadata["arms"]
    require(len(all_arms)==6,"must have six complete fresh arms")
    redactions={
        "native tape integrity":"tape_integrity",
        "common clock or row bound":"common_header",
        "not enough settled common rows":"insufficient_settled",
        "failed/missing/paint/reset frame inside chosen window":"mixed_or_failed_frames",
        "wrong held Root motion":"root_motion",
        "not actual monotonically progressing playback":"motion_progress",
        "common V2 clock or generation mismatch":"generation_clock",
        "WM_PAINT or actual off-frame paint driver inside ordinary measurement":"paint",
        "unmatched actual Present":"unmatched_present",
        "wrong native schema":"schema",
        "backwards or discontinuous native playback cursor":"playback_cursor",
        "nonordinary or repeated frame in selected interval":"noncontiguous",
        "bad native quiet interval":"outside_quiet",
        "observed motion falls outside five percent of same QPC window":"motion_rate",
    }
    bins={}; actors=set(); births=set(); previous=None; sizes=set(); placement=set()
    failures=[]
    for i,(a,(role,mode)) in enumerate(zip(all_arms,ORDER),1):
        folder=f"arm-{i:02d}"
        require((a["ordinal"],a["folder"],a["role"],a["mode"])==(i,folder,role,mode),"wrong arm order")
        require(a["pe_sha256"]==ids[0] and a["pmx_sha256"]==PMX[role] and a["motion_sha256"]==MOTION and
                a["normal_exit"] is True and a["forced_kill"] is False and a["ordinary_single_play"] is True and
                a["owned_asset_hashes_verified"] is True and a["visual_verified"] is True, "unowned launch")
        pair=a["pid"],a["birth_filetime"]
        require(all(type(x) is int and x>0 for x in (*pair,a["ui_tid"],a["hwnd"])) and
                pair not in actors and pair[1] not in births,"process was reused")
        actors.add(pair); births.add(pair[1])
        sizes.add((a["width"],a["height"],a["raw_branch"]))
        v=a["viewport_guard"]
        geometries=[tuple(v[p][k] for k in ("client_width","client_height","x","y"))
                    for p in ("pose0","pose1350","reset0")]
        require(len(set(geometries))==1 and all(type(x) is int and x>=0 for x in geometries[0]) and
                geometries[0][0]>=760 and geometries[0][1]>=540,"visual placement mismatch")
        placement.add(geometries[0])
        a0,a1,a2=[v[p]["centroid_x_milli"] for p in ("pose0","pose1350","reset0")]
        require(all(type(x) is int and x>=0 for x in (a0,a1,a2)) and abs(a1-a0)>=1800 and abs(a2-a0)<=650,
                "visual centroid mismatch")
        start,q0,q1,stop=[a[k] for k in ("play_post_qpc","quiet_begin_qpc","quiet_end_qpc","stop_post_qpc")]
        require(all(type(t) is int and t>0 for t in (start,q0,q1,stop)) and start<=q0<q1<=stop and
                q1-q0>=42*hz and (previous is None or previous<start),"invalid quiet launcher scope")
        previous=stop
        owner={**a,"expected_dip_branch":a["raw_branch"],
               "with_verified_exe_and_donor":True,"owned_single_play_without_seek_loop_reset":True}
        d=staging/folder
        plain(d,"directory")
        dt=d/"v2.csv"
        if mode=="off":
            require(not dt.exists() and not dt.is_symlink(),"detailed tape unexpectedly on")
        scope="common_tape"
        try:
            c=parse(read(d/"common.csv"),owner)
            scope="common_native_interval"
            require(c["identity"]==(a["pid"],a["ui_tid"],a["birth_filetime"]) and c["qpc_hz"]==hz and
                    q0<=c["window_qpc"][0]<c["window_qpc"][1]<=q1 and c["gaps"]==600,"bad native quiet interval")
            ex=c["rows"]
            seconds=(ex[-1]["present_qpc"]-ex[0]["present_qpc"])/hz
            scope="common_motion_rate"
            require(0<seconds<=42 and abs(c["actual_motion_progress_seconds"]-seconds)<=.05*seconds,
                    "observed motion falls outside five percent of same QPC window")
            b={"role":role,"mode":mode,"ordinary_gaps":600,"api_present_hz":c["success_present_hz"],
               "api_present_completion_p95_ms":c["p95_ms"],"actual_motion_seconds":c["actual_motion_progress_seconds"]}
            if mode=="on":
                scope="v2_same_native_interval"
                data=detailed(read(dt),owner,{"qualified":False},common=c)
                require(data["independent_stock_draw_joined"] is True,"unowned V2 phase source")
                scope="v2_wall_phases"
                b["v2_wall_phases"]=reduce(data)
            bins[i]=b
        except (ValueError,KeyError,TypeError,OSError,OverflowError) as exc:
            reason=redactions.get(str(exc),"guard")
            failures.append(f"arm{i:02d}_{scope}_{reason}")
    require(len(sizes)==len(placement)==1,"viewport or raw route changed")
    baseline={}; full_stable=True
    axes=("api_present_hz","api_present_completion_p95_ms")
    for j,role in ((1,"small"),(4,"deep")):
        a,b,c=[bins.get(x) for x in (j,j+1,j+2)]
        def middle(k):return (a[k]+c[k])/2
        if a is None or c is None or not all(middle(k)>0 and abs(a[k]-c[k])<=.03*middle(k) for k in axes):
            failures.append(role+"_stock_bookends")
            full_stable=False
            continue
        baseline[role]=[a,c]
        if b is None or not all(abs(b[k]-middle(k))<=.03*middle(k) for k in axes):
            failures.append(role+"_detail_stability")
            full_stable=False
    meta={"hosted_only":True,"actual_display_fps":None,"scheduler_wait_split":None,"reasons":failures}
    if full_stable and len(bins)==6:
        return {"status":"owned_stock_pacing_qpc_only_qualified",**meta,
                "arms":[bins[x] for x in range(1,7)]}
    if baseline:
        return {"status":"owned_stock_pacing_common_baseline_only",**meta,
                "common_off_baselines":baseline}
    return {"status":"owned_stock_pacing_not_qualified",**meta}

if __name__=="__main__":
    p=ArgumentParser();p.add_argument("--staging",type=Path,required=True)
    p.add_argument("--receipt",type=Path,required=True);p.add_argument("--output",type=Path,required=True)
    a=p.parse_args()
    try:
        plain(a.staging,"directory")
        require(a.receipt==a.staging/"receipt.json" and a.output.parent==a.staging, "scope")
        try:
            result=qualify(a.staging,json.loads(read(a.receipt,65536),object_pairs_hook=unique))
        except (ValueError,KeyError,TypeError,OSError,OverflowError):
            result={"status":"owned_stock_pacing_not_qualified","hosted_only":True,
                    "actual_display_fps":None,"scheduler_wait_split":None,
                    "reasons":["campaign_already_failed_strict_receipt"]}
        with a.output.open("x",encoding="ascii",newline="\n") as f: json.dump(result,f);f.write("\n")
    except (ValueError,KeyError,TypeError,OSError,OverflowError):
        print('{"status":"owned_stock_pacing_not_qualified"}')
        raise SystemExit(2)
