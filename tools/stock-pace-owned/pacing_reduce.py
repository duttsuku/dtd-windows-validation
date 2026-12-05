"""Held DTD pacing reducer. Windows ETW preparation remains outside this module.

Inputs are stock-loop QPC boundaries and exclusive scheduler spans per UI birth.
Present completion gaps are not display FPS, CPU time, or a timer internals trace.
Integer QPC throughout indexing; only convert to ms for result.
"""
from bisect import bisect_left
from collections import Counter, defaultdict
from math import ceil
from statistics import median

PHASES = frozenset(("scene", "catchup", "physics", "present"))
KINDS = PHASES | {"sleep"}
class Invalid(ValueError): pass

def require(x, why):
    if not x: raise Invalid(why)

def qpc(x):
    require(type(x) is int and 0 <= x < 1 << 63, "invalid QPC tick")
    return x

def interval(a, b):
    a,b=qpc(a),qpc(b)
    require(a <= b, "negative interval")
    return a,b

def exclusive(rows):
    rows.sort(key=lambda r: r[:3])
    require(all(a[1] <= b[0] for a,b in zip(rows,rows[1:])), "overlapping attribution")
    return rows

def reduce_window(sample, *, required_gaps=600, minimum_slow=30):
    """A single settled run, one exact root UI generation. No between-arm claims."""
    freq=sample["qpc_hz"]
    require(type(freq) is int and 1_000 <= freq <= 1_000_000_000, "QPC frequency")
    require(sample["sealed"] is True and sample["lost"] == 0 and sample["overflow"] == 0,
            "incomplete native tape")
    ident=sample["ui_birth_tid"]
    require(type(ident) is str and bool(ident), "missing UI generation")
    present=[qpc(t) for t in sample["ordinary_success_present_ends"]]
    require(len(present) >= required_gaps+1 and all(a < b for a,b in zip(present,present[1:])),
            "insufficient or nonmonotonic Present completion timestamps")
    ms=lambda x: 1000*x/freq
    per_gap=defaultdict(list)
    for x in sample["exclusive_spans"]:
        require(x["ui_birth_tid"]==ident and x["kind"] in KINDS, "unexpected phase origin")
        start,end=interval(x["start"],x["end"])
        require(start >= present[0] and end <= present[-1] and end > start, "span outside settled window")
        j=bisect_left(present,end)
        require(j>0 and start>=present[j-1], "cross-gap phase")
        per_gap[j].append((start,end,x["kind"],x))
    scheduler=sample["scheduler"]
    # All gates are facts sealed by separate native/runner/ETW adapters, not inferred
    # from the apparent timestamp ordering. This reducer cannot certify raw ETL.
    true_join=(scheduler.get("schema")=="dtd_pacing_sched_join_v1" and
              scheduler.get("qualified") is True and scheduler.get("lost")==0 and
              scheduler.get("lost_log_buffers")==0 and scheduler.get("lost_realtime_buffers")==0 and
              scheduler.get("same_runner_boot_trace_session") is True and
              scheduler.get("coverage_complete") is True and
              scheduler.get("generation_independently_verified") is True and
              scheduler.get("qpc_alignment_verified") is True and
              scheduler.get("qpc_hz")==freq and scheduler.get("ui_birth_tid")==ident and
              scheduler.get("begin",present[0]+1)<=present[0] and
              scheduler.get("end",present[-1]-1)>=present[-1])
    sleeps={}
    if true_join:
        event_ids=set()
        for x in scheduler["exact_sleep_joins"]:
            begin,end=interval(x["sleep_start"],x["sleep_end"])
            require((begin,end) not in sleeps, "ambiguous scheduler match")
            require(x["ui_birth_tid"]==ident and x.get("sole_chain_in_sleep") is True,
                    "wrong generation or ambiguous scheduler chain")
            edges=tuple(x[k] for k in ("switch_out_id","ready_id","switch_in_id"))
            require(all(type(k) is int and 0<k<1<<63 for k in edges) and
                    len(set(edges))==3 and event_ids.isdisjoint(edges), "reused scheduler edge")
            event_ids.update(edges)
            sleeps[begin,end]=x
    used=set(); rows=[]
    for j,(left,right) in enumerate(zip(present,present[1:]),1):
        out=Counter()
        for start,end,kind,x in exclusive(per_gap[j]):
            dur=end-start
            if kind!="sleep":
                out[kind]+=dur
                continue
            req=x["requested_ms"]
            require(type(req) is int and 0<=req<=1000, "invalid actual Sleep argument")
            out["observed_sleeps"]+=1
            if req>0: out["sleep_wall_excess"]+=max(0.0,dur-req*freq/1000)
            xj=sleeps.get((start,end))
            if xj is None:
                out["sleep_unsplit"]+=dur
                continue
            out_at,ready,in_at=(qpc(xj[k]) for k in ("switch_out","ready","switch_in"))
            require(start<=out_at<=ready<=in_at<=end, "out-of-order scheduler edges")
            used.add((start,end))
            if req>0 and (xj.get("old_thread_state")!="Waiting" or
                          xj.get("switch_out_reason") not in ("DelayExecution","WrDelayExecution")):
                out["sleep_unsplit"]+=dur
                continue
            want=req*freq/1000
            blocked=ready-out_at
            # Sleep(0) relinquishes a quantum; do not call any delay a timer's overshoot.
            excess=max(0.0,blocked-want) if req>0 else 0.0
            out["blocked_non_excess"]+=blocked-excess
            out["blocked_excess"]+=excess
            out["ready_delay"]+=in_at-ready
            out["sleep_call_edges"]+=out_at-start+end-in_at
        total=right-left
        out["unattributed"]=total-sum(v for k,v in out.items() if k not in ("sleep_wall_excess","observed_sleeps"))
        require(out["unattributed"]>=0,"exceeds measured interval")
        rows.append((total,out))
    require(not true_join or used==set(sleeps), "unconsumed exact scheduler join")
    xs=sorted(x for x,y in rows)
    tail=xs[ceil(.95*len(xs))-1]
    # p95 with ties may include >5%; never silently drop ties or invent noisy frames.
    slow=[y for x,y in rows if x>=tail]
    require(len(slow)>=minimum_slow, "insufficient late Present gaps")
    cols=set().union(*(y.keys() for y in slow))-{"observed_sleeps"}
    scheduler_cols={"blocked_excess","blocked_non_excess","ready_delay","sleep_call_edges"}
    cols |= scheduler_cols | {"scene","catchup","physics","present","sleep_unsplit"}
    # No scheduler evidence is never equivalent to a real 0 ms observation.
    n_slow_sleeps=sum(y["observed_sleeps"] for y in slow)
    complete_split=true_join and n_slow_sleeps>0 and all(y["sleep_unsplit"]==0 for y in slow)
    for k in ("sleep_unsplit", "sleep_wall_excess"): cols.add(k)
    return {"kind":"ordinary_successful_present_completion_gap_not_display_fps",
            "gaps":len(rows),"p95_ms":ms(tail),"slow_gaps":len(slow),
            "scheduler_join_qualified":true_join,
            "all_slow_sleep_split":complete_split,
            "scheduler_join_chains":len(used),"slow_observed_sleeps":n_slow_sleeps,
            "slow_median_ms":{k:(None if k in scheduler_cols and not complete_split else
                                ms(median(y[k] for y in slow))) for k in sorted(cols)},
            "slow_total_ms":{k:(None if k in scheduler_cols and not complete_split else
                               ms(sum(y[k] for y in slow))) for k in sorted(cols)}}
