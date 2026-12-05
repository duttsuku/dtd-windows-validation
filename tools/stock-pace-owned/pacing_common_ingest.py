"""Parse held common native stock draw witness; the launcher supplies independent facts."""
from csv import reader
from io import StringIO
from pacing_ingest import integers, finite_f32
from pacing_reduce import require, interval
from statistics import median
from math import ceil

COLS="begin_qpc,end_qpc,present_qpc,hwnd,device_token,model_token,flags,cap_bits,cursor_bits,root_x_bits,vertices,triangles,index_width,dip_attempts,dip_ok,branch_mask,present_attempts,present_hr,width,height".split(",")
SHAPE={"small":(64,98),"deep":(16384,32258)}

def parse_common(raw, owner, *, warm_count=90, warm_seconds=2, measure_count=601):
    require(type(raw) is str and 0<len(raw)<8_000_000 and raw.endswith("\n"),"unsealed common witness")
    it=iter(reader(StringIO(raw),strict=True))
    h=next(it,None)
    require(h and len(h)==9 and h[0]=="DTD_PACING_COMMON_V1","common schema")
    pid,tid,birth,freq,n,cap,overflow,clock_error=integers(h[1:])
    require(0<n<=cap==8192 and overflow==clock_error==0 and 1_000<=freq<=1_000_000_000,
            "common clock or row bound")
    require((pid,tid,birth)==(owner["pid"],owner["ui_tid"],owner["birth_filetime"]) and
            min(pid,tid,birth)>0 and owner["normal_exit"] is True and
            owner["with_verified_exe_and_donor"] is True and
            owner["owned_single_play_without_seek_loop_reset"] is True,
            "common process identity")
    require(owner["role"] in SHAPE and owner["expected_dip_branch"] in (1,2) and
            owner["hwnd"]>0 and owner["width"]>0 and owner["height"]>0,
            "missing independent native display scope")
    require(next(it,None)==COLS,"wrong common native columns")
    rows=[]
    for row in it:
        require(len(row)==len(COLS) and len(rows)<n,"malformed common row")
        r=dict(zip(COLS,integers(row)))
        interval(r["begin_qpc"],r["end_qpc"])
        require(r["begin_qpc"]<r["end_qpc"] and 0<=r["flags"]<=63,"invalid common span")
        rows.append(r)
    require(len(rows)==n,"common file truncated")
    rows.sort(key=lambda r:r["begin_qpc"])
    starts=[r for r in rows if r["flags"] & 1]
    require(starts,"no owned playback")
    play_start=starts[0]["begin_qpc"]

    def qualifies(r):
        return (r["flags"]==1 and r["hwnd"]==owner["hwnd"] and
                r["device_token"]>0 and r["model_token"]>0 and
                r["cap_bits"]==0x42700000 and
                (r["vertices"],r["triangles"])==SHAPE[owner["role"]] and r["index_width"]==4 and
                r["dip_attempts"]==r["dip_ok"]==r["present_attempts"]==1 and r["present_hr"]==0 and
                r["branch_mask"]==owner["expected_dip_branch"] and
                (r["width"],r["height"])==(owner["width"],owner["height"]) and
                r["begin_qpc"]<=r["present_qpc"]<=r["end_qpc"])

    trim=None; good=0
    for j,r in enumerate(rows):
        if qualifies(r):
            if good>=warm_count and r["begin_qpc"]>=play_start+warm_seconds*freq:
                trim=j
                break
            good+=1
    require(trim is not None and len(rows)>=trim+measure_count,"not enough settled common rows")
    chosen=rows[trim:trim+measure_count]
    require(all(qualifies(r) for r in chosen),"failed/missing/paint/reset frame inside chosen window")
    begin=chosen[0]["begin_qpc"]; end=chosen[-1]["end_qpc"]
    require(all(a["end_qpc"]<=b["begin_qpc"] for a,b in zip(chosen,chosen[1:])),
            "overlap or nested frame inside chosen common interval")
    require(not any(r["begin_qpc"]<end and r["end_qpc"]>begin
                    for j,r in enumerate(rows) if j<trim or j>=trim+measure_count),
            "earlier or later row overlaps chosen interval")
    require(len({(r["model_token"],r["device_token"]) for r in chosen})==1,"scope generation changed")
    epochs=[r["present_qpc"] for r in chosen]
    cursors=[finite_f32(r["cursor_bits"]) for r in chosen]
    roots=[finite_f32(r["root_x_bits"]) for r in chosen]
    require(all(a<b for a,b in zip(epochs,epochs[1:])) and
            all(0<=a<=b for a,b in zip(cursors,cursors[1:])) and cursors[-1]>cursors[0],
            "not actual monotonically progressing playback")
    # The held authored VMD has keys in 0..60 seconds with x=seconds/30.
    # This is a loose consistency check paired with the independent asset pin;
    # it is not a claim about interpolation on arbitrary VMD channels.
    require(cursors[-1]<60 and roots[-1]>roots[0] and
            all(abs(x-c/30)<=.05 for x,c in zip(roots,cursors)) and
            all(a<=b+1e-4 for a,b in zip(roots,roots[1:])), "wrong held Root motion")
    gaps=[(b-a)*1000/freq for a,b in zip(epochs,epochs[1:])]
    require(len(gaps)>0,"missing common Present completion gaps")
    return {"identity":(pid,tid,birth),"qpc_hz":freq,"window_qpc":(begin,end),
            "rows":chosen,"gaps":len(gaps),"p95_ms":sorted(gaps)[ceil(.95*len(gaps))-1],
            "median_ms":median(gaps),"success_present_hz":len(gaps)*freq/(epochs[-1]-epochs[0]),
            "actual_motion_progress_seconds":cursors[-1]-cursors[0],
            "observed_display_fps":None}
