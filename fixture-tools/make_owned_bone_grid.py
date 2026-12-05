"""Build a diagnostic-only derivative of the authored public CPU grid."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import struct


def pack(fmt, *values):
    return struct.pack("<"+fmt, *values)


def name(value):
    encoded=value.encode("utf-16-le")
    return pack("i",len(encoded))+encoded


def build(baseline):
    original=baseline.make_pmx(192)
    if not original.startswith(b"PMX "+pack("fB",2.,8)) or original[-16:]!=pack("4i",0,0,0,0):
        raise ValueError("owned base fixture no longer has the expected empty four sections")
    # Keep original vertices, faces, material and single Root bone byte-for-byte.
    # Index 0 is empty (some MMD UI operations reserve it); index 1 is the sole
    # direct bone morph, with one nonzero translational offset and identity rotation.
    empty=name("ProbeDummy")+name("ProbeDummy")+pack("BBi",4,1,0)
    direct=name("IdleProbe")+name("IdleProbe")+pack("BBi",4,2,1)+pack("i7f",0,.125,0,0,0,0,0,1)
    # One ordinary display group references the Root bone and the usable morph.
    display=name("Diagnostic")+name("Diagnostic")+pack("Bi",0,2)+pack("BiBi",0,0,1,1)
    return original[:-16]+pack("i",2)+empty+direct+pack("i",1)+display+pack("2i",0,0)


def main():
    p=argparse.ArgumentParser()
    p.add_argument("baseline",type=Path)
    p.add_argument("output",type=Path)
    a=p.parse_args()
    spec=importlib.util.spec_from_file_location("public_fixture_baseline",a.baseline)
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    pmx=build(module)
    vmd=module.make_vmd()
    a.output.mkdir(parents=True,exist_ok=False)
    docs={"fixture_scope":"owned public diagnostic grid; no rigids",
          "morph_index":1,"morph_type":2,"bone_index":0,"direct_offsets":1,
          "pmx_sha256":hashlib.sha256(pmx).hexdigest(),"vmd_sha256":hashlib.sha256(vmd).hexdigest()}
    (a.output/"owned-idle-bone-24576.pmx").write_bytes(pmx)
    (a.output/"shared-loop.vmd").write_bytes(vmd)
    (a.output/"fixture-manifest.json").write_text(json.dumps(docs,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(docs))

if __name__=="__main__":
    main()
