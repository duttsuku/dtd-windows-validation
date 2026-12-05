"""Create two fully authored PMX scenes that exercise the same draw/material count."""
import argparse
import hashlib
import json
import struct
from pathlib import Path


def p(fmt,*values): return struct.pack("<"+fmt,*values)
def s(txt):
    b=txt.encode("utf-16le")
    return p("i",len(b))+b


def bmp(color):
    row=bytes((color[2],color[1],color[0]))*4
    data=row*4
    return p("2sIHHI",b"BM",len(data)+54,0,0,54)+p("IIIHHIIIIII",40,4,4,1,24,0,len(data),2835,2835,0,0)+data


def scene(cold,hot,tag):
    # Cold materials are processed in the same source order. PMX_Load calls LoadTextureShared per
    # material, hence both independent processes populate the same insertion order before hot uses.
    mats=cold+hot
    b=bytearray(b"PMX "+p("fB",2.,8)+bytes((0,0,4,4,4,4,4,4)))
    b+=s("DTD Texture Lab")*2+s("DTD-owned CPU fixture")*2+p("i",4*mats)
    for i in range(mats):
        x=((i%32)-15.5)*.30
        y=(i//32)*.30+5.0
        for dx,dy,u,v in ((-.13,-.13,0,0),(.13,-.13,1,0),(-.13,.13,0,1),(.13,.13,1,1)):
            b+=p("8fBif",x+dx,y+dy,0,0,0,-1,u,v,0,0,1)
    b+=p("i",6*mats)
    for i in range(mats):
        a=i*4
        b+=p("6i",a,a+3,a+1,a,a+2,a+3)
    # An identical color file per cold slot avoids introducing score changes
    # total bytes/render characteristics from choosing different hot slot orders.
    names=[f"tex/lookup-prefix-owned-{i:03}-{kind}.bmp" for i in range(cold) for kind in ("main","toon")]
    b+=p("i",len(names))+b"".join(map(s,names))+p("i",mats)
    for i in range(mats):
        j=i if i<cold else (0 if tag=="early" else cold-1)
        b+=s(f"Owned{i:04}")*2+p("11fB",1,1,1,1,0,0,0,1,.25,.25,.25,0)
        b+=p("5fiiBBi",0,0,0,1,0,2*j,-1,0,0,2*j+1)
        b+=s("")+p("i",6)
    b+=p("i",1)+s("Root")*2+p("3fiiH3f",0,0,0,-1,0,30,0,1,0)+bytes(16)
    return bytes(b),names


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("out",type=Path)
    ap.add_argument("--cold",type=int,choices=(16,48,96),default=48)
    ap.add_argument("--hot",type=int,choices=(48,192,384),default=192)
    v=ap.parse_args()
    v.out.mkdir()
    (v.out/"tex").mkdir()
    fixed={}
    for tag in ("early","late"):
        data,names=scene(v.cold,v.hot,tag)
        f=v.out/f"texture-{tag}.pmx"
        f.write_bytes(data)
        fixed[f.name]=hashlib.sha256(data).hexdigest()
    colors={"main":(39,224,85),"toon":(226,219,208)}
    for name in names:
        tag=name.rsplit("-",1)[-1].split(".")[0]
        (v.out/name).write_bytes(bmp(colors[tag]))
    info={"schema":1,"materials":{"cold":v.cold,"hot":v.hot},"texture_count":len(names),
          "files_sha256":fixed,"bmp_contents_sha256":{k:hashlib.sha256(bmp(c)).hexdigest() for k,c in colors.items()},
          "gate":"Require observed actual early/late main+toon lookup index, match effects-off draw/args/raster and material counts. Never infer insertion rank only from authored assets."}
    (v.out/"manifest.json").write_text(json.dumps(info,sort_keys=True,indent=2)+"\n")
if __name__=="__main__": main()
