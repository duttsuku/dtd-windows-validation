"""Translate verified QPC windows into conservative xperf -range bounds."""
import argparse
import json
from fractions import Fraction
from math import ceil, floor
from pathlib import Path
import re

UNITS = {"us": 1_000_000, "ms": 1_000, "ns": 1_000_000_000}
TOKEN = re.compile(r"dtd-[0-9a-f]{32}-[1-9][0-9]*", re.ASCII)


def calibrate(payload):
    hz, anchors, windows = (payload[k] for k in ("frequency", "anchors", "windows"))
    if type(hz) is not int or not 1_000 <= hz <= 1_000_000_000:
        raise ValueError("invalid QPC rate")
    if len(anchors) < 4 or not windows:
        raise ValueError("not enough markers and windows")
    items, tokens, last_after, prefix = [], set(), 0, None
    for a in anchors:
        token, before, after = a["token"], a["qpc_before"], a["qpc_after"]
        if not isinstance(token, str) or not TOKEN.fullmatch(token) or token in tokens:
            raise ValueError("invalid or duplicate marker token")
        capture = token.rsplit("-", 1)[0]
        if prefix not in (None, capture):
            raise ValueError("multiple capture IDs")
        prefix = capture
        tokens.add(token)
        if not (type(before) is type(after) is int and last_after < before < after):
            raise ValueError("invalid marker bracket")
        if after-before > hz//4:
            raise ValueError("marker bracket exceeds 250 ms")
        stamp = a["trace_stamp"]
        if not isinstance(stamp, (str, int)) or not re.fullmatch(r"[0-9]+(?:\.[0-9]{1,9})?", str(stamp)):
            raise ValueError("invalid ETW stamp")
        ts = Fraction(stamp)
        if items and ts <= items[-1][0]:
            raise ValueError("trace stamps must be increasing")
        items.append((ts, before, after))
        last_after = after
    if items[-1][1]-items[0][2] < hz*6:
        raise ValueError("marker calibration spans less than six seconds")
    candidates = []
    for unit, rate in UNITS.items():
        scale = Fraction(hz, rate)
        # One exported unit of rounding/truncation is allowed in each direction.
        lo = max(q0 - (stamp+1)*scale for stamp,q0,_ in items)
        hi = min(q1 - (stamp-1)*scale for stamp,_,q1 in items)
        if items[-1][0] <= rate*600 and lo <= hi and hi-lo <= Fraction(hz, 10):
            candidates.append((unit,lo,hi))
    if len(candidates) != 1:
        raise ValueError("trace units or origin not uniquely calibrated")
    unit, lo, hi = candidates[0]
    output, labels = [], set()
    prior_end = 0
    qpc_per_us = Fraction(hz, 1_000_000)
    for w in windows:
        if w["frequency"] != hz:
            raise ValueError("phase used a different QPC frequency")
        label, start, end = w["label"], w["inner_begin"], w["inner_end"]
        if not isinstance(label,str) or not re.fullmatch("[a-z0-9-]+",label) or label in labels:
            raise ValueError("invalid or duplicate phase label")
        labels.add(label)
        if not (type(start) is type(end) is int and prior_end < start < end and end-start >= hz*6
                and items[0][2] <= start < end <= items[-1][1]):
            raise ValueError("window outside calibrated interval or out of order")
        prior_end = end
        first = ceil((start-lo)/qpc_per_us)
        last = floor((end-hi)/qpc_per_us)
        if not 0 <= first < last:
            raise ValueError("no conservative trace range")
        output.append(dict(label=label, range_start_us=first, range_end_us=last))
    return dict(capture=prefix, exported_stamp_unit=unit, clock_margin_us=ceil((hi-lo)/qpc_per_us),
                windows=output)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("input", type=Path)
    a = p.parse_args()
    print(json.dumps(calibrate(json.loads(a.input.read_text(encoding="utf-8-sig"))), indent=2))
