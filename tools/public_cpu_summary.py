"""De-identify CPU A/B/A results; no raw paths, thread IDs, or timing counters."""
import argparse
import json
import math
from pathlib import Path


def summarize(windows, assessed):
    phases = assessed["phases"]
    if len(windows) != 3 or len(phases) != 3:
        raise ValueError("expected one complete A/B/A")
    out = []
    for w, a in zip(windows, phases):
        seconds = (w["outer_end"] - w["outer_begin"]) / w["frequency"]
        cpu = w["process_cpu"]
        if a["label"] != w["label"] or not (6 <= seconds <= 30) or not math.isfinite(cpu) or cpu < 0:
            raise ValueError("malformed measurement")
        ui = sum(t["Total"] for t in w["threads"] if t["Tid"] == w["window_tid"])
        out.append({
            "phase": w["label"],
            "logical_cpu_equivalent": round(cpu / seconds, 3),
            "ui_cpu_share": round(ui / cpu, 3) if cpu > 0 else None,
            "thread_coverage": a["all_thread_coverage"],
            "persistent_other_share": a["persistent_share"],
        })
    return {
        "mode": "normal, no MME",
        "attribution": assessed["status"],
        "window_counters_valid": assessed["window_counters_valid"],
        "persistent_other_count": len(assessed["persistent_generations"]),
        "phases": out,
        "qualification": "hosted Windows VM process counters, not execution-stack attribution or physical-GPU throughput",
    }


def main():
    import importlib
    assess = importlib.import_module("assess-thread-identity-aba").assess
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("windows", nargs=3, type=Path)
    a = p.parse_args()
    windows = [json.loads(f.read_text(encoding="utf-8-sig")) for f in a.windows]
    print(json.dumps(summarize(windows, assess(windows)), indent=2))


if __name__ == "__main__":
    main()
