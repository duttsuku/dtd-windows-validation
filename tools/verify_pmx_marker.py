import argparse
import base64
import hashlib
import json
import re
import sys
from pathlib import Path

FIELDS = frozenset("schema pid thread vertices mode process_one available requested observed".split())
MODES = ("default", "serial", "omp1")
INT_FIELDS = FIELDS - {"mode", "process_one"}
CASES = (("default",False), ("serial",False), ("omp1",False),
         ("default",True), ("default",False))

def pairs_to_object(pairs):
    out = {}
    for k, v in pairs:
        if k in out:
            raise ValueError("duplicate marker key: " + k)
        out[k] = v
    return out

def read_marker(raw, pid, mode, process_one):
    if type(raw) is not bytes or not (0 < len(raw) <= 1024):
        raise ValueError("marker empty, nonbytes, or oversize")
    if not re.fullmatch(rb"\{[^\r\n]*\}\r?\n", raw):
        raise ValueError("expected one complete JSON line")
    try:
        d = json.loads(raw.decode("ascii"), object_pairs_hook=pairs_to_object)
    except (UnicodeError, json.JSONDecodeError) as e:
        raise ValueError("invalid marker JSON") from e
    if type(d) is not dict or d.keys() != FIELDS:
        raise ValueError("marker schema keys")
    if any(type(d[k]) is not int for k in INT_FIELDS) or type(d["process_one"]) is not bool:
        raise ValueError("marker field type")
    if d["schema"] != 1 or d["vertices"] != 24576 or d["pid"] != pid or not 0 < d["pid"] <= 0xffffffff or not 0 < d["thread"] <= 0xffffffff:
        raise ValueError("schema/fixture/process identity mismatch")
    if type(d["mode"]) is not str or d["mode"] not in MODES or d["mode"] != mode or d["process_one"] is not process_one:
        raise ValueError("mode or process environment mismatch")
    a, q, n = (d[k] for k in ("available", "requested", "observed"))
    if mode == "serial":
        if process_one or (a,q,n) != (0,0,0):
            raise ValueError("serial called OpenMP or contradicts process control")
    elif not (1 <= n <= q <= a <= 0x7fffffff) or q > 4:
        raise ValueError("invalid OpenMP counters")
    elif mode == "omp1" and (process_one or q != 1 or n != 1):
        raise ValueError("local one-worker mode not observed")
    elif process_one and (a,q,n) != (1,1,1):
        raise ValueError("process-wide worker control not observed")
    return d

QUICK_CASES=(("default",False),("serial",False),("default",False))
def classify(records,cases=CASES):
    if len(records) != len(cases) or len({pid for _,pid in records}) != len(cases):
        raise ValueError("expected distinct process per assigned case")
    markers = [read_marker(raw,pid,*e) for (raw,pid),e in zip(records,cases)]
    a,z = markers[0],markers[-1]
    matched = a["observed"]>1 and all(a[k]==z[k] for k in ("available","requested","observed"))
    return {"result": "discriminating" if matched else "nondiscriminating", "markers": markers}

def verified_record(raw,pid,mode,process_one):
    marker=read_marker(raw,pid,mode,process_one)
    return {"marker":marker, "sha256":hashlib.sha256(raw).hexdigest(),
            "raw_b64":base64.b64encode(raw).decode("ascii")}

def verify_suite_manifest(raw,cases=CASES):
    if type(raw) is not bytes or not 0<len(raw)<=16384:
        raise ValueError("invalid suite manifest size")
    rows=json.loads(raw.decode("utf-8"),object_pairs_hook=pairs_to_object)
    if type(rows) is not list or len(rows)!=len(cases):
        raise ValueError("ordered case records required")
    expected={"case","pid","thread","birth","sha256","raw_b64"}
    samples=[]
    for i,row in enumerate(rows,1):
        if type(row) is not dict or set(row)!=expected:
            raise ValueError("unexpected suite case fields")
        if any(type(row[k]) is not int for k in ("case","pid","thread","birth")) or row["case"]!=i or row["birth"]<=0:
            raise ValueError("invalid case identity")
        if type(row["raw_b64"]) is not str or type(row["sha256"]) is not str:
            raise ValueError("invalid case evidence types")
        try: payload=base64.b64decode(row["raw_b64"],validate=True)
        except Exception as exc: raise ValueError("invalid marker encoding") from exc
        if hashlib.sha256(payload).hexdigest()!=row["sha256"]:
            raise ValueError("marker digest mismatch")
        samples.append((payload,row["pid"]))
    result=classify(samples,cases)
    if any(row["thread"]!=marker["thread"] for row,marker in zip(rows,result["markers"])):
        raise ValueError("marker/UI thread identity mismatch")
    return result

def main():
    if len(sys.argv)==3 and sys.argv[1] in ("--suite","--aba"):
        try:
            with Path(sys.argv[2]).open("rb") as f: result=verify_suite_manifest(f.read(16385),QUICK_CASES if sys.argv[1]=="--aba" else CASES)
        except (OSError,ValueError) as exc:
            sys.exit("PMX suite invalid: "+str(exc))
        print(json.dumps(result,separators=(",",":")))
        return
    p=argparse.ArgumentParser()
    p.add_argument("file", type=Path)
    p.add_argument("pid", type=int)
    p.add_argument("mode", choices=MODES)
    p.add_argument("process_one", choices=("false","true"))
    args=p.parse_args()
    try:
        with args.file.open("rb") as f:
            result=verified_record(f.read(1025),args.pid,args.mode,args.process_one=="true")
    except (OSError,ValueError) as exc:
        p.exit(2, f"PMX marker invalid: {exc}\n")
    print(json.dumps(result, separators=(",",":")))

if __name__ == "__main__":
    main()
