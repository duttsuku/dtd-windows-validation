#!/usr/bin/env python3
"""Held 8-vertex visual-loader identity only; no timing or pixels."""
import json, re, struct, sys
from pathlib import Path
HEADER=struct.Struct("<8s32s5I7q")
RECORD=struct.Struct("<i4f")
FIXTURE="5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9"
SHADER="41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd"
SEAL=b"DTDUVEND"
STEPS=(("a1",0),("b",3),("a2",0))
EXPECTED=b"".join(
    RECORD.pack(v,*uv) for vertices,uv in ((range(4),(.25,.125,.375,.25)),
                                           (range(4,8),(.125,.25,.875,.25)))
    for v in vertices
)
TOTAL=HEADER.size+len(EXPECTED)+len(SEAL)
class Reject(Exception):pass
def need(ok,reason):
    if not ok:raise Reject(reason)

def tape(data,row,expected_mask):
    need(len(data)==TOTAL and data[-len(SEAL):]==SEAL,"tape-size-or-seal")
    magic,nonce,pid,tid,mask,n1,n2,rate,*q=HEADER.unpack_from(data)
    need(magic==b"DTDPUV02" and nonce==row["nonce"].encode("ascii"),"tape-variant-or-nonce")
    need(pid==row["pid"] and tid==row["tid"] and n1==n2==4,"owner-or-table-size")
    need(mask==expected_mask,"actual-route-mask")
    need(rate>0 and len(q)==6 and q[0]>0 and q[-1]>q[0] and
         all(a<=b for a,b in zip(q,q[1:])),"native-phase-order")
    need(data[HEADER.size:-len(SEAL)]==EXPECTED,"ordered-defined-uv-record-bytes")
    return rate,q[0],q[-1]

def match(data,read):
    need(type(data) is dict and set(data)=={"schema","exe","model","fx","arms"} and
         data["schema"]=="DTD_UV_VISUAL_LOADER_ABA_V2","manifest-schema")
    exe=data["exe"]
    need(type(exe) is str and re.fullmatch(r"[0-9a-f]{64}",exe) and int(exe,16)>0 and
         data["model"]==FIXTURE and data["fx"]==SHADER,"fixture-or-executable-pin")
    need(type(data["arms"]) is list and len(data["arms"])==3,"arm-count")
    seen_pid=set();seen_nonce=set();before=0;prior_end=0;prior_rate=0
    for row,(phase,mask) in zip(data["arms"],STEPS):
        need(type(row) is dict and set(row)=={"phase","nonce","pid","tid","birth",
             "exe_before","exe_after","model_before","model_after","fx_before","fx_after"} and
             row["phase"]==phase,"arm-schema-or-order")
        need(all(type(row[k]) is int and row[k]>0 for k in ("pid","tid","birth")) and
             row["pid"]<=0xffffffff and row["tid"]<=0xffffffff and
             row["birth"]>before and row["pid"] not in seen_pid,"owner-identity")
        n=row["nonce"]
        need(type(n) is str and re.fullmatch(r"[0-9a-f]{32}",n) and int(n,16)>0 and n not in seen_nonce,
             "fresh-nonce")
        need(row["exe_before"]==row["exe_after"]==exe and row["model_before"]==row["model_after"]==FIXTURE
             and row["fx_before"]==row["fx_after"]==SHADER,"arm-file-continuity")
        rate,start,end=tape(read(phase),row,mask)
        need(start>prior_end and (prior_rate==0 or rate==prior_rate),"fresh-native-phase-order")
        prior_end=end;prior_rate=rate;before=row["birth"];seen_pid.add(row["pid"]);seen_nonce.add(n)
    return {"status":"qualified_eager_owned_visual_loader_identity","actual_masks":[0,3,0],
            "ownership":"three fresh same-exe phases","ordered_defined_uv_records_each":[4,4],
            "ordered_bytes_match_expected":True,"scope":"loader only; no timing, packed-store, pixel, or late-admission claim"}

def main():
    root=Path(sys.argv[1])
    f=root/"visual-loader.json"
    need(root.is_dir() and not root.is_symlink() and f.is_file() and not f.is_symlink() and
         0<f.stat().st_size<16384,"owned-manifest-file")
    def read(phase):
        d=root/phase; p=d/"uv-load.bin"
        need(d.is_dir() and not d.is_symlink() and p.is_file() and not p.is_symlink() and
             p.stat().st_size==TOTAL,"owned-tape-file")
        return p.read_bytes()
    print(json.dumps(match(json.loads(f.read_text(encoding="utf-8-sig")),read),separators=(",",":")))

if __name__=="__main__":
    try:main()
    except Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}));raise SystemExit(1)
    except (UnicodeError,ValueError,IndexError,KeyError,TypeError,OSError,struct.error):
        print('{"status":"held","reason":"cannot-decode-owned-loader-evidence"}');raise SystemExit(1)
