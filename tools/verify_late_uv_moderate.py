#!/usr/bin/env python3
"""Independent byte decoder for the held matched PMX late-UV fixtures."""
import hashlib, json, math, pathlib, struct, sys
from dataclasses import dataclass

PINS=("457b1bfae6b8b0f4655d920b6a501043c8abdce8163b208fa347404fa43a376e",
      "d117635b9c06038c8deff49c4973412711511dbc607268844e1b93c8166acedc")
@dataclass(frozen=True)
class Morph:
    name:str
    kind:int
    rows:tuple
@dataclass(frozen=True)
class Model:
    bind:bytes
    extra:tuple
    morphs:tuple

class Reject(Exception):pass
def check(v,why):
    if not v:raise Reject(why)
class Reader:
    def __init__(self,data):
        check(isinstance(data,bytes) and 0<len(data)<1024*1024,"bounded-pmx-size")
        self.buf=data;self.i=0
    def take(self,n):
        check(0<=n<=len(self.buf)-self.i,"truncated-or-oversized-record")
        out=self.buf[self.i:self.i+n];self.i+=n;return out
    def get(self,f):
        s=struct.Struct("<"+f);return s.unpack(self.take(s.size))
    def one(self,f):return self.get(f)[0]
    def label(self):
        n=self.one("i")
        check(0<=n<=120 and not n%2,"bad-owned-label")
        return self.take(n).decode("utf-16-le")
    def bilingual(self,wanted):
        check(self.label()==self.label()==wanted,"unexpected-model-label")

def f32(x):
    return struct.unpack("<f",struct.pack("<f",x))[0]
def float_tuple_equal(got,want):
    return all(struct.pack("<f",i)==struct.pack("<f",j) for i,j in zip(got,want)) and len(got)==len(want)

def decode(data):
    a=Reader(data)
    check(a.take(4)==b"PMX " and a.get("fB")== (2.0,8),"not-exact-PMX20")
    check(a.take(8)==bytes((0,2,4,4,4,4,4,4)),"unexpected-index-or-extra-UV-layout")
    a.bilingual("DTD Owned UV Color");a.bilingual("Source-owned diagnostic only")
    check(a.one("i")==2048,"unexpected-vertex-count")
    extra=[]
    for i in range(2048):
        x,y,z,nx,ny,nz,u,v=a.get("8f")
        attrs=a.get("8f")
        check(a.get("Bif")== (0,0,1.0),"unexpected-deformation-or-edge")
        panel,local=divmod(i,1024);row,col=divmod(local,32)
        xx=(-5 if panel==0 else 1)+4*(col/31)
        yy=6+6*(row/31)
        check(float_tuple_equal((x,y,z,nx,ny,nz,u,v),(xx,yy,0,0,0,-1,col/31,row/31)),
              "bind-geometry-record")
        in_patch=10<=row<=21 and 10<=col<=21
        expected=((.25,.125,.375,.25,.125,.625,.875,.25),
                  (.625,.125,.375,.75,.125,.25,.875,.25))[panel] if in_patch else (.5,)*8
        check(float_tuple_equal(attrs,expected),"bind-base-additional-UV")
        extra.append(attrs)
    check(a.one("i")==11532,"unexpected-index-count")
    for panel in range(2):
        for row in range(31):
            for col in range(31):
                base=panel*1024+row*32+col
                check(a.get("6i")== (base,base+33,base+1,base,base+32,base+33),
                      "index-topology-or-winding")
    check(a.get("ii")==(0,1),"unexpected-material-or-textures")
    a.bilingual("UVProbe")
    check(float_tuple_equal(a.get("11f"),(.1,.8,.25,1,0,0,0,1,.1,.1,.1)) and a.one("B")==1,
          "material-render-input")
    check(a.get("5fiiBBB")== (0,0,0,1,0,-1,-1,0,1,0) and a.label()=="" and a.get("ii")== (11532,1),
          "material-input-or-bone-count")
    a.bilingual("Root")
    check(a.get("3fiiH3f")== (0,0,0,-1,0,30,0,1,0),"owned-root-bone")
    check(a.one("i")==4,"unexpected-morph-count")
    first_morph=a.i
    morphs=[]
    for name,family,count in (("PriorUv1",4,256),("UVCase2",4,144),("PriorUv2",5,256),("UVCase1",5,144)):
        a.bilingual(name)
        check(a.get("BBi")== (4,family,count),"morph-header")
        rows=tuple(a.get("i4f") for _ in range(count))
        panel=family-4
        check(all(1024*panel<=r[0]<1024*(panel+1) and all(math.isfinite(x) for x in r[1:]) for r in rows),
              "wrong-panel-or-offset")
        check(len({r[0] for r in rows})==count,"duplicate-vertex-in-test-morph")
        value=.125 if name.startswith("Prior") else .5
        expected=(value,0,0,0) if family==4 else (0,value,0,0)
        check(all(float_tuple_equal(r[1:],expected) for r in rows),"wrong-morph-offset")
        morphs.append(Morph(name,family,rows))
    check(a.get("3i")== (0,0,0) and a.i==len(data),"unsupported-pmx-tail")
    return Model(data[:first_morph],tuple(extra),tuple(morphs))

def stock_search(prior,current):
    comparisons=0;shared=0
    for row in current:
        for previous in prior:
            comparisons+=1
            if previous[0]==row[0]:
                shared+=1;break
    return comparisons, shared

def late_gate(vertices,prior_rows,current_rows,scratch_left):
    return (vertices>0 and prior_rows>=128 and current_rows>=128 and
            prior_rows>=(8*vertices+current_rows-1)//current_rows and
            4*vertices<=scratch_left)

def exact_restore(model,kind,algorithm):
    table=[];prior=[];first={}
    for i,m in enumerate(model.morphs):
        if m.kind!=kind:continue
        earlier=set(prior)
        for row in m.rows:
            j=row[0]
            eligible=(j not in earlier) if algorithm=="stock" else first.setdefault(j,i)==i
            if eligible:
                uv=model.extra[j][4*(kind-4):4*(kind-3)]
                table.append(struct.pack("<i4f",j,*uv))
        prior.extend(r[0] for r in m.rows)
    return b"".join(table)

def visual_ordinary(model,kind):
    m=next(r for r in model.morphs if r.name==("UVCase2" if kind==4 else "UVCase1"))
    active={r[0]:r[1:] for r in m.rows}
    palette_before=[];palette_after=[]
    wanted_ids={i for i in range(1024*(kind-4),1024*(kind-3)) if
                10<=(i%1024)//32<=21 and 10<=i%32<=21}
    check(set(active)==wanted_ids,"visible-current-mask")
    def rgb(uv):
        return tuple(round(val*255) for val in (1-uv[0],1-uv[5],uv[3]))
    for i,uv in enumerate(model.extra):
        a=list(uv)
        if i in active:
            start=4*(kind-4)
            for j,d in enumerate(active[i]):a[start+j]+=0.5*d
        palette_before.append(rgb(uv));palette_after.append(rgb(a))
    changed={i for i,(b,a) in enumerate(zip(palette_before,palette_after)) if b!=a}
    check(changed==wanted_ids,"visible-activity-crossed-scope")
    colors=set((palette_before[i],palette_after[i]) for i in wanted_ids)
    expected={((191,96,64),(128,96,64))} if kind==4 else {((96,191,191),(96,128,191))}
    check(colors==expected,"wrong-signed-channel-activity")
    return tuple(palette_before),tuple(palette_after)

def verify_pair(early,late,*,exact_pin=True):
    a,b=decode(early),decode(late)
    check(a.bind==b.bind and a.extra==b.extra and len(early)==len(late),"bind-geometry-or-render-input-mismatch")
    stat=[]; tables=[]
    for m,side in ((a,"early"),(b,"late")):
        scratch=16*1024*1024; visits=[]; restore=[]
        for j,kind in enumerate((4,5)):
            prior,current=m.morphs[2*j:2*j+2]
            check(late_gate(2048,len(prior.rows),len(current.rows),scratch),"late-min-count-or-budget-noadmission")
            scratch-=4*2048
            overlap={r[0] for r in current.rows}&{r[0] for r in prior.rows}
            check(len(overlap)==96,"shared-size")
            cur_order=[r[0] for r in current.rows]
            check(list(sorted(overlap))==cur_order[:96] and cur_order==sorted(cur_order),"unexpected-shared-plan")
            earlier_prefix=[r[0] for r in (prior.rows[:96] if side=="early" else prior.rows[-96:])]
            check(earlier_prefix==cur_order[:96],"unmatched-order-control")
            scan,n=stock_search(prior.rows,current.rows)
            check(n==96 and scan==(16944 if side=="early" else 32304),"wrong-legacy-membership-work")
            visits.append(scan)
            ra=exact_restore(m,kind,"stock");rb=exact_restore(m,kind,"first")
            check(ra==rb and len(ra)==304*20,"typed-restore-record-mismatch")
            restore.append(hashlib.sha256(ra).hexdigest())
        stat.append(visits);tables.append(restore)
    for i in (0,2):
        check(set(a.morphs[i].rows)==set(b.morphs[i].rows),"prior-row-multiset-difference")
    check(a.morphs[1]==b.morphs[1] and a.morphs[3]==b.morphs[3],"current-morph-record-difference")
    for kind in (4,5):
        check(visual_ordinary(a,kind)==visual_ordinary(b,kind),"visual-input-treatment-difference")
    if exact_pin:check(tuple(hashlib.sha256(x).hexdigest() for x in (early,late))==PINS,"exact-specimen-SHA")
    return {"status":"held-portable-admission-and-byte-model","vertex_count":2048,"triangle_count":3844,
            "restore_records_each":[304,304],"expected_late_mask_if_explicitly_admitted":3,"existing_native_whitelist_admits":False,
            "legacy_vertex_compares_one_pass":{"early":sum(stat[0]),"late":sum(stat[1])},
            "legacy_compare_delta_count_plus_fill":2*(sum(stat[1])-sum(stat[0])),
            "expected_ordered_restore_sha256_by_variant":{"early":tables[0],"late":tables[1]},
            "nominal_uv1_left_red_delta":-63,"nominal_uv2_right_green_delta":-63,
            "claim":"Portable owned fixture contract only; no native admission, RGB, elapsed speed or playback claim"}

def main():
    if len(sys.argv)!=3:raise Reject("need-early-and-late")
    ps=[pathlib.Path(x) for x in sys.argv[1:]]
    check(all(p.is_file() and not p.is_symlink() and 0<p.stat().st_size<1024*1024 for p in ps),
          "invalid-fixture-file")
    print(json.dumps(verify_pair(*(p.read_bytes() for p in ps)),separators=(",",":")))
if __name__=="__main__":
    try:main()
    except Reject as e:
        print(json.dumps({"status":"held","reason":str(e)}));raise SystemExit(1)
    except (OSError,UnicodeError,ValueError,struct.error):
        print('{"status":"held","reason":"cannot-decode-fixture"}');raise SystemExit(1)
