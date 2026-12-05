"""Synthetic calibration only: emit counters, never raw text or command paths."""
import json,re,sys
from pathlib import Path
from coarse_xperf_profile import clock
token=sys.argv[1]
hz,start,stop=map(int,sys.argv[2:5])
bounds=tuple(map(int,sys.argv[7:]))
marks=list(zip(bounds[::2],bounds[1::2]))
out={"status":"synthetic_xperf_calibration","long_launches":sum((b-a)*4>hz for a,b in marks),"zero_loss":True}
rx=re.compile(r"dtd-"+re.escape(token)+r"-([1-4])(?![0-9])")
typed=re.compile(r"^\s*[^,]+,\s*([0-9]{1,20}(?:\.[0-9]{1,8})?)\s*,.*[ ,"+chr(34)+"]")
for role,name in zip(("dumper","marks_action"),sys.argv[5:7]):
    p=Path(name)
    if not p.is_file() or not 0<p.stat().st_size<=100*1024*1024:
        out[role]={"status":"no_readable_export"};continue
    raw=set(); ts=set()
    with p.open(encoding="utf-8-sig",errors="replace") as f:
        for ln in f:
            ids=rx.findall(ln)
            raw.update(ids)
            if ids and typed.match(ln):ts.update(ids)
    with p.open(encoding="utf-8-sig",errors="replace") as f:
        try:
            clock(f,token,marks,start,stop,hz)
            ok=True
        except ValueError:
            ok=False
    out[role]={"ids_present":len(raw),"numeric_column_ids":len(ts),"existing_parser_accepts":ok}
print(json.dumps(out,separators=(",",":")))
