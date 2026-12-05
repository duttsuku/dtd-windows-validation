"""Bounded offline AMD64 PE RSDS proof; never outputs the embedded PDB path."""
import argparse, hashlib, json, struct, sys
from pathlib import Path

MAX_PE=512*1024*1024
def require(cond):
    if not cond: raise ValueError("invalid or ambiguous AMD64 CodeView record")
def peek(data,at,fmt):
    n=struct.calcsize(fmt)
    require(type(at) is int and 0<=at<=len(data)-n)
    return struct.unpack_from(fmt,data,at)
def attest(data):
    require(type(data) is bytes and 64<=len(data)<=MAX_PE and data[:2]==b"MZ")
    (p,)=peek(data,60,"<I")
    require(64<=p<=len(data)-24 and data[p:p+4]==b"PE\0\0")
    machine,sections,_,_,_,opt_len,_=peek(data,p+4,"<HHIIIHH")
    require(machine==0x8664 and 1<=sections<=96 and 168<=opt_len<=512)
    o=p+24
    require(o+opt_len+sections*40<=len(data) and peek(data,o,"<H")[0]==0x20b)
    image,headers=peek(data,o+56,"<II")
    directory_count=peek(data,o+108,"<I")[0]
    require(image>=headers>=o+opt_len+sections*40 and headers<=len(data) and directory_count>=7)
    debug_rva,debug_bytes=peek(data,o+112+6*8,"<II")
    require(debug_rva>0 and 28<=debug_bytes<=28*64 and debug_bytes%28==0)
    ranges=[]
    for j in range(sections):
        vs,va,rs,rp=peek(data,o+opt_len+40*j+8,"<IIII")
        require(va+max(vs,rs)<=image and rp+rs<=len(data) and (not rs or rp>=headers))
        if rs:ranges.append((va,rs,rp))
    def translate(rva,n):
        candidates=[raw+rva-va for va,size,raw in ranges if va<=rva and rva+n<=va+size]
        if 0<rva and rva+n<=headers:candidates.append(rva)
        require(len(candidates)==1)
        return candidates[0]
    a=translate(debug_rva,debug_bytes)
    records=[]
    for q in range(a,a+debug_bytes,28):
        _,_,_,_,typ,size,code_rva,raw=peek(data,q,"<IIHHIIII")
        # IMAGE_DEBUG_DIRECTORY: 2 DWORD, 2 WORD, 4 DWORD.
        if typ!=2: continue
        require(25<=size<=4096 and translate(code_rva,size)==raw and data[raw:raw+4]==b"RSDS")
        guid=data[raw+4:raw+20]
        age=peek(data,raw+20,"<I")[0]
        pdb=data[raw+24:raw+size]
        require(len(guid)==16 and guid!=bytes(16) and age>0 and b"\0" in pdb and pdb[0]!=0)
        records.append((guid.hex(),age))
    require(len(records)==1)
    g,age=records[0]
    return dict(machine="AMD64",exe_sha256=hashlib.sha256(data).hexdigest(),image_bytes=image,
                pdb_guid_bytes=g,pdb_age=age)
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("image",type=Path)
    try:
        with p.parse_args().image.open("rb") as f: out=attest(f.read(MAX_PE+1))
    except (ValueError,OSError):
        sys.exit("CodeView unverified; no symbol claim")
    print(json.dumps(out,separators=(",",":")))
