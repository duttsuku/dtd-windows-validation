#!/usr/bin/env python3
"""Create a matched opaque material-batching contrast from the pinned public R3 recipe."""
import argparse
import hashlib
import json
from pathlib import Path
import struct

R3_COMMIT="2c05c51549b7f1cb6e2608b57904232cbd0aafe6"
R3_RECIPE_SHA="0308c8dbefb49ecbf538bd1d9a3215af6759ab0c8719bc109047166b85e15cbb"
R3_MODEL_SHA="44c5ff59240774542e30a65f0d607f237477f4418445f65b7f11045893b1eb3d"
R3_MOTION_SHA="f4a766b287b331cdbb344d348b2155d4f46ed5bced35af728e29e95e33465c50"
R3_FAR_SHA="31fc49dc9c61d9ae97e700743b736fd0687529a66e4c0d72858896d9cbcb5129"
NAME="DTD Coverage Rig"
PARTS=128
N_VERTICES=16384
N_TRIANGLES=32258


def digest(blob):
    return hashlib.sha256(blob).hexdigest()


def need(ok,msg):
    if not ok:
        raise ValueError(msg)


class Reader:
    def __init__(self, blob):
        self.blob = blob
        self.pos = 0
    def take(self,n):
        need(0<=n<=len(self.blob)-self.pos,"truncated PMX")
        old=self.pos
        self.pos += n
        return self.blob[old:self.pos]
    def read(self,fmt):
        s=struct.Struct("<"+fmt)
        return s.unpack(self.take(s.size))
    def text(self):
        n,=self.read("I")
        need(n<=256 and n%2==0,"string extent")
        return self.take(n).decode("utf-16le","strict")


def inspect_pmx(blob):
    r=Reader(blob)
    need(r.take(17)==b"PMX "+struct.pack("<fB",2,8)+bytes([0,0,4,4,4,4,4,4]),"exact model type")
    need([r.text() for _ in range(4)]==[NAME,NAME,"Owned projection grid","Owned projection grid"],"exact model name")
    nv,=r.read("I")
    need(nv==N_VERTICES,"exact vertex count")
    r.take(nv*41) # exact R3 format: pos/normal/UV + BDEF1 type & bone + edge scale
    idx,=r.read("I")
    need(idx==3*N_TRIANGLES,"exact triangle count")
    r.take(idx*4)
    textures,=r.read("I")
    need(textures==0,"no texture table")
    pos=r.pos
    nm,=r.read("I")
    need(nm in (1,PARTS),"unexpected material count")
    static,counts=[],[]
    for _ in range(nm):
        begin=r.pos
        need(r.text()==r.text()=="Coverage Matte","identical material name")
        params=r.read("11fB")
        need(params[3]==1 and params[-1]==1,"opaque, double sided, no edge or self-shadow flags")
        edge=r.read("5fiiBBB")
        need(edge==(0,0,0,1,0,-1,-1,0,1,0) and r.text()=="","no sphere/edge or extra metadata")
        static.append(blob[begin:r.pos])
        face,=r.read("I")
        need(face%3==0 and 3<=face<=idx,"invalid contiguous face partition")
        counts.append(face)
    need(sum(counts)==idx and all(m==static[0] for m in static),"partition totals or material values differ")
    tail=blob[r.pos:]
    need(tail and tail.endswith(b"\0"*16),"missing original non-renderer payload")
    return blob[:pos], static[0], tuple(counts), tail


def expected(parts=PARTS):
    q,r=divmod(N_TRIANGLES,parts)
    return tuple(3*(q+(i<r)) for i in range(parts))


def split(one):
    need(digest(one)==R3_MODEL_SHA,"not the approved R3 generated rig")
    prefix,material,counts,tail=inspect_pmx(one)
    need(counts==(N_TRIANGLES*3,),"base not monolithic")
    other=prefix+struct.pack("<I",PARTS)+b"".join(
        material+struct.pack("<I",n) for n in expected())+tail
    verify_pair(one,other)
    return other


def verify_pair(one,other):
    need(digest(one)==R3_MODEL_SHA,"not exact A")
    a,b=inspect_pmx(one),inspect_pmx(other)
    need(a[0]==b[0] and a[1]==b[1] and a[3]==b[3],"changed non-partition bytes")
    need(a[2]==(N_TRIANGLES*3,) and b[2]==expected(),"partition order or count changed")
    # Exact byte reconstruction independent of the sampled visual representation.
    need(b[0]+struct.pack("<I",1)+b[1]+struct.pack("<I",sum(b[2]))+b[3]==one,
         "B cannot reconstruct A by collapsing materials")


def public_recipe(path):
    with path.open("rb") as file:
        raw=file.read(8193)
    need(len(raw)<=8192,"not a fixed recipe")
    raw=raw.replace(b"\r\n",b"\n")
    need(digest(raw)==R3_RECIPE_SHA,"wrong public R3 recipe SHA")
    ns={"__name__":"owned_public_r3_pinned_source"}
    exec(compile(raw,"<pinned-public-R3>", "exec"),ns)
    base=ns["rig"]()
    motion=ns["motion"]()
    far=ns["camera"](ns["FAR"])
    need(digest(motion)==R3_MOTION_SHA and motion[30:50]==NAME.encode("ascii").ljust(20,b"\0"),
         "wrong root VMD or model")
    need(digest(far)==R3_FAR_SHA and far[30:43]==bytes.fromhex("834a8381838981458fc696be00"),
         "wrong native camera VMD")
    return {"CoverageOne.pmx":base, "CoverageSplit128.pmx":split(base),
            "CoverageMotion.vmd":motion, "CoverageFar.vmd":far}


def main():
    p=argparse.ArgumentParser()
    p.add_argument("public_r3_recipe", type=Path)
    p.add_argument("new_output_dir", type=Path)
    a=p.parse_args()
    blobs=public_recipe(a.public_r3_recipe)
    manifest={"schema":"DTD-public-opaque-128-split/1","publicR3Commit":R3_COMMIT,
              "modelName":NAME,"vertices":N_VERTICES,"triangles":N_TRIANGLES,
              "materialRecords":[1,PARTS],"indexPartition128":list(expected()),
              "nativeSubmissionsInferred":False,"files":{k:{"bytes":len(v),"sha256":digest(v)}
               for k,v in sorted(blobs.items())}}
    blobs["manifest.json"]=(json.dumps(manifest,indent=2,sort_keys=True)+"\n").encode("ascii")
    a.new_output_dir.mkdir(exist_ok=False)
    for name,blob in blobs.items():
        with (a.new_output_dir/name).open("xb") as out:
            out.write(blob)


if __name__=="__main__":
    main()
