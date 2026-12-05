"""Fail-closed owned draw A/B/A: native branch tape, Present, adapter, process and thread CPU."""
from collections import Counter
from hashlib import sha256
import argparse
import json
import math
from pathlib import Path
import re
from adapter_replay import replay as adapter_replay
from pipeline_replay import replay as pipeline_replay
from merge_direct_thread_cpu import merge as merge_threads

HEADER=re.compile(r"DTD_MAIN_DRAW_GATE_V1,(\d+),(\d+),(\d+),(submit|omit)")
ROW=re.compile(r"(\d+),(\d+),(\d+),(\d+),(\d+),(-|[0-9a-f]{8}),(\d+)")
FOOTER=re.compile(r"end,(\d+),(\d+),(\d+),(\d+)")
LABELS=("ray-off-play-a","ray-off-stopped","ray-off-play-b")


class OwnedGateReason(ValueError):
    pass


def need(ok, message):
    if not ok:
        raise OwnedGateReason(message)


def gate_replay(raw, match, phases, mode):
    need(raw.endswith(b"\n"),"truncated draw tape")
    lines=raw.decode("ascii").splitlines()
    need(3<=len(lines)<=8194,"draw tape empty or overflow")
    h,f=HEADER.fullmatch(lines[0]),FOOTER.fullmatch(lines[-1])
    need(h is not None and f is not None,"draw tape missing header or footer")
    need(tuple(map(int,h.groups()[:3]))==match and h[4]==mode,"bad draw tape identity or requested mode")
    used,lost,other,armed=map(int,f.groups())
    need(used==len(lines)-2 and (lost,other,armed)==(0,0,1),"draw tape lost, foreign or unarmed")
    rows=[]; prev=-1
    for i,line in enumerate(lines[1:-1],1):
        r=ROW.fullmatch(line)
        need(r is not None,"malformed draw row")
        seq,a,b,route,status=map(int,r.groups()[:5])
        need(seq==i and prev<=a<=b,"bad draw sequence/QPC")
        need(route in (1,2,3) and status in (1,2),"not direct draw path")
        need((status==1 and r[6]=="00000000" and mode=="submit") or
             (status==2 and r[6]=="-" and mode=="omit"),"draw treatment did not match intent")
        rows.append((a,b,route,int(r[7])))
        prev=b
    need(len({r[2] for r in rows})==1,"draw route changed inside process")
    out={}
    for p in phases:
        a,b=p["inner_begin"],p["inner_end"]
        matching=[r for r in rows if a<=r[0]<b and r[1]<=b]
        need(len(matching)>=10,"missing native draw observations")
        need(matching[0][0]-a <= 2*match[2] and b-matching[-1][1] <= 2*match[2],"incomplete draw measurement coverage")
        cursors=[r[3] for r in matching]
        if p["label"]=="ray-off-stopped":
            need(max(cursors)-min(cursors)<=20_000,"stopped internal playback cursor moved")
        else:
            need(cursors[-1]-cursors[0]>=250_000 and all(x<=y for x,y in zip(cursors,cursors[1:])),
                 "playing internal playback cursor did not advance monotonically")
        out[p["label"]]={"direct_route":matching[0][2],"observed_draw_decisions":len(matching),
                          "direct_draw_submitted":len(matching) if mode=="submit" else 0,
                          "target_draw_omitted":len(matching) if mode=="omit" else 0,
                          "cursor_range_s":(max(cursors)-min(cursors))/1_000_000}
    return out


def case(directory, want_mode):
    path=Path(directory)
    seal=json.loads((path/"seal.json").read_bytes().decode("utf-8-sig"))
    need(seal.get("child_exit_ok") is True and seal.get("mode")==want_mode,"bad child seal")
    data={}
    for name in ("window.json","draw-gate.csv","pipeline.csv","adapter.csv"):
        raw=(path/name).read_bytes()
        need(0<len(raw)<=5_000_000 and sha256(raw).hexdigest()==seal["sealed"][name],"bad tape seal")
        data[name]=raw
    phases=json.loads(data["window.json"].decode("utf-8-sig"))["residual_windows"]
    need(tuple(p["label"] for p in phases)==LABELS,"not stopped ABA phase shape")
    stop=phases[1]; match=(stop["pid"],stop["window_tid"],stop["frequency"]); start=stop["process_created_100ns"]
    previous=-1
    for p in phases:
        a,b=p["inner_begin"],p["inner_end"]
        need((p["pid"],p["window_tid"],p["frequency"])==match and p["process_created_100ns"]==start
             and p["draw_gate_observation"] is True and p["observed_model_movement_px"] is None
             and previous<=a<b and 6*match[2]<=b-a<=30*match[2],"phase identity/clock mismatch")
        previous=b
    manifest=dict(zip(("pid","ui_tid","qpc_frequency"),match),child_exit_ok=True)
    draw=gate_replay(data["draw-gate.csv"],match,phases,want_mode)
    adapter=adapter_replay(data["adapter.csv"],dict(manifest,sealed_tape_sha256=seal["sealed"]["adapter.csv"]))
    need(adapter["status"]=="ok","no native device provenance")
    adapter_rows=data["adapter.csv"].decode("ascii").splitlines()[1:-1]
    for row in adapter_rows:
        where,a,b,*_=row.split(",")
        need(where in ("ready","reset_ok"),"unexpected adapter hook point")
        need(where!="reset_ok" or int(b)<phases[0]["inner_begin"] or int(a)>=phases[-1]["inner_end"],
             "device reset during measurement")
    private_device_guid=adapter_rows[0].split(",")[-1]
    p= pipeline_replay(data["pipeline.csv"],dict(manifest,sealed_tape_sha256=seal["sealed"]["pipeline.csv"],
                       stable_windows=[dict(name=w["label"],begin_qpc=w["inner_begin"],end_qpc=w["inner_end"]) for w in phases]))
    need(p["status"]=="ok" and all(p["phases"][ph]["status"]=="ok" and
        p["phases"][ph]["present_api_d3d_ok_per_s"]>0 and
        p["phases"][ph]["stage_hresult_counts"]["present"].get("0x00000000",0)>=10 for ph in LABELS),
        "no stable independent Present coverage")
    t=merge_threads(stop["native_thread_start"],stop["native_thread_end"],stop)
    need(t["status"]=="ok" and t["accounted_fraction"]>=.8 and math.isfinite(t["process_logical_cores"]),
         "insufficient stopped native thread coverage")
    # Never expose raw thread IDs/start addresses. Module counts below cover
    # only the top matched rows, not all threads or actual execution stacks.
    by_start=Counter()
    allow={"vcomp140.dll","d3d10warp.dll","d3d9.dll","d3d9on12.dll",
           "ntdll.dll","kernelbase.dll","ucrtbase.dll","unknown"}
    def safe_module(module):
        name=(module or "unknown").lower()
        return name if name in allow else "other"
    for x in t["top_ordered_matched_threads"]:
        by_start[safe_module(x["start_module"])] += x["total_100ns"]
    data_public={"draw_gate_mode":want_mode,"phases":draw,"adapter_startup":adapter["samples"][0],
       "pipeline_wall_spans_and_present_api":p["phases"],
       "stopped_native_cpu":{"process_logical_cores":t["process_logical_cores"],
           "matched_thread_cpu_coverage":t["accounted_fraction"],"matched_threads":t["matched_threads"],
           "top_matched_thread_cpu_100ns_by_start_module":dict(by_start)}}
    return data_public,(match[0],start),private_device_guid


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("owned_run_root",type=Path)
    a=parser.parse_args()
    try:
        results=[]
        reasons=[]
        for i,mode in enumerate(("submit","omit","submit"),1):
            try:
                results.append(case(a.owned_run_root/f"case-{i}",mode))
                reasons.append("qualified")
            except OwnedGateReason as e:
                reasons.append(str(e))
            except (OSError,KeyError,TypeError,ValueError,OverflowError,AttributeError):
                reasons.append("dependent namespace rejected")
        if len(results)!=3:
            print("DTD_OWNED_DRAW_GATE "+json.dumps({"status":"unqualified","case_gate":reasons},separators=(",",":")))
            return
        rows, generations, guids=zip(*results)
        need(len(set(generations))==3 and len(set(guids))==1,"process reuse or adapter changed")
        need(all(row["adapter_startup"]==rows[0]["adapter_startup"] for row in rows),"adapter context changed")
        need(len({p["direct_route"] for r in rows for p in r["phases"].values()})==1,"draw route mismatched across cases")
        print(json.dumps({"qualification":"owned fixed-color draw suppression, not rendering parity, actual display or production improvement. Start module is not execution attribution.","cases":rows},indent=2,allow_nan=False))
    except OwnedGateReason as e:
        print("DTD_OWNED_DRAW_GATE "+json.dumps({"status":"unqualified_combined","reason":str(e)},separators=(",",":")))
    except (OSError,KeyError,TypeError,ValueError,OverflowError,AttributeError) as exc:
        # Do not expose runner-local input paths or raw tape/IDs from exceptions.
        parser.exit(2,"owned render-submission comparison rejected; no aggregate exported.\n")
if __name__=="__main__": main()
