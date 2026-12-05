"""Find Windows thread generations that recur in Ray-off play / stop / play."""
import argparse
import json
import math
from pathlib import Path

PHASES = ("ray-off-play-a", "ray-off-stopped", "ray-off-play-b")


def assess(phases, hot=.1, min_coverage=.80):
    if not (0 < hot <= 1 and 0 < min_coverage <= 1) or len(phases) != len(PHASES):
        raise ValueError("expected three windows and valid thresholds")
    prior_end, identity = 0, None
    active, observed = [], []
    for w, phase in zip(phases, PHASES):
        if w["format"] != 1 or w["label"] != phase:
            raise ValueError("invalid format or phase order")
        current = tuple(w[k] for k in ("pid", "process_created_100ns", "frequency", "window_tid"))
        if any(type(x) is not int or x <= 0 for x in current) or identity not in (None, current):
            raise ValueError("process identity, QPC frequency, or window thread changed")
        identity = current
        if not (prior_end < w["outer_begin"] <= w["inner_begin"] < w["inner_end"] <= w["outer_end"]):
            raise ValueError("overlapping or invalid phase window")
        prior_end = w["outer_end"]
        if w["inner_end"]-w["inner_begin"] < 6*identity[2]:
            raise ValueError("capture window too short")
        cpu = w["process_cpu"]
        if not math.isfinite(cpu) or cpu <= 0:
            raise ValueError("invalid process CPU")
        threads = {}
        tids = set()
        for t in w["threads"]:
            tid, created = t["Tid"], t["Created100ns"]
            values = (t["User"], t["Kernel"], t["Total"])
            if (type(tid) is not int or tid <= 0 or tid in tids or type(created) is not int
                or created < identity[1] or any(not math.isfinite(x) or x < 0 for x in values)
                or not math.isclose(values[0] + values[1], values[2], abs_tol=.002)):
                raise ValueError("invalid or duplicate thread generation")
            tids.add(tid)
            threads[tid, created] = t["Total"]
        window_gen = [key for key in threads if key[0] == w["window_tid"]]
        active.append({key for key, n in threads.items() if key[0] != w["window_tid"] and n >= hot})
        observed.append((threads, cpu, sum(threads.values())/cpu, window_gen))
    common = set.intersection(*active)
    band = [sum(table[k] for k in common)/cpu for table, cpu, _, _ in observed]
    quality = all(min_coverage <= frac <= 1.10 and len(win) == 1 for _,_,frac,win in observed)
    quality = quality and len({key for _,_,_,win in observed for key in win}) == 1
    dominant = bool(common and quality and all(x >= min_coverage for x in band))
    return {
        "status": "dominant_thread_generations" if dominant else "inconclusive",
        "process_pid": identity[0], "persistent_generations": [dict(tid=k[0], created_100ns=k[1]) for k in sorted(common)],
        "window_counters_valid": quality,
        "phases": [dict(label=phase, process_cpu=cpu, all_thread_coverage=round(frac, 3),
                        persistent_share=round(share, 3), active_other_threads=len(tids))
                   for phase, (_, cpu, frac, _), share, tids in zip(PHASES, observed, band, active)],
        "qualification": "CPU counter identity only; attribute executed code with loss-checked sampled stacks",
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("windows", nargs=3, type=Path)
    a = p.parse_args()
    print(json.dumps(assess([json.loads(f.read_text(encoding="utf-8-sig")) for f in a.windows]), indent=2))
