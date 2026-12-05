"""Sanitize the native DTD_ADAPTER_V1 tape; backend attribution is not attempted."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re

HEADER = re.compile(r"DTD_ADAPTER_V1,(\d+),(\d+),(\d+)")
FOOTER = re.compile(r"end,(\d+),(\d+),(\d+)")
HEX8 = r"([0-9a-f]{8})"
GUID = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
POINTS = ("ready", "first_ok_present", "reset_ok")
ROW = re.compile(r"(ready|first_ok_present|reset_ok),(-?\d+),(-?\d+),"
    + ",".join([HEX8]*3 + [r"(\d+)",r"(\d+)",HEX8,r"(-?\d+)",HEX8,HEX8,r"([0-9a-f]{3})",GUID]))
KNOWN = ("d3d9","d3d9on12","d3d10warp","d3dref9","d3d12","d3d12core","nvldumdx","nvd3dumx",
         "atidxx64","atiumd64","igdumdim64","igd9dxva64")
TYPE = {1:"HAL",2:"REF",3:"SW",4:"NULLREF"}


def need(predicate, reason):
    if not predicate:
        raise ValueError(reason)


def unique_json(pairs):
    out={}
    for k,v in pairs:
        need(k not in out,"duplicate_manifest_key")
        out[k]=v
    return out


def replay(raw, m):
    need(type(m.get("child_exit_ok")) is bool, "unverified child")
    if not m["child_exit_ok"]:
        return {"status":"unavailable_child_failed"}
    need(sha256(raw).hexdigest()==m["sealed_tape_sha256"] and raw.endswith(b"\n"),"digest or truncation")
    lines=raw.decode("ascii").splitlines()
    need(3 <= len(lines) <= 14,"invalid size")
    head,tail=HEADER.fullmatch(lines[0]),FOOTER.fullmatch(lines[-1])
    need(head is not None and tail is not None,"missing boundary")
    for k, expected in zip(("pid","ui_tid","qpc_frequency"),map(int,head.groups())):
        need(type(m[k]) is int and expected==m[k] and expected>0,"identity or clock mismatch")
    count,lost,foreign=map(int,tail.groups())
    need(lost==0 and foreign==0 and count==len(lines)-2,"incomplete tape")
    samples=[]
    prev=-1
    for line in lines[1:-1]:
        r=ROW.fullmatch(line)
        need(r is not None,"invalid row")
        point,a,b,creation,parent,ident,_,device_type,flags,sw,vendor,device,loaded=r.groups()
        a,b,device_type,sw=map(int,(a,b,device_type,sw))
        cfg=int(flags,16); mask=int(loaded,16)
        need(0 <= a <= b and prev<=a and -1<=sw<=1 and mask<(1<<len(KNOWN)),"malformed clock or fields")
        prev=b
        available=creation=="00000000"
        identified=available and parent=="00000000" and ident=="00000000"
        vp={0x20:"software",0x40:"hardware",0x80:"mixed"}.get(cfg&0xe0,"unknown")
        if available:
            need((vp=="software" and sw==1) or (vp=="hardware" and sw==0)
                 or (vp=="mixed" and sw in (0,1)) or vp=="unknown","inconsistent vertex processing")
        samples.append({
            "point":point,"realized_device_type":TYPE.get(device_type,"unknown") if available else None,
            "behavior_flags":f"0x{flags}" if available else None,"creation_vertex_processing":vp if available else None,
            "software_vertex_processing_selected":bool(sw) if available and sw>=0 else None,
            "adapter_vendor_id":f"0x{vendor}" if identified else None,
            "adapter_device_id":f"0x{device}" if identified else None,
            "known_modules_loaded":{name:bool(mask&(1<<i)) for i,name in enumerate(KNOWN)},
        })
    points=[s["point"] for s in samples]
    need(points[0]=="ready" and points.count("ready")==1 and points.count("first_ok_present")<=1,"missing or duplicate ready")
    need(samples[0]["realized_device_type"] not in (None,"unknown")
         and samples[0]["adapter_vendor_id"] is not None,"ready identity unavailable")
    return {"status":"ok","qualification":"realized D3D9 device settings and module presence only; raster backend and CPU attribution unverified","samples":samples}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("tape",type=Path);p.add_argument("launch_manifest",type=Path)
    args=p.parse_args()
    try:
        m=json.loads(args.launch_manifest.read_text(),object_pairs_hook=unique_json)
        raw=args.tape.read_bytes() if m.get("child_exit_ok") is True else b""
        print(json.dumps(replay(raw,m),indent=2))
    except (OSError,ValueError,KeyError,TypeError,AttributeError,OverflowError):
        p.exit(2,"adapter provenance rejected; no summary exported\n")


if __name__=="__main__":
    main()
