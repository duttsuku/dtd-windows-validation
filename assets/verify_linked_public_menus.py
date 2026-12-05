"""Verify menu command IDs/positions and real UTF-16 captions in a PE resource dump."""
import argparse
import json
from pathlib import Path
import re
import struct

from generate_public_menus import GROUPS, generate

ROOT=Path(__file__).resolve().parent
FLAGS_POPUP=0x10
FLAGS_END=0x80
FLAGS_SEPARATOR=0x800

def parse(data):
    if struct.unpack_from("<HH",data)!=(0,0):
        raise ValueError("unexpected standard Windows menu template")
    pos=4

    def u16():
        nonlocal pos
        if pos+2>len(data): raise ValueError("truncated menu")
        n=struct.unpack_from("<H",data,pos)[0]
        pos+=2
        return n

    def text():
        offset=pos
        while u16(): pass
        return data[offset:pos-2].decode("utf-16le",errors="strict")

    def nodes(level):
        if level>3: raise ValueError("unexpected menu nesting")
        result=[]
        while True:
            flags=u16()
            pop=bool(flags&FLAGS_POPUP)
            id_=None if pop else u16()
            title=text()
            if pop:
                result.append((id_,title,nodes(level+1)))
            else:
                # LLVM and Microsoft resource tools can represent a separator as
                # an empty ID-zero standard item; either is inert at the same position.
                if id_==0 and (title or flags & ~(FLAGS_END|FLAGS_SEPARATOR)):
                    raise ValueError("unexpected selectable separator")
                result.append((id_,title,None))
            if flags&FLAGS_END: return result
    result=nodes(0)
    if pos!=len(data): raise ValueError("unexpected trailing menu data")
    return result

def linked(text):
    chunks=re.split(r"(?m)^  Type: ",text)
    parts=[c for c in chunks if c.startswith("MENU (ID 4) [")]
    if len(parts)!=1: raise ValueError("expected one menu resource table")
    parts=re.split(r"(?m)^    Name: (.*?) \[",parts[0])
    result={}
    for name,body in zip(parts[1::2],parts[2::2]):
        if name not in ("SAMPLE02","SAMPLE02E"): continue
        if name in result or body.count("Language: (ID 1041)")!=1:
            raise ValueError("missing menu language or duplicate menu")
        rows=re.findall(r"(?m)^\s*[A-Fa-f0-9]+: ([A-Fa-f0-9 ]+?)\s+\|",body)
        result[name]=parse(bytes.fromhex(" ".join(rows)))
    if set(result)!={"SAMPLE02","SAMPLE02E"}:
        raise ValueError("expected both public menu resources")
    return result

def verify(text):
    menus=linked(text)
    c=json.loads((ROOT/"menu-contract.json").read_text(encoding="utf-8"))
    source=generate()
    count=0
    for name,jp in (("SAMPLE02",True),("SAMPLE02E",False)):
        top=menus[name]
        if len(top)!=8: raise ValueError("expected eight menu groups")
        count=0
        def follow(ids,items):
            nonlocal count
            if len(ids)!=len(items): raise ValueError("command positions shifted")
            for spec,(num,title,children) in zip(ids,items):
                if isinstance(spec,list):
                    if num is not None or children is None: raise ValueError("expected submenu")
                    follow(spec,children)
                elif spec is None:
                    if num!=0 or title: raise ValueError("expected separator")
                else:
                    if num!=c["ids"][spec] or children is not None or not title:
                        raise ValueError(f"wrong menu command for {spec}")
                    if jp and title.isascii() and spec not in ("LOAD_ONI","TOGGLE_KINECT","ABOUT"):
                        # Some branded names may start in ASCII but must be natural Japanese.
                        raise ValueError("untranslated menu item")
                    if f'MENUITEM "{title}", {num}' not in source:
                        raise ValueError(f"linked caption differs for {spec}")
                    count+=1
        for i,(num,title,children) in enumerate(top):
            if num is not None or title!=GROUPS[i][int(jp)] or children is None:
                raise ValueError("top-level caption or command position changed")
            follow(c["out"][i],children)
    return count

if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("dump",type=Path)
    a=ap.parse_args()
    print(f"PASS: {verify(a.dump.read_text(encoding='utf-8'))} command IDs and positions in each compiled JP/EN menu")
