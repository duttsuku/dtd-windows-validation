#!/usr/bin/env python3
"""Join private owned fullscreen observer, stable scene evidence and RGB captures."""
import hashlib,json,pathlib,re,sys
def check(ok,label):
    if not ok: raise ValueError(label)
def tape(raw,pid,tid):
    result=[]
    for l in raw.splitlines():
        a=l.split()
        check(len(a)==9 and re.fullmatch("[0-9a-f]{8}",a[6]),"tape-shape")
        n,phase,q,p,t=map(int,a[:5]);name=a[5];hr=int(a[6],16);w,h=map(int,a[7:])
        check(n==len(result)+1 and p==pid and t==tid and q>0 and (not result or q>=result[-1][2]),"tape-identity")
        check(phase in (1,2) and (not result or phase>=result[-1][1]),"phase-order")
        result.append((n,phase,q,name,hr,w,h))
    check(1<len(result)<128,"incomplete-tape")
    return result
def phase_status(events,phase,marker):
    es=[x for x in events if x[1]==phase]
    check(bool(es) and es[0][3]==marker,"missing-native-route")
    active=None;settled=[];all_coop=[];failure=False;first_good=None
    order=("mme_lost","route_identity","reset_mode","reset_call","reset_result","mme_reset","init_render_states","refresh_viewport")
    for e in es[1:]:
        name=e[3]; hr=e[4]
        if name=="reset_enter":
            check(active is None,"nested-reset")
            active=[]
        elif name in ("present_result","cooperative_result"):
            check(active is None,"present-during-reset")
            if name=="cooperative_result":all_coop.append(hr)
            elif settled and settled[-1]==0 and hr==0 and first_good is None:first_good=e[2]
        else:
            check(active is not None,"orphan-callback")
            active.append(e)
            if name=="refresh_viewport":
                full=[x[3] for x in active if not x[3].startswith("swapchain_")]
                check(tuple(x for x in full if not x.startswith("d3dx_"))==order,"callback-order")
                if "d3dx_lost" in full or "d3dx_reset" in full:
                    check(full==["d3dx_lost",*order[:-1],"d3dx_reset","refresh_viewport"],"d3dx-order")
                mode=next(x for x in active if x[3]=="reset_mode")
                check(mode[5]==(0 if phase==1 else 1),"reset-mode-not-reversible")
                call=next(x for x in active if x[3]=="reset_call")
                ret=next(x for x in active if x[3]=="reset_result")
                check(call[5:]==ret[5:],"reset-dimension-identity")
                identity=next(x for x in active if x[3]=="route_identity")
                check(identity[5:]==(1,1),"reset-not-same-foreground-device")
                observed=[x for x in active if x[3].startswith("swapchain_")]
                if ret[4]==0:
                    check([x[3] for x in observed]==["swapchain_mode","swapchain_dimensions"],"swapchain-readback-missing")
                    check(observed[0][4:]==(0,0 if phase==1 else 1,1),"swapchain-mode-not-observed")
                    check(observed[1][4]==0 and min(observed[1][5:])>0 and
                          active.index(ret)+1==active.index(observed[0]) and active.index(observed[0])+1==active.index(observed[1]),"swapchain-readback-order")
                else:
                    check(not observed,"readback-after-failed-reset")
                settled.append(ret[4]);failure |= ret[4]>=0x80000000
                first_good=None;active=None
    check(active is None and settled and first_good,"missing-successful-present-after-reset")
    return {"reset_hresult":[f"{x:08x}" for x in settled],
            "coop_transition_hresult":[f"{x:08x}" for x in all_coop],
            "real_failed_reset":failure,"good_qpc":first_good}
def reduce(m,raw,rgb):
    check(all(type(m[k]) is int and m[k]>0 for k in ("pid","tid","process_created")) and
          type(m["frame"]) is int and m["frame"]>=0,"manifest-identity")
    check(re.fullmatch("[0-9a-f]{64}",m["exe_sha256"]) and re.fullmatch("[0-9a-f]{64}",m["fixture_sha256"]),"missing-pins")
    events=tape(raw,m["pid"],m["tid"])
    ent=phase_status(events,1,"enter_menu_290")
    ext=phase_status(events,2,"exit_viewport_escape")
    phase2=next(x[2] for x in events if x[1]==2)
    check(ent["good_qpc"]<=m["fullscreen_qpc"]<=phase2 and m["fullscreen_observed"] is True,"fullscreen-mode-unconfirmed")
    b,x=m["before"],m["after"]
    for pair in (b,x):
        check(len(pair)==2,"duplicate-capture-required")
        for e in pair:
            check(e["process_created"]==m["process_created"] and e["tid"]==m["tid"] and e["frame"]==m["frame"] and e["paused"] is True,"capture-scene-generation")
            check(len(e["viewport"])==4 and all(type(x) is int for x in e["viewport"]),"viewport-shape")
        check(pair[0]["qpc"]<pair[1]["qpc"],"duplicate-order")
    check(b[-1]["qpc"]<events[0][2] and x[0]["qpc"]>ext["good_qpc"],"capture-event-order")
    samples=b+x
    view=samples[0]["viewport"]
    width,height=view[2:]
    check(0<width<=4096 and 0<height<=4096 and all(e["viewport"]==view for e in samples),"restored-viewport-mismatch")
    check(re.fullmatch("[0-9a-f]{64}",samples[0]["scene_state"]) and all(e["scene_state"]==samples[0]["scene_state"] for e in samples),"restored-scene-mismatch")
    check(len(rgb)==4 and all(len(v)==width*height*3 for v in rgb),"capture-size")
    check(rgb[0]==rgb[1] and rgb[2]==rgb[3],"capture-unstable")
    check(len(set(rgb[0]))>1,"flat-capture-not-qualified")
    for k in (ent,ext): del k["good_qpc"]
    return {"status":"qualified_matching_restoration" if rgb[0]==rgb[2] else "qualified_restoration_pixel_mismatch",
            "enter":ent,"exit":ext,"equal_viewport_rgb":rgb[0]==rgb[2]}
def bind_backbuffer(root,m):
    check(m["frame"]==0,"fence-frame-not-owned-zero")
    rgb=[]
    scenes=[]
    sampleTypes=[]
    previous=0
    for phase,name in enumerate(("before","after")):
        for i in (1,2):
            stem=f"backbuffer-{name}{i}"
            a=(root/(stem+".meta.private")).read_text(encoding="ascii").split()
            check(len(a)==15 and all(re.fullmatch("[0-9]+",x) for x in a),"fence-meta-shape")
            stage,index,pid,tid,pre,post,x,y,w,h,bw,bh,expected,sampleType,sampleQuality=map(int,a)
            check(0<=sampleType<=16 and 0<=sampleQuality<=0xffffffff,"fence-source-sample-type")
            sampleTypes.append((sampleType,sampleQuality))
            sample=m[name][i-1]
            check((stage,index,pid,tid)==(phase,i,m["pid"],m["tid"]),"fence-native-identity")
            check(previous<pre<post and post==sample["qpc"],"fence-native-present-order")
            check([x,y,w,h]==sample["viewport"] and 0<w<=bw<=4096 and 0<h<=bh<=4096 and
                  x+w<=bw and y+h<=bh and expected==w*h*3,"fence-native-viewport")
            native=(root/(stem+".scene.private")).read_text(encoding="ascii").split()
            check(len(native)==6 and native[0]==str(post) and
                  all(re.fullmatch("[0-9a-f]{64}",x) for x in native[1:]),"native-scene-receipt")
            check(native[1]==sample["scene_state"],"native-nominal-hash-mismatch")
            scenes.append(tuple(native[1:]))
            blob=(root/(stem+".rgb.private")).read_bytes()
            check(len(blob)==expected,"fence-native-complete-rgb")
            rgb.append(blob)
            previous=post
    check(scenes[0]==scenes[1] and scenes[2]==scenes[3],"native-rebinding-unstable")
    check(all(v[0]==scenes[0][0] for v in scenes),"native-nominal-scene-mismatch")
    delta=[label for i,label in enumerate(("world","view","projection","lookat_eye"),1) if scenes[0][i]!=scenes[2][i]]
    check(all(x==sampleTypes[0] for x in sampleTypes),"fence-source-sample-type-changed")
    return rgb,delta,sampleTypes[0][0]
def main(root,exe,fixture):
    m=json.loads((root/"manifest.private.json").read_text())
    def sha(path):
        h=hashlib.sha256()
        with path.open("rb") as f:
            for data in iter(lambda:f.read(1048576),b""): h.update(data)
        return h.hexdigest()
    check(sha(exe)==m["exe_sha256"] and sha(fixture)==m["fixture_sha256"],"pinned-input-mismatch")
    raw=(root/"reset-observer.private").read_text(encoding="ascii")
    rgb,delta,sampleType=bind_backbuffer(root,m)
    result=reduce(m,raw,rgb)
    result["changed_rebinding_components"]=delta
    result["primary_capture_mode"]="same_format_msaa_resolve" if sampleType else "direct_single_sample"
    # A stable flat white after frame is allowed; baseline must truly show green fixture.
    green=sum(1 for t in zip(rgb[0][0::3],rgb[0][1::3],rgb[0][2::3]) if t[1] > t[0]+22 and t[1] > t[2]+22)
    check(green>=16,"owned-green-baseline-not-visible")
    return result
if __name__=="__main__":
    try:print(json.dumps(main(*(pathlib.Path(v) for v in sys.argv[1:]))))
    except (ValueError,TypeError,KeyError,OSError,IndexError) as e:
        v=str(e)
        print(json.dumps({"status":"not_qualified","reason":v if type(e) is ValueError and re.fullmatch("[a-z-]+",v) else "schema"}))
        sys.exit(2)
