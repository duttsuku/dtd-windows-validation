"""Freeze diagnostic patch interiors using the already-exported UNMAPPED control only."""
import json,sys
from PIL import Image
from pathlib import Path
from collections import deque
root=Path(sys.argv[1])
p=root/"unmapped.png"
assert p.is_file() and not p.is_symlink()
with Image.open(p) as f:
    assert f.format=="PNG" and f.width*f.height<=2073600
    w,h=f.size; rgb=list(f.convert("RGB").getdata())
# No edited image is opened. Require two large, balanced, green stock model panels.
rem={y*w+x for y in range(h//5,4*h//5) for x in range(w//6,5*w//6)
     if (lambda p:p[1]>95 and p[1]-p[0]>45 and p[1]-p[2]>35)(rgb[y*w+x])}
components=[]
while rem:
    x=rem.pop();stack=[x];part={x}
    while stack:
        p=stack.pop()
        for n in (p-1,p+1,p-w,p+w):
            if n in rem:
                rem.remove(n);part.add(n);stack.append(n)
    if len(part)>=128: components.append(part)
assert len(components)==2
centres=sorted((sum(k%w for k in s)//len(s),sum(k//w for k in s)//len(s),s) for s in components)
assert .5<len(centres[0][2])/len(centres[1][2])<2
fields=[]
for x,y,s in centres:
    box=x-5,y-5,x+5,y+5
    assert all(yy*w+xx in s for yy in range(y-6,y+6) for xx in range(x-6,x+6))
    fields.append(box)
assert fields[0][2]<fields[1][0]
dest=root/"frozen-rois.json"
with dest.open("x",encoding="ascii") as f: json.dump({"left":fields[0],"right":fields[1]},f)
