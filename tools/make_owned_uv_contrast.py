#!/usr/bin/env python3
"""Generate separate authored UV-contrast variant; without --output only hashes."""
import argparse, hashlib, pathlib, sys
p=argparse.ArgumentParser()
p.add_argument("original_generator")
p.add_argument("--output",type=pathlib.Path)
a=p.parse_args()
src=pathlib.Path(a.original_generator).read_bytes() if a.original_generator!="-" else sys.stdin.buffer.read()
if hashlib.sha1(f"blob {len(src)}\0".encode()+src).hexdigest()!="34804e4fe7450f12f22ae09ff1155aab99fe2931":
    raise SystemExit("Expected exact original public UV fixture generator")
ns={"__name__":"fixture_data_only"};exec(compile(src,"verified-original-generator","exec"),ns)
pmx, stockfx=ns["pmx"](),ns["fx"]()
if hashlib.sha256(pmx).hexdigest()!="5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9" or hashlib.sha256(stockfx).hexdigest()!="cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852":
    raise SystemExit("Original fixture bytes changed")
old=b"    o.code = float3(uv1.x, uv2.y, uv1.w);"
if stockfx.count(old)!=1:raise SystemExit("Original shader geometry/UV anchor changed")
fx=stockfx.replace(old,b"    o.code = float3(1.0 - uv1.x, 1.0 - uv2.y, uv1.w);")
files={"model/UvContrastProbe.pmx":pmx,"effect/UvContrastProbe.fx":fx}
if a.output:
    a.output.mkdir(exist_ok=False)
    for rel,data in files.items():
        dest=a.output/rel
        dest.parent.mkdir(exist_ok=True)
        with dest.open("xb") as stream:stream.write(data)
for rel,data in files.items():print(rel,len(data),hashlib.sha256(data).hexdigest())
