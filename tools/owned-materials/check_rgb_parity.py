#!/usr/bin/env python3
"""Full decoded RGB parity gate for three native F0 viewport captures; no FPS claim."""
import argparse
import json
from pathlib import Path
import struct

MAX_BMP=3840*2160*4+138


def require(test,message):
    if not test:
        raise ValueError(message)


def decode(bmp):
    require(54<=len(bmp)<=MAX_BMP and bmp[:2]==b"BM","invalid BMP")
    length,r1,r2,off=struct.unpack_from("<IHHI",bmp,2)
    head,w,height,planes,bits,comp=struct.unpack_from("<IiiHHI",bmp,14)
    require(length==len(bmp) and r1==r2==0 and head in (40,108,124) and off==14+head
            and bits in (24,32) and planes==1 and comp==0,"unpacked truecolor BMP required")
    h=abs(height)
    require(320<=w<=3840 and 175<=h<=2160 and 1<=w/h<=2.4,"unqualified viewport extent")
    pix=bits//8
    stride=(w*pix+3)&~3
    require(off+stride*h==len(bmp),"invalid BMP extent")
    result=bytearray(w*h*3)
    for y in range(h):
        s=off+(h-y-1 if height>0 else y)*stride
        e=s+w*pix
        t=y*w*3
        result[t:(y+1)*w*3:3]=bmp[s+2:e:pix]
        result[t+1:(y+1)*w*3:3]=bmp[s+1:e:pix]
        result[t+2:(y+1)*w*3:3]=bmp[s:e:pix]
    return w,h,result


def positive_far(w,h,rgb):
    hits=0
    xl,yl,xr,yr=w,h,-1,-1
    for y in range(h):
        row=memoryview(rgb)[y*w*3:(y+1)*w*3]
        for x in range(w):
            r,g,b=row[3*x:3*x+3]
            if r>=80 and b>=70 and r-g>=42 and b-g>=35:
                hits+=1
                xl,yl,xr,yr=min(x,xl),min(y,yl),max(x,xr),max(y,yr)
    require(hits>=1000 and min(xl,yl,w-1-xr,h-1-yr)>=max(12,int(min(w,h)*.035)),
            "far-plane witness absent, clipped, or obscured")
    bw,bh=xr-xl+1,yr-yl+1
    ew,eh=8*w/42,6*w/42
    require(hits/(bw*bh)>=.94 and abs(bw-ew)<=max(3,.075*ew) and abs(bh-eh)<=max(3,.075*eh) and
            abs((xl+xr)/2-(w-1)/2)<=max(3,.025*w) and
            abs((yl+yr)/2-(h-1)/2)<=max(3,.025*h),"scope is not fixed far F0 plane")
    return hits


def assess(a,b,c):
    w,h,aa=decode(a)
    wb,hb,bb=decode(b)
    wc,hc,cc=decode(c)
    require((w,h)==(wb,hb)==(wc,hc),"nonmatching viewport dimensions")
    require(aa==cc,"A1/A2 full RGB mismatch")
    require(aa==bb,"A/B full RGB mismatch")
    hits=positive_far(w,h,aa) # equal RGB implies identical positive witness for all arms.
    return {"schema":"DTD-public-opaque-128-split-rgb/1","fullViewportRgbEquality":True,
            "positiveFarF0Pixels":hits,"rgbPixelsCompared":w*h,"dimensions":[w,h],
            "imageSourceVerifiedHere":False,"displayedFpsMeasured":False}


def read(path):
    require(path.is_file() and not path.is_symlink() and 54<=path.stat().st_size<=MAX_BMP,
            "capture is not an eligible bounded file")
    return path.read_bytes()


def main():
    cli=argparse.ArgumentParser()
    cli.add_argument("captures",type=Path,nargs=3)
    a=cli.parse_args()
    try:
        # Byte-identical frames are the target, but files must be separate captures.
        stats=[p.stat() for p in a.captures]
        require(len({p.resolve() for p in a.captures})==3 and
                (not all(s.st_ino for s in stats) or len({(s.st_dev,s.st_ino) for s in stats})==3),
                "distinct native capture files required")
        print(json.dumps(assess(*(read(p) for p in a.captures)),sort_keys=True,separators=(",",":")))
    except (OSError,ValueError,struct.error) as e:
        msg=str(e) if type(e) is ValueError else "capture unreadable or malformed"
        print(json.dumps({"status":"unqualified","reason":msg},sort_keys=True))
        raise SystemExit(2)


if __name__=="__main__":
    main()
