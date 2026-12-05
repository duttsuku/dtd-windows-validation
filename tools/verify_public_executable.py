"""Check the final exe's embedded public assets against the authored staging pack."""
import argparse
from pathlib import Path
import struct
import pefile

def read_resource(pe):
    pe.parse_data_directories([pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_RESOURCE"]])
    result={}
    for t in pe.DIRECTORY_ENTRY_RESOURCE.entries:
        typ=t.id if t.name is None else str(t.name)
        for n in t.directory.entries:
            ident=n.id if n.name is None else str(n.name)
            for l in n.directory.entries:
                d=l.data.struct
                key=typ,ident,l.id
                if key in result: raise ValueError("duplicate PE resource")
                result[key]=pe.get_data(d.OffsetToData,d.Size)
    return result

def verify(infile,pack):
    expected={("PNG",103+i):f"render/toon{i:02}.png" for i in range(11)}
    expected.update({(10,115+i):f"render/skin_effect_sm{i}.fx" for i in (2,3)})
    expected.update({("PNG",102):"ui/hud_sprites.png",("PNG",114):"ui/accessory_helper.png",
                     ("XFILE",115):"ui/axis.x",(2,101):"ui/sidebar_icon_sheet.bmp",(2,119):"ui/playing_indicator.bmp"})
    pe=pefile.PE(str(infile),fast_load=True)
    rows=read_resource(pe)
    for (kind,i),path in expected.items():
        data=(pack/path).read_bytes()
        if kind==2:data=data[14:]
        if rows.get((kind,i,1041))!=data:raise ValueError(f"embedded resource mismatch: {path}")
    if rows.get((24,1,1033))!=(pack/"dtd-public.manifest").read_bytes():
        raise ValueError("wrong public manifest")
    if rows.get((10,52390,1033))!=struct.pack("<HHH",0x4454,0x4450,1):
        raise ValueError("wrong public build flavor")
    for group,file in ((100,"ui/app.ico"),(50104,"public-fx.ico")):
        a=[(l,p) for (k,n,l),p in rows.items() if k==14 and n==group]
        if len(a)!=1:raise ValueError("missing or ambiguous icon group")
        lang,g=a[0]
        ico=(pack/file).read_bytes()
        a,b,c=struct.unpack_from("<HHH",g)
        if (a,b,c)!=(0,1,6):raise ValueError("unexpected icon shape")
        for j in range(c):
            size,offset=struct.unpack_from("<II",ico,6+j*16+8)
            rid=struct.unpack_from("<H",g,6+j*14+12)[0]
            if rows.get((3,rid,lang))!=ico[offset:offset+size]:
                raise ValueError("embedded icon differs")
    for item in [(4,"SAMPLE02",1041),(4,"SAMPLE02E",1041),(4,50101,1041),(4,50107,1033),
                 (5,50105,1041),(5,50108,1041)]:
        if item not in rows:raise ValueError("expected public menu or FX dialog is absent")
    if any(k==5 and n not in (50105,50108) for (k,n,l) in rows):
        raise ValueError("unexpected host dialog embedded; cannot prove public assets are isolated")
    print("PASS: owned public rendering, UI, icons, app manifest and flavor marker")

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("exe",type=Path);p.add_argument("pack",type=Path)
    a=p.parse_args();verify(a.exe,a.pack)
