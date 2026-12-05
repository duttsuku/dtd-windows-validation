"""Read sealed private Windows sampled stack rows; emit coarse candidate-image counts only."""
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path
import sys

BUCKET={"d3d10warp.dll":"warp","d3d12warp.dll":"warp","d3d9.dll":"dx9","d3d9on12.dll":"dx9",
        "ntdll.dll":"ntdll","vcomp140.dll":"vcomp","mikudancestudio.exe":"dtd",
        "dxgi.dll":"dxgi","d3d11.dll":"d3d11","d3d12.dll":"d3d12","dxcore.dll":"dxcore",
        "kernelbase.dll":"kernelbase","kernel32.dll":"kernel32"}
MAX=(1<<64)-1

def req(ok):
    if not ok: raise ValueError("scope")
def integer(x):
    req(type(x) is int and 0<=x<=MAX)
    return x
def obj(rows):
    d=dict(rows);req(len(d)==len(rows));return d

def score(manifest,raw):
    req(manifest["clock"]=="raw_qpc_anchors_verified" and manifest["both_zero"] is True and
        manifest["known_loss"] is False and raw.endswith(b"\n") and sha256(raw).hexdigest()==manifest["raw_sha"])
    pid,birth=integer(manifest["pid"]),integer(manifest["birth"])
    tb,te=map(integer,manifest["trace"]);lo,hi=map(integer,manifest["phase"])
    req(tb<lo<hi<te and pid>0 and birth>0)
    ts=defaultdict(list);td=defaultdict(list);im=defaultdict(list);st=defaultdict(list);ps={}
    for i,line in enumerate(raw.splitlines()):
        req(i<100000 and len(line)<=5000)
        t=json.loads(line,object_pairs_hook=obj)
        q=integer(t["qpc"]);typ=t["type"];req(tb<=q<te)
        if typ in ("image_load","image_unload"):
            req(t["pid"]==pid)
            im[integer(t["base"])].append((q,integer(t["size"]),typ))
            continue
        tid=integer(t["tid"])
        if typ in ("thread_start","thread_end"):
            req(t["pid"]==pid)
            (ts if typ=="thread_start" else td)[tid].append(q)
        elif lo<=q<hi and typ=="sample":
            req((tid,q) not in ps)
            ps[tid,q]=integer(t["ip"])
        elif lo<=q<hi and typ=="stack":
            req(t["pid"]==pid and 1<=len(t["frames"])<=192 and len(st[tid,q])<8)
            st[tid,q].append(tuple(map(integer,t["frames"])))
        elif typ not in ("sample","stack"):
            raise ValueError("row")
    ranges=[];names=set()
    for m in manifest["candidates"]:
        nm=m["image"]
        req(nm not in names and nm in BUCKET)
        names.add(nm)
        r,n=map(integer,m["before"]);req(m["before"]==m["after"] and r and n and r+n<=MAX)
        events=[(q,sz,t) for q,sz,t in im[r] if q<hi]
        if len(events)==1 and events[0][0]<lo and events[0][1:]==(n,"image_load"):
            ranges.append((r,r+n,BUCKET[nm]))
    ranges.sort();req(ranges and all(v[1]<=w[0] for v,w in zip(ranges,ranges[1:])))
    def image(pc):
        for r,e,k in ranges:
            if r<=pc<e:return k
        return "high_address_unmapped" if pc>=0xffff800000000000 else "other_unmapped"
    rows=0; join=0; missing=0; bad_generation=0; leaf=Counter(); caller=Counter(); elsewhere=0
    for (tid,q),ip in ps.items():
        a,b=ts[tid],td[tid]
        if len(a)!=1 or len(b)!=1 or not a[0]<lo<=q<hi<b[0]:
            bad_generation+=1;continue
        rows+=1;k=image(ip);leaf[k]+=1
        m=[s for s in st[tid,q] if s[0]==ip]
        if len(m)!=1:
            missing+=1;continue
        join+=1
        upper={image(n-1) for n in m[0][1:] if n}
        caller.update(upper)
        if k!="warp" and "warp" in upper: elsewhere+=1
    return {"status":"same_generation_loaded_name_candidates_only","sample_subset":"deterministic_one_eighth",
            "rows":rows,"rejected_generation_rows":bad_generation,"joined_leaf_and_stack":join,
            "missing_or_ambiguous_stack":missing,"usable_loads":len(ranges),"leaf_candidate_counts":dict(leaf),
            "above_leaf_candidate_presence":dict(caller),"warp_above_nonwarp_leaf":elsewhere,
            "note":"Name/range/load and lifetime corroboration; not signed exact symbol or total CPU fraction."}

def selftest():
    m={"clock":"raw_qpc_anchors_verified","both_zero":True,"known_loss":False,"pid":90,"birth":900,
       "trace":[1,40],"phase":[10,30],"candidates":[{"image":"d3d10warp.dll","before":[1000,100],"after":[1000,100]}]}
    row=lambda typ,q,**k:dict(type=typ,qpc=q,**k)
    def run(rs):
        raw=("".join(json.dumps(r)+"\n" for r in rs)).encode();return score(dict(m,raw_sha=sha256(raw).hexdigest()),raw)
    rs=[row("thread_start",2,pid=90,tid=8),row("image_load",3,pid=90,base=1000,size=100),
        row("sample",12,tid=8,ip=1012),row("stack",12,pid=90,tid=8,frames=[1012,2500]),
        row("sample",14,tid=8,ip=900),row("stack",14,pid=90,tid=8,frames=[900,1100]),
        row("sample",16,tid=8,ip=0xffff800000000132),row("thread_end",33,pid=90,tid=8)]
    good=run(rs)
    assert good["leaf_candidate_counts"]=={"warp":1,"other_unmapped":1,"high_address_unmapped":1}
    assert good["warp_above_nonwarp_leaf"]==1 and good["joined_leaf_and_stack"]==2 and good["missing_or_ambiguous_stack"]==1
    assert run([dict(x,qpc=4) if x["type"]=="thread_end" else x for x in rs])["rejected_generation_rows"]==3
    for extra in (row("image_load",11,pid=90,base=1000,size=100),row("image_unload",12,pid=90,base=1000,size=100)):
        try:run(rs+[extra])
        except ValueError:pass
        else:raise AssertionError("module reload or unload accepted")

if __name__=="__main__":
    if sys.argv[1:]==["--self-test"]:
        selftest()
    else:
        try:
            m,p=map(Path,sys.argv[1:])
            req(m.stat().st_size<=32768 and 0<p.stat().st_size<=12*1024*1024)
            out=score(json.loads(m.read_text(encoding="utf-8-sig"),object_pairs_hook=obj),p.read_bytes())
        except (ValueError,TypeError,KeyError,IndexError,OSError):
            out={"status":"candidate_stack_or_identity_unverified"}
        print(json.dumps(out,separators=(",",":")))
