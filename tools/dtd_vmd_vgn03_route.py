"""Held VGN03 route-only reducer. No native Undo / timing claim, no I/O."""
from dataclasses import dataclass
from hashlib import sha256
from struct import Struct, unpack_from
from typing import Optional
import re

WIRE=Struct("<8s32s32s10I9q3I4q")
MAGIC=b"DTDVGN03"
FOOTER=b"DTDVGEND"
UNKNOWN=(1<<32)-1
HEX64=re.compile(r"[0-9a-f]{64}\Z")
NONCE=re.compile(r"[0-9a-f]{32}\Z")
PINS={
    "A":"4a730aeb1fbe02e8999c8678b232a8ec885aec3853ed956c9a3792b2850b602f",
    "B":"a8ab1a5f78a28ebefa3b83cb5e7fc6936911caacb5b45bc59559d55be439fb94",
    "F":"a9517274e8ef3bccb8133d55e517221b91900c36a95248b8f118e930f35760f6",
}
# immutable externally preregistered recipe, not selected by receipt contents
CONFIG={
    "a-stock":("A",0,None,0),
    "a-whole":("A",1,"A",0),
    "b-stock":("B",0,None,0),
    "b-whole":("B",1,"B",0),
    "full15-stock":("F",0,None,0),
    "full15-whole-denied":("F",1,"F",9),
    "a-wrong-authorized-hash":("A",1,"B",8),
}
class Rejected(ValueError): pass
def require(ok,tag):
    if not ok: raise Rejected(tag)
def integer(x,lo,hi):
    return type(x) is int and lo<=x<=hi

@dataclass(frozen=True)
class Binding:
    """Trusted outer action envelope: not inferred from the route tape."""
    nonce:str
    pid:int
    tid:int
    birth_100ns:int
    hz:int
    action_begin:int
    action_end:int
    vmd_before:str
    vmd_after:str
    pe_before:str
    pe_after:str
    configured_candidate_sha:Optional[str]

@dataclass(frozen=True)
class FixtureShape:
    size:int
    bone_count:int
    morph_count:int
    display_count:int
    ik_count:int
    bone_end:int
    morph_end:int
    display_begin:int
    eof:int
    full_width_ordinals:tuple

def measure_fixture(raw):
    """Independent actual source layout walker; consumes only known buffers."""
    require(type(raw) is bytes and len(raw)==1285,"fixture length")
    at=0
    def take(n):
        nonlocal at
        require(n>=0 and n<=len(raw)-at,"fixture short read")
        begin=at;at+=n
        return raw[begin:at]
    def u32():
        return unpack_from("<I",take(4))[0]
    require(take(30)==b"Vocaloid Motion Data 0002".ljust(30,b"\0"), "fixture header")
    prefix=take(20)
    require(prefix.rstrip(b"\0")==b"DTD Sections","fixture model")
    records=u32()
    require(records==9,"fixture bone count")
    full=[]
    for k in range(records):
        r=take(111);name=r[:15]
        if b"\0" not in name and b"\n" not in name:full.append(k)
    bone_end=at
    morphs=u32();require(morphs==4,"fixture morph count")
    for _ in range(morphs):take(23)
    morph_end=at
    require(tuple(u32() for _ in range(3))==(0,0,0),"fixture unsupported globals")
    displays=u32();require(displays==4,"fixture display count")
    display_begin=at
    total_ik=0
    for _ in range(displays):
        take(5)
        count=u32();require(count==1,"fixture IK count")
        total_ik+=count
        for _ in range(count):take(21)
    eof=at
    require((54,bone_end,morph_end,display_begin,eof)==(54,1053,1149,1165,len(raw)),"fixture offsets")
    require(total_ik==4,"fixture total IK")
    return FixtureShape(len(raw),records,morphs,displays,total_ik,bone_end,morph_end,
                        display_begin,eof,tuple(full))

def validate(case, tape, fixture_bytes, b):
    require(type(case) is str and case in CONFIG,"case")
    label,expected_mode,configured_label,expected_reason=CONFIG[case]
    expected_digest=PINS[label]
    require(type(b) is Binding,"outer envelope")
    require(type(b.nonce) is str and NONCE.fullmatch(b.nonce) is not None and
            b.nonce!="0"*32,"outer nonce")
    require(integer(b.pid,1,UNKNOWN) and integer(b.tid,1,UNKNOWN) and
            integer(b.birth_100ns,1,(1<<63)-1) and integer(b.hz,1000,10**10) and
            integer(b.action_begin,1,(1<<63)-1) and integer(b.action_end,1,(1<<63)-1) and
            0<b.action_end-b.action_begin<=120*b.hz,"outer provenance")
    require(type(b.pe_before) is str and HEX64.fullmatch(b.pe_before) is not None and
            b.pe_before==b.pe_after and b.vmd_before==b.vmd_after==expected_digest,"outer immutable inputs")
    configured=PINS[configured_label] if configured_label is not None else None
    require(b.configured_candidate_sha==configured,"outer requested auth")
    shape=measure_fixture(fixture_bytes)
    require(sha256(fixture_bytes).hexdigest()==expected_digest,"independent fixture SHA")
    require(shape.full_width_ordinals==((7,) if label=="F" else ()),"fixture full-width shape")
    require(type(tape) is bytes and len(tape)==WIRE.size+len(FOOTER) and
            tape[WIRE.size:]==FOOTER,"receipt seal")
    (magic,nonce,digest,pid,tid,req,prep,eng,reason,ordinal,declared,decoded,nbytes,
     hz,q0,q1,initial,post_prep,post_commit,bone_end,closing,size,
     morphs,displays,ik,log_bone,log_morph,log_disp,log_eof)=WIRE.unpack_from(tape)
    require((magic,nonce,digest,pid,tid,hz)==(MAGIC,b.nonce.encode(),bytes.fromhex(expected_digest),
            b.pid,b.tid,b.hz),"receipt identity")
    require(b.action_begin<=q0<q1<=b.action_end,"receipt action containment")
    on=bool(expected_mode and not expected_reason)
    expected_ordinal=7 if expected_reason==9 else UNKNOWN
    require((req,prep,eng,reason,ordinal,declared,decoded,nbytes)==
            (expected_mode,int(on),int(on),expected_reason,expected_ordinal,shape.bone_count,
             shape.bone_count if on else 0,shape.size if expected_mode else 0),"receipt route")
    require((initial,post_prep,post_commit,bone_end,closing,size)==
            (54,54,shape.eof if on else 54,shape.eof if on else shape.bone_end,
             shape.eof,shape.size),"physical cursor")
    logical=(shape.bone_end,shape.morph_end,shape.display_begin,shape.eof) if on else (-1,)*4
    counts=(shape.morph_count,shape.display_count,shape.ik_count) if on else (0,0,0)
    require((log_bone,log_morph,log_disp,log_eof)==logical and (morphs,displays,ik)==counts,
            "logical cursor/counts")
    return {"route":"whole_image" if on else "unchanged_stock",
            "typed_decline":expected_reason,
            "native_history":"not_qualified_by_vgn03",
            "performance":"not_qualified_by_vgn03"}
