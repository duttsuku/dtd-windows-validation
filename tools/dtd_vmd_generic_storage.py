#!/usr/bin/env python3
"""Six owned generic VMD reimport arms: strict storage+ordered native history only."""
import json,os,pathlib,re,struct,sys
H=struct.Struct("<8s32s8I7q"); R=struct.Struct("<8s32s7I2q")
FOOT=b"DTDVREND"; I63=(1<<63)-1
CORPUS_SHA="18bc6d3219d48bfb9476b43019296bee8a9f177e8c73ee166dc3b4d2c2becd03"
PROFILES=(("A",37,"canonical-a","B"),("B",41,"canonical-b","A"),("F",37,"late-full15","B"))
DIR={"A":"a","B":"b","F":"full15"}
FIELDS=set("profile history_profile case frame seed_case mode nonce pid tid birth frequency pmx pmx_after vmd vmd_after pe pe_after pmm pmm_after reopened_frame initial_undo initial_redo actions exit_end".split())
ROW=set("tag begin end before_frame after_frame undo_enabled redo_enabled owned_editor modal_free".split())
def need(x,msg):
    if not x:raise ValueError(msg)
def number(v,a,b):return type(v) is int and a<=v<=b
def dig(v):return type(v) is str and re.fullmatch("[0-9a-f]{64}",v) and int(v,16)!=0
def chunks(raw,at,n):
    need(len(raw)==at+n*32+8 and raw[-8:]==FOOT,"wire seal or length")
    x=tuple(raw[at+i*32:at+(i+1)*32] for i in range(n))
    need(all(any(y) for y in x),"empty native digest")
    return x
def reduce(corpus,m,fetch):
    need(type(m) is dict and set(m)=={DIR[p]+"-"+x for p,*_ in PROFILES for x in ("off","on")},"six sibling arms")
    nonce=set(); readers=set(); seeds={}; pe=None; hertz=None; born=[]; ranges=[]; receipts={}
    for id,(letter,fr,fixture,seed) in enumerate(PROFILES,1):
        ref=None
        for mode in (0,1):
            arm=DIR[letter]+"-"+("on" if mode else "off"); d=m[arm]
            need(type(d) is dict and set(d)==FIELDS and number(d["mode"],mode,mode) and d["profile"]==DIR[letter] and
                 d["history_profile"]==letter and d["case"]==arm and number(d["frame"],fr,fr) and
                 d["seed_case"]==("seed-for-b" if letter=="B" else "seed-for-a"),"case metadata")
            need(d["pmx"]==d["pmx_after"]==corpus["pmx"] and
                 d["vmd"]==d["vmd_after"]==corpus["fixtures"][fixture]["sha"] and
                 dig(d["pe"]) and dig(d["pmm"]) and d["pe"]==d["pe_after"] and d["pmm"]==d["pmm_after"],"held assets")
            need(seeds.setdefault(seed,d["pmm"])==d["pmm"],"same matching native seed")
            if pe is None:pe=d["pe"]
            if hertz is None:hertz=d["frequency"]
            p,t,b,h,n=(d[k] for k in ("pid","tid","birth","frequency","nonce"))
            need(pe==d["pe"] and h==hertz and number(h,1000,10**10) and
                 number(p,1,2**32-1) and number(t,1,2**32-1) and number(b,1,I63) and
                 (p,b) not in readers and b not in born and type(n) is str and re.fullmatch("[0-9a-f]{32}",n) and
                 int(n,16)!=0 and n not in nonce,"fresh binaries and UI")
            born.append(b);readers.add((p,b));nonce.add(n)
            need(type(d["reopened_frame"]) is int and d["reopened_frame"]==37 and
                 d["initial_undo"] is False and d["initial_redo"] is False,"reopened history")
            raw=fetch(arm,"vmd-generic-history.bin",424)
            g=chunks(raw,H.size,9)
            fields=H.unpack_from(raw)
            magic,native_nonce,pid,tid,requested,profile,frame,uc,sel,ring,hz,core,*cur=fields
            need((magic,native_nonce,pid,tid,requested,profile,frame,hz)==
                 (b"DTDVRG01",n.encode(),p,t,mode,id,fr,h) and
                 1<=uc<=27 and 1<=sel<=7 and ring<30 and cur==[54,1053,1149,1165,1285],"loader graph phase")
            pre,after=g[:3],g[3:6]
            need(all(x!=y for x,y in zip(pre,after)),"authored scene did not change all regions")
            actions=d["actions"]
            need(type(actions) is list and len(actions)==3,"ordered UI history")
            last=0; states=[]; caller=None
            for tag,e in enumerate(actions,1):
                before=fr+5 if tag==2 else fr
                undo=tag!=2
                need(type(e) is dict and set(e)==ROW and number(e["tag"],tag,tag) and
                     number(e["before_frame"],before,before) and number(e["after_frame"],fr,fr) and
                     e["undo_enabled"] is undo and e["redo_enabled"] is (not undo) and
                     e["owned_editor"] is True and e["modal_free"] is True,"UI history state")
                lo,hi=e["begin"],e["end"]
                need(number(lo,last+1,I63) and number(hi,lo+1,I63) and hi-lo<=180*h,"action time enclosure")
                r=fetch(arm,"vmd-generic-history.bin"+(".caller",".undo",".redo")[tag-1],188)
                sample=chunks(r,R.size,3)
                magic,rs,rp,rt,actual,frame,rr,flag1,flag2,rhz,stamp=R.unpack_from(r)
                need((magic,rs,rp,rt,actual,frame,rr,flag1,flag2,rhz)==
                     (b"DTDVRG02",n.encode(),p,t,tag,fr,(ring-1)%30 if tag==2 else ring,int(tag==1),int(tag==1),h) and lo<=stamp<=hi,
                     "native actual action")
                if tag==1:
                    need(lo<=core<=stamp<=hi,"loader before GUI caller")
                    caller=stamp
                need(sample[1:]==after[1:],"historical morph and display survival")
                if tag==2:
                    need(sample[0]==g[8] and sample[0]!=after[0],"normalized preexisting bone restored")
                else:need(sample==after,"exact committed or redone state")
                states.append(sample);last=hi
            need(number(d["exit_end"],last+1,I63),"owned process did not exit after history")
            ranges.append((b,actions[0]["begin"],d["exit_end"]))
            evidence=(uc,sel,ring,g,states)
            if ref is None:ref=evidence
            need(evidence==ref,"sibling graph, ordered Undo or action payload mismatch")
            receipts[arm]=dict(pid=p,tid=t,nonce=n,frequency=h,frame=fr,begin=actions[0]["begin"],
                               core=core,caller=caller,end=actions[0]["end"])
    need(set(seeds)=={"A","B"} and len(set(seeds.values()))==2,"distinct held A/B native seeds")
    ranges.sort()
    need(all(ranges[i-1][2]<ranges[i][1] for i in range(1,len(ranges))),"sequential owned children")
    return dict(status="six_arm_native_storage_history_qualified",cases=6,joins=receipts,
                strategy="not shown until independently joined actual route tape",render_or_performance=False)
def unique(pairs):
    ret={}
    for k,v in pairs:
        need(k not in ret,"duplicate metadata")
        ret[k]=v
    return ret
def private(path,cap):
    need(path.is_file() and not path.is_symlink() and path.resolve().parent==path.parent.resolve(),"private file boundary")
    with path.open("rb") as f:
        before=os.fstat(f.fileno());body=f.read(cap+1);after=os.fstat(f.fileno())
    need(0<len(body)<=cap and before.st_size==len(body)==after.st_size and before.st_mtime_ns==after.st_mtime_ns,"unexpected evidence file size or change")
    return body
def run(corpus,root):
    import hashlib
    raw=private(corpus,131072)
    need(hashlib.sha256(raw).hexdigest()==CORPUS_SHA,"pinned authored corpus")
    need(root.is_dir() and not root.is_symlink(),"private root")
    m=json.loads(private(root/"manifest.json",32768).decode("utf-8-sig"),object_pairs_hook=unique)
    def fetch(arm,leaf,cap):
        d=root/arm
        need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),"private arm boundary")
        return private(d/leaf,cap)
    return reduce(json.loads(raw),m,fetch)
if __name__=="__main__":
    try:
        need(len(sys.argv)==3,"args")
        out=run(pathlib.Path(sys.argv[1]),pathlib.Path(sys.argv[2]))
        # No raw/private identities on stdout; callers needing joins import run().
        del out["joins"]
        print(json.dumps(out,separators=(",",":")))
    except (OSError,ValueError,TypeError,KeyError,UnicodeError,struct.error):
        print('{"status":"six_arm_native_storage_history_unverified"}')
        sys.exit(2)
