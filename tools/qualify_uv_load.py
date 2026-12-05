"""Reduce only counted, verified owned PMX-load evidence; emit no raw records."""
from hashlib import sha256
from pathlib import Path
import json, math, re, struct, sys

HEAD=struct.Struct("<8s32sIIIIIq6q")
FOOT=b"DTDUVEND"
CASES=(("dense-a1","dense",0),("dense-b","dense",3),("dense-a2","dense",0),
       ("tiny-a","tiny",0),("tiny-b","tiny",3),
       ("disjoint-a","disjoint",0),("disjoint-b","disjoint",3))
MODELS={
"dense":"7772fd1f9697e6f007d52c26e5b17d5182bf24f3840e113b3e77ce7c39cd972d",
"tiny":"0773fa52679a4ad33e5fd3d30c38ab82c252f0cccf1c3c3994744761c0df2c5c",
"disjoint":"f65251f0f03021d3d0ecfe09a7d62cfe6e723a5f2fd2d9e9b3fa5d1b01ee3dae",
}
DENSE=((4101,"196e3d48e9450e33e3ee1f07ef2ce0d982d3a82fbd4e860bd3ebd7aa5fd24ed1"),
       (3,"206a228008dbb556442057dd5ff983bdfe810e47433014779d7bb50a1a6a85ba"))

def need(cond, reason):
    if not cond: raise ValueError(reason)

def parse_tape(raw, nonce, mode):
    need(type(nonce) is str and re.fullmatch("[0-9a-f]{32}",nonce) and int(nonce,16)!=0,"bad nonce")
    need(HEAD.size+FOOT.__len__() < len(raw) <= 2*8192*20+124,"bad tape size")
    magic,n,pid,tid,mask,u1,u2,freq,*q=HEAD.unpack_from(raw)
    need(magic==b"DTDPUV01" and n.decode("ascii")==nonce and raw[-8:]==FOOT,"unsealed tape or identity")
    need(pid>0 and tid>0 and mask==mode and 0<u1<=8192 and 0<u2<=8192,"mode or rows")
    need(len(raw)==HEAD.size+20*(u1+u2)+8,"tape size/count mismatch")
    need(1000<=freq<=10_000_000_000 and q[0]>0 and
         q[0]<=q[1]<q[2]<=q[3]<q[4]<=q[5],"QPC order")
    durations=[(q[b]-q[a])*1000/freq for a,b in ((0,5),(1,2),(3,4))]
    need(all(math.isfinite(x) and 0<x<=45000 for x in durations),"clock bound")
    sep=HEAD.size+u1*20
    return {"pid":pid,"tid":tid,"mode":mask,"records":((u1,sha256(raw[HEAD.size:sep]).hexdigest()),(u2,sha256(raw[sep:-8]).hexdigest())),
            "frequency":freq,"end_qpc":q[5],"total_ms":durations[0],"parse_count_ms":durations[1],"fill_ms":durations[2]}

def family(source):
    p=Path(source)
    need(p.is_file() and not p.is_symlink() and 0<p.stat().st_size<400000,"invalid owned trace file")
    return p.read_bytes()

def qualify(root, meta):
    need(set(meta)=={x[0] for x in CASES},"missing case")
    pin=json.loads(family(Path(__file__).with_name("expected-pinned-manifest.json")).decode("ascii"))
    groups={}; identities=set(); nonces=set(); pe=None
    for tag,model,mode in CASES:
        m=meta[tag]
        need(m["fixture"]==MODELS[model] and m["fixture_after"]==m["fixture"] and
             m["vmd"]==m["vmd_after"]=="da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d" and
             m["pe"]==m["pe_after"] and re.fullmatch("[0-9a-f]{64}",m["pe"]),"fixture/EXE continuity")
        pe=m["pe"] if pe is None else pe
        need(m["pe"]==pe,"not one executable")
        need(m["nonce"] not in nonces,"nonce reused")
        nonces.add(m["nonce"])
        result=parse_tape(family(root/tag/"uv-load.bin"),m["nonce"],mode)
        w=json.loads(family(root/tag/"window.json").decode("utf-8-sig"))
        key=(result["pid"],w["process_created_100ns"])
        need(result["pid"]==w["pid"] and result["tid"]==w["window_tid"] and key not in identities,"wrong UI owner")
        need([r["label"] for r in w["residual_windows"]]==["ray-off-play-a","ray-off-stopped","ray-off-play-b"],"comparable playback witness missing")
        phase=w["residual_windows"][0]
        need(result["frequency"]==phase["frequency"] and result["end_qpc"]<phase["outer_begin"],"UV load must precede playback in one QPC domain")
        identities.add(key)
        groups.setdefault(model,[]).append(result)
    for model,rows in groups.items():
        need(all(r["records"]==rows[0]["records"] for r in rows),"defined UV rows changed")
        item=pin["files"][f"uv-{model}.pmx"]
        hashes=tuple((item["restore_counts"][f],item["defined_restore_sha256"][f]) for f in (1,2))
        need(rows[0]["records"]==hashes,"fixture ground truth changed")
        if model=="dense": need(hashes==DENSE,"dense ground truth changed")
    output={}
    for model,rows in groups.items():
        output[model]=[{k:r[k] for k in ("mode","total_ms","parse_count_ms","fill_ms")} for r in rows]
    return {"status":"ok","defined_records_match":True,"times":output,
            "qualification":"Owned synthetic loader stages, UTC same-host fresh processes; not playback FPS, true core CPU, or full viewport acceptance."}

def self_test():
    n="ab"*16
    raw=HEAD.pack(b"DTDPUV01",n.encode(),1,2,3,1,1,1000000,1,2,3,4,5,6)+bytes(40)+FOOT
    assert parse_tape(raw,n,3)["records"][0][0]==1
    negatives=[(raw[:-1],n,3),(raw,n,0),(raw,"01"*16,3),(raw+FOOT,n,3)]
    for bad,nonce,mode in negatives:
        try: parse_tape(bad,nonce,mode)
        except ValueError: continue
        raise AssertionError("invalid UV trace accepted")
    print("PASS UV tape: controlled parse plus four negative cases")
if __name__=="__main__":
    if sys.argv[1:]==["--self-test"]: self_test()
    else:
        try:
            root=Path(sys.argv[1]); manifest=json.loads(family(root/"manifest.json").decode("utf-8-sig"))
            print(json.dumps(qualify(root,manifest),allow_nan=False))
        except (IndexError,KeyError,AttributeError,UnicodeError,OSError,ValueError,TypeError,OverflowError,struct.error):
            sys.exit("Owned UV trial rejected evidence, identity or output equality.")
