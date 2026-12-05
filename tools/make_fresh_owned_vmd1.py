"""Held narrow stock VMD1 model-layout proof; does not import, repair, or save."""
from dataclasses import dataclass
from struct import unpack_from
from hashlib import sha256

HEADER=b"Vocaloid Motion Data file".ljust(30,b"\0")
class Reject(ValueError):pass
def need(ok,why):
    if not ok:raise Reject(why)
@dataclass(frozen=True)
class V1:
    size:int
    source_name:bytes
    count:int
    morphs:int
    pre:int
    bone_end:int
    morph_end:int
    after_camera:int
    after_light:int
    eof:int
    root_last:tuple
def inspect(raw,pinned_sha,expected_name):
    """Scope: literal known authored digest, zero camera/light, no V2 sections."""
    need(type(raw) is bytes and 56<=len(raw)<=1024*1024,"size")
    need(type(pinned_sha) is str and len(pinned_sha)==64 and
         sha256(raw).hexdigest()==pinned_sha,"exact authored pin")
    p=0
    def take(n):
        nonlocal p
        need(0<=n<=len(raw)-p,"short")
        k=p;p+=n
        return raw[k:p]
    def u32():return unpack_from("<I",take(4))[0]
    def fixed(n):
        name,z,rest=take(n).partition(b"\0")
        need(bool(name) and bool(z) and not any(rest),"bounded canonical name")
        return name
    need(take(30)==HEADER,"legacy v1")
    name=fixed(10);need(name==expected_name,"matching model")
    count=u32();need(1<=count<=1000 and p==44,"bone starts")
    last={}
    for _ in range(count):
        bone=fixed(15)
        row=take(96)
        frame=unpack_from("<I",row)[0]
        bits=unpack_from("<7I",row,4)
        need(frame<=100000 and all(x&0x7f800000!=0x7f800000 for x in bits),"ordinary bone")
        mark=int(unpack_from("<H",row,34)[0]==3939)
        last[(bone,frame)]=(bits,mark)
    bone_end=p
    nm=u32();need(nm<=1000,"morph count")
    for _ in range(nm):
        fixed(15)
        take(8)
    morph_end=p
    need(u32()==0,"canonical zero camera")
    cam=p
    need(u32()==0,"canonical zero light")
    light=p
    need(p==len(raw),"no V2 or other trailers")
    return V1(len(raw),name,count,nm,44,bone_end,morph_end,cam,light,p,
              tuple((frame,bits,mark) for (bone,frame),(bits,mark) in sorted(last.items()) if bone==b"Root"))

def make_fresh_owned_v1(base):
    """Independent new fixture, NOT reconstruction of the historical one."""
    from struct import pack
    old=base.pmx()
    need(sha256(old).hexdigest()=="a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411",
         "authored PMX dependency")
    # Replace only first source-model name pair; no loader or model edit.
    begin=b"PMX "+base.p("fB",2.,8)+bytes((0,0,4,4,4,4,4,4))
    pair=base.w("DTD Sections")*2
    at=len(begin)+len(pair)
    need(old.startswith(begin+pair),"reference PMX prefix")
    pmx=begin+base.w("DTD V1")*2+old[at:]
    def field(s,n):
        need(0<len(s)<n,"canonical input name")
        return s.ljust(n,b"\0")
    rows=[(b"Root",1,.125,0),(b"Root",5,.625,0),(b"Root",5,-.875,1),(b"Root",9,1.25,0)]
    out=HEADER+field(b"DTD V1",10)+pack("<I",len(rows))
    for name,frame,x,physics in rows:
        curve=bytearray(bytes((20,)*8+(107,)*8)*4)
        if physics:curve[2:4]=pack("<H",3939)
        out+=field(name,15)+pack("<I7f",frame,x,-0.,0.,0.,0.,0.,1.)+curve
    out+=pack("<I",1)+field(b"Lift",15)+pack("<If",8,.625)
    out+=pack("<II",0,0)
    v=inspect(out,sha256(out).hexdigest(),b"DTD V1")
    need((v.pre,v.bone_end,v.morph_end,v.after_camera,v.after_light,v.eof)==(44,488,515,519,523,523),"canonical offsets")
    need(v.root_last[1][0]==5 and v.root_last[1][1][0]==0xbf600000 and
         v.root_last[1][1][1]==0x80000000 and v.root_last[1][2]==1,"last-wins/signed bits")
    return pmx,out,v
