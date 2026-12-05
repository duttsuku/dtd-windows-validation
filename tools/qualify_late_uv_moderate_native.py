#!/usr/bin/env python3
"""Verify locally captured moderate visual late loader identity. No timing output."""
import hashlib, json, re, struct, sys
from pathlib import Path
from verify_late_uv_moderate import PINS, decode, exact_restore, verify_pair
FX="41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd"
HEAD=struct.Struct("<8s32s5I7q")
SEAL=b"DTDUVEND"
BYTES=HEAD.size+2*304*20+len(SEAL)
DESIGN=(("early",PINS[0]),("late",PINS[1]))
STEPS=(("a1",0),("b",3),("a2",0))
FIELDS=set("case phase nonce pid tid birth exe_before exe_after model_before model_after fx_before fx_after launch_qpc model_ready_qpc exit_qpc qpc_hz".split())

class Reject(Exception):pass
def need(ok,why):
    if not ok:raise Reject(why)
def pairs(kv):
    obj={}
    for k,v in kv:
        need(k not in obj,"duplicate-manifest-key")
        obj[k]=v
    return obj
def cleanhex(s,n):
    return type(s) is str and re.fullmatch(r"[0-9a-f]{%d}"%n,s) and int(s,16)>0

def native_tape(raw,w,mask,expected):
    need(type(raw) is bytes and len(raw)==BYTES and raw[-len(SEAL):]==SEAL,"native-size-or-seal")
    magic,nonce,pid,tid,actual,n1,n2,rate,*q=HEAD.unpack_from(raw)
    need(magic==b"DTDPUV03" and w["nonce"].encode("ascii")==nonce,"mode-schema-or-nonce")
    need(pid==w["pid"] and tid==w["tid"] and n1==n2==304,"native-owner-or-count")
    need(actual==mask,"actual-late-mode")
    need(rate>0 and rate==w["qpc_hz"] and len(q)==6 and
         w["launch_qpc"]<q[0]<q[-1]<=w["model_ready_qpc"]<w["exit_qpc"] and
         all(k<=j for k,j in zip(q,q[1:])) and
         q[1]<q[2] and q[3]<q[4] and q[-1]-q[0]<=30*rate,
         "native-QPC-bounds-or-order")
    need(raw[HEAD.size:-len(SEAL)]==expected,"exact-ordered-native-words")
    return rate

def qualify(manifest,fitfiles,tapes):
    need(type(manifest) is dict and set(manifest)=={"schema","exe","fx","arms"} and
         manifest["schema"]=="DTD_UV_MODERATE_VISUAL_LATE_V1","manifest-schema")
    need(cleanhex(manifest["exe"],64) and manifest["fx"]==FX,"immutable-PE-and-effect-identity")
    need(type(manifest["arms"]) is list and len(manifest["arms"])==6,"arm-count")
    models=(fitfiles("early"),fitfiles("late"))
    verify_pair(*models)
    typed={case:tuple(exact_restore(decode(model),kind,"stock") for kind in (4,5))
           for (case,_),model in zip(DESIGN,models)}
    result={};seen_pid=set();seen_nonce=set();end=0;birth=0;freq=0
    for i,((case,model_sha),(phase,mask)) in enumerate((x,y) for x in DESIGN for y in STEPS):
        w=manifest["arms"][i]
        need(type(w) is dict and set(w)==FIELDS and w["case"]==case and w["phase"]==phase,"arm-order-or-schema")
        need(w["exe_before"]==w["exe_after"]==manifest["exe"] and w["fx_before"]==w["fx_after"]==FX and
             w["model_before"]==w["model_after"]==model_sha,"per-arm-held-file-continuity")
        need(all(type(w[k]) is int and w[k]>0 for k in
                 ("pid","tid","birth","launch_qpc","model_ready_qpc","exit_qpc","qpc_hz")) and
             max(w["pid"],w["tid"])<=0xffffffff and
             w["pid"] not in seen_pid and w["birth"]>birth and w["launch_qpc"]>end,"fresh-owned-process")
        need(cleanhex(w["nonce"],32) and w["nonce"] not in seen_nonce,"fresh-owned-nonce")
        rate=native_tape(tapes(case,phase),w,mask,b"".join(typed[case]))
        need(not freq or freq==rate,"QPC-frequency-mismatch")
        seen_pid.add(w["pid"]);seen_nonce.add(w["nonce"]);freq=rate;birth=w["birth"];end=w["exit_qpc"]
        result.setdefault(case,[]).append(mask)
    return {"status":"qualified_moderate_late_native_loader_identity","modes":result,
            "exact_20_byte_records_per_family":[304,304],"all_six_same_PE":True,
            "scope":"Native loader mode and defined-byte evidence only; no elapsed, pixel, GPU, or playback claim"}

def read_bounded(p,upper,minimum=1):
    need(p.parent.is_dir() and not p.parent.is_symlink() and p.is_file() and not p.is_symlink()
         and minimum<=p.stat().st_size<=upper,"owned-file-shape")
    return p.read_bytes()
def main():
    root=Path(sys.argv[1]); assets=Path(sys.argv[2])
    need(root.is_dir() and not root.is_symlink() and assets.is_dir() and not assets.is_symlink(),"owned-roots")
    m=json.loads(read_bounded(root/"moderate-native.json",16384).decode("utf-8-sig"),object_pairs_hook=pairs)
    def model(case):
        return read_bounded(assets/"model"/("UvModerateEarly.pmx" if case=="early" else "UvModerateLate.pmx"),
                            212239,212239)
    need(hashlib.sha256(read_bounded(assets/"effect"/"UvContrastProbe.fx",1443,1443)).hexdigest()==FX,
         "effect-pin")
    def tape(case,phase):
        return read_bounded(root/(case+"-"+phase)/"uv-load.bin",BYTES,BYTES)
    print(json.dumps(qualify(m,model,tape),separators=(",",":")))
if __name__=="__main__":
    try:main()
    except Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}));raise SystemExit(1)
    except (ValueError,TypeError,KeyError,IndexError,UnicodeError,OSError,struct.error):
        print('{"status":"held","reason":"cannot-decode-moderate-native"}');raise SystemExit(1)
