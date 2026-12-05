"""Verify authored effect menus and dialog-control contracts in linked resources."""
import argparse
from pathlib import Path
import re
import struct
from verify_linked_public_menus import parse

def entries(text,wanted_type):
    result={}
    for section in re.split(r"(?m)^  Type: ",text)[1:]:
        if not section.startswith(wanted_type+" ["): continue
        chunks=re.split(r"(?m)^    Name: \(ID (\d+)\) \[",section)
        for name,body in zip(chunks[1::2],chunks[2::2]):
            ident=int(name)
            m=re.findall(r"Language: \(ID (\d+)\)",body)
            if len(m)!=1 or ident in result: raise ValueError("ambiguous resource")
            h=re.findall(r"(?m)^\s*[A-Fa-f0-9]+: ([A-Fa-f0-9 ]+?)\s+\|",body)
            result[ident]=(int(m[0]),bytes.fromhex(" ".join(h)))
    return result

def dialog(data):
    ver,sign,_,_,style,count=struct.unpack_from("<HHIIIH",data)
    if (ver,sign)!=(1,0xffff):raise ValueError("not DIALOGEX")
    p=26
    def u16():
        nonlocal p
        n=struct.unpack_from("<H",data,p)[0];p+=2
        return n
    def value():
        origin=p
        x=u16()
        if x==0:return ""
        if x==0xffff:return u16()
        while u16():pass
        return data[origin:p-2].decode("utf-16le")
    menu=value()
    value();value()
    if style&0x40:
        for _ in range(3):u16()
        value()
    controls={}
    for _ in range(count):
        p=(p+3)&~3
        ident=struct.unpack_from("<I",data,p+20)[0]
        p+=24
        clazz=value();value()
        if u16()!=0 or ident in controls:raise ValueError("unexpected dialog extra or duplicate control")
        controls[ident]=clazz
    if p!=len(data):raise ValueError("unparsed dialog data")
    return menu,controls

def cmd(nodes):
    return [cmd(ch) if ch is not None else num for num,_,ch in nodes]

def verify(text):
    menus=entries(text,"MENU (ID 4)")
    dialogs=entries(text,"DIALOG (ID 5)")
    nested=[[40009,40010,0,40016,40017,0,40011],[40007,40012,40013,40008,0,40006],[40014,0,40028]]
    for id_,language in ((50101,1041),(50107,1033),(50109,1041),(50110,1033)):
        lang,blob=menus[id_]
        expected=nested if id_ in (50109,50110) else [40005,0,40006 if id_==50101 else 40020,40001,40022,0,40004,40002,0,40003]
        if lang!=language or cmd(parse(blob))!=expected:raise ValueError("effect menu command or language mismatch")
    for id_,expect in ((50105,{2,1001}),(50108,{1,2,1002,1003,1004,1005,1006,1007,1008,1011})):
        lang,blob=dialogs[id_]
        menu,controls=dialog(blob)
        if lang!=1041 or set(controls)!=expect or menu!=(50109 if id_==50108 else ""):
            raise ValueError("effect dialogue mismatch")
        if id_==50108 and (controls[1002],controls[1003])!=("SysTabControl32","SysListView32"):
            raise ValueError("effect dialog controls have wrong Win32 classes")

if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("dump",type=Path);a=ap.parse_args()
    verify(a.dump.read_text(encoding="utf-8"))
    print("PASS: 4 FX menus, both language IDs, 2 dialogs and 12 control IDs")
