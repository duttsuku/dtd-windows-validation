"""Offline diagnostics only. Consume a child-owned tape and independent QPC phase manifest."""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
import math
from pathlib import Path
import re

HEADER = re.compile(r"DTD_PIPELINE_V1,(\d+),(\d+),(\d+)")
EVENT = re.compile(r"(\d+),([a-z_]+),(\d+),(\d+),(-|0x[0-9a-f]{8})")
FOOTER = re.compile(r"end,(\d+),(\d+),(\d+),(\d+),(\d+)")
STAGES = {"driver_attempt", "draw_models", "main_lock", "edge_lock", "main_unlock", "edge_unlock", "present"}
RESULT_STAGES = STAGES - {"driver_attempt", "draw_models"}
PHASE_NAMES = {"play-a","stop","play-b","stopped","play","warm","replay","empty","ray-off-play-a","ray-off-stopped","ray-off-play-b"}


def need(ok, reason):
    if not ok:
        raise ValueError(reason)


def whole(value):
    return type(value) is int and value >= 0


def no_duplicates(entries):
    out = {}
    for key, value in entries:
        need(key not in out, "duplicate_manifest_key")
        out[key] = value
    return out


def intervals(values, hz):
    ordered = sorted(values)
    result = {"samples": len(ordered)}
    for quantile, minimum in ((50, 1), (95, 20), (99, 100)):
        if len(ordered) >= minimum:
            result[f"p{quantile}_ms"] = ordered[math.ceil(len(ordered) * quantile / 100)-1] * 1000 / hz
    return result


def replay(raw, manifest):
    need(type(manifest.get("child_exit_ok")) is bool, "child_exit_not_verified")
    if not manifest["child_exit_ok"]:
        return {"status": "unavailable_child_failed"}
    need(sha256(raw).hexdigest() == manifest["sealed_tape_sha256"], "tape_digest_mismatch")
    need(raw.endswith(b"\n"), "truncated_tape")
    lines = raw.decode("ascii").splitlines()
    need(2 <= len(lines) <= 65_538, "invalid_tape_size")
    header, footer = HEADER.fullmatch(lines[0]), FOOTER.fullmatch(lines[-1])
    need(header is not None and footer is not None, "missing_header_or_footer")
    pid, tid, hz = map(int, header.groups())
    for key, expected in (("pid", pid), ("ui_tid", tid), ("qpc_frequency", hz)):
        need(whole(manifest[key]) and manifest[key] == expected and expected > 0, "identity_or_clock_mismatch")
    used, entered, ended, lost, foreign = map(int, footer.groups())
    need(lost == 0 and foreign == 0 and used == len(lines)-2 and entered == ended, "incomplete_tape")
    phases = manifest["stable_windows"]
    need(isinstance(phases, list) and 0 < len(phases) <= len(PHASE_NAMES), "invalid_windows")
    labels = set()
    phase_end = -1
    for p in phases:
        name, a, b = p["name"], p["begin_qpc"], p["end_qpc"]
        need(name in PHASE_NAMES and name not in labels, "invalid_phase_name")
        need(whole(a) and whole(b) and phase_end <= a < b, "out_of_order_windows")
        phase_end = b
        labels.add(name)

    frames, stages = [], []
    previous = -1
    for line in lines[1:-1]:
        event = EVENT.fullmatch(line)
        need(event is not None, "malformed_row")
        seq, a, b = map(int, (event[1], event[3], event[4]))
        stage, hr = event[2], event[5]
        need(stage in STAGES and ((hr != "-") == (stage in RESULT_STAGES)), "invalid_stage_or_result")
        need(seq == len(frames)+1 and a <= b, "sequence_or_clock_order")
        if stage != "driver_attempt":
            need(not stages or stages[-1][2] <= a, "overlapping_stage_spans")
            stages.append((stage, a, b, hr))
            continue
        need(previous <= a and all(a <= q0 <= q1 <= b for _, q0, q1, _ in stages), "stage_outside_attempt")
        need(sum(name == "present" for name, *_ in stages) <= 1, "duplicate_present")
        frames.append((a, b, stages))
        stages = []
        previous = b
    need(not stages and len(frames) == entered, "partially_emitted_attempt")
    reports = {}
    for p in phases:
        name, start, end = p["name"], p["begin_qpc"], p["end_qpc"]
        selected = [(a, b, stage) for a, b, stage in frames if start <= a < end and b <= end]
        fringe = sum(a < end and b > start and not (start <= a < end and b <= end) for a,b,_ in frames)
        seconds = (end-start)/hz
        if not selected:
            reports[name] = {"status":"unavailable_no_observed_complete_attempt", "fringe_attempts":fringe}
            continue
        durations = defaultdict(list)
        status = defaultdict(Counter)
        ok_ticks, skipped = [], 0
        for _, _, row in selected:
            skipped += not any(label == "present" for label, *_ in row)
            for label, a, b, hr in row:
                durations[label].append(b-a)
                if hr != "-":
                    status[label][hr] += 1
                if label == "present" and hr == "0x00000000":
                    ok_ticks.append(a)
        reports[name] = {
            "status":"ok", "window_seconds": seconds,
            "complete_attempts":len(selected), "fringe_attempts":fringe,
            "present_api_attempts":len(durations["present"]),
            "present_api_skipped_attempts":skipped,
            "present_api_d3d_ok_per_s":len(ok_ticks)/seconds,
            "present_api_d3d_ok_start_intervals":intervals([b-a for a,b in zip(ok_ticks,ok_ticks[1:])],hz),
            "stage_wall_spans": {key: intervals(samples,hz) for key,samples in durations.items() if samples},
            "stage_hresult_counts": {key:dict(values) for key,values in status.items()},
        }
    return {"status": "ok", "qualification": "app wall spans and exact Present API HRESULT; external display unavailable",
            "phases":reports}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("native_tape", type=Path)
    p.add_argument("trusted_window_manifest", type=Path)
    args=p.parse_args()
    try:
        manifest=json.loads(args.trusted_window_manifest.read_text(encoding="utf-8"), object_pairs_hook=no_duplicates)
        raw=args.native_tape.read_bytes() if manifest.get("child_exit_ok") is True else b""
        print(json.dumps(replay(raw,manifest), indent=2, allow_nan=False))
    except (OSError, ValueError, TypeError, KeyError, AttributeError, OverflowError):
        p.exit(2,"pipeline capture rejected; no measurements exported\n")


if __name__ == "__main__":
    main()
