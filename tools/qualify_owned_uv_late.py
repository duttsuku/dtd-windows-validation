"""Only pinned late UV loads; verify native outputs before reading timings."""
from hashlib import sha256
from pathlib import Path
import json,sys,re,struct
from qualify_uv_load import HEAD,FOOT,parse_tape,family,need
NAMES=("moderate","high-disjoint","single")
ARMS=("a1","b","a2")
VMD="da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d"
def validate(root,witness,pins):
    need(set(witness)=={f"{m}-{t}" for m in NAMES for t in ARMS},"cases")
    have_pe=None;nonces=set();ids=set();result={}
    for name in NAMES:
        ref=pins[f"uv-late-{name}.pmx"]
        data=[]
        for tag in ARMS:
            case=f"{name}-{tag}";m=witness[case];r=root/case
            need(m["pmx"]==m["pmx_after"]==ref["sha256"] and m["vmd"]==m["vmd_after"]==VMD and
                 m["pe"]==m["pe_after"] and re.fullmatch("[0-9a-f]{64}",m["pe"]),"immutable input")
            if have_pe is None: have_pe=m["pe"]
            need(m["pe"]==have_pe and m["nonce"] not in nonces,"wrong binary or nonce reuse")
            nonces.add(m["nonce"])
            w=json.loads(family(r/"window.json").decode("utf-8-sig"))
            raw=family(r/"uv-load.bin")
            resultrow=parse_tape(raw,m["nonce"],ref["masks"]["late" if tag=="b" else "stock"])
            started=HEAD.unpack_from(raw)[8]
            pid=w["pid"];generation=w["process_created_100ns"]
            need(type(generation) is int and generation>0 and (pid,generation) not in ids,"new generations")
            ids.add((pid,generation))
            need(pid==resultrow["pid"] and w["window_tid"]==resultrow["tid"] and w["qpc_hz"]==resultrow["frequency"] and
                 w["owned_model_visible"] is True and m["begin"]<started<resultrow["end_qpc"]<=w["ready_qpc"]<m["end"],"owned GUI clock")
            want=tuple(zip(ref["rows"],ref["canonical_20byte_sha256"]))
            need(resultrow["records"]==want,"defined native arrays differ")
            data.append({k:resultrow[k] for k in ("mode","total_ms","parse_count_ms","fill_ms")})
        result[name]=data
    return {"status":"qualified_owned_uv_late","defined_rows_exact":True,"cases":result,
            "qualification":"Same VM and executable, fresh owned models; no autoplay; single case tests lack of fast admission, not optimizer speed; not physical GPU or FPS."}

def self_test():
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        root=Path(d);pins={};meta={}
        for i,n in enumerate(NAMES):
            payload=bytes(20)
            pins[f"uv-late-{n}.pmx"]={"sha256":"a"*64,"masks":{"stock":0,"late":(3,1,0)[i]},
                        "rows":[1,1],"canonical_20byte_sha256":[sha256(payload).hexdigest()]*2}
            for j,t in enumerate(ARMS):
                k=i*3+j+1;d0=root/f"{n}-{t}";d0.mkdir();nonce=f"{k:032x}"
                p=12+k;tid=40+k
                meta[d0.name]=dict(nonce=nonce,pmx="a"*64,pmx_after="a"*64,pe="b"*64,pe_after="b"*64,
                                   vmd=VMD,vmd_after=VMD,begin=1,end=10)
                (d0/"window.json").write_text(json.dumps(dict(pid=p,window_tid=tid,process_created_100ns=100+k,
                                          qpc_hz=1000,owned_model_visible=True,ready_qpc=9)))
                (d0/"uv-load.bin").write_bytes(HEAD.pack(b"DTDPUV01",nonce.encode(),p,tid,
                                     pins[f"uv-late-{n}.pmx"]["masks"]["late"] if t=="b" else 0,
                                     1,1,1000,2,3,4,5,6,7)+payload+payload+FOOT)
        assert validate(root,meta,pins)["defined_rows_exact"]
        meta["moderate-b"]["begin"]=3
        try: validate(root,meta,pins)
        except ValueError: pass
        else: raise AssertionError("accepted wrong GUI clock")
    print("PASS late UV manifest, native time and expected no-admission semantics")
if __name__=="__main__":
    if sys.argv[1:]==["--self-test"]: self_test()
    else:
        try:
            root=Path(sys.argv[1])
            pins=json.loads(family(Path(__file__).with_name("owned_uv_late_manifest.json")))
            m=json.loads(family(root/"manifest.json").decode("utf-8-sig"))
            print(json.dumps(validate(root,m,{x["filename"]:x for x in pins}),allow_nan=False))
        except (IndexError,KeyError,AttributeError,UnicodeError,OSError,ValueError,TypeError,OverflowError,struct.error):
            sys.exit("Owned late UV native evidence did not qualify.")
