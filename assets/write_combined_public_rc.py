"""Create a single rc source for the checked public render and UI fragments."""
import argparse
import hashlib
import json
from pathlib import Path

from stage_public_render import PUBLIC_FILES

UI = [(100,"ICON","app.ico"),(101,"BITMAP","sidebar_icon_sheet.bmp"),
      (102,"PNG","hud_sprites.png"),(114,"PNG","accessory_helper.png"),
      (115,"XFILE","axis.x"),(119,"BITMAP","playing_indicator.bmp")]

def header():
    return ["// Public DTD fragments only; do not combine with original .res.",
            "LANGUAGE 0x11, 0x01"]

def verify_paths(folder, names):
    if folder.is_symlink() or {p.name for p in folder.iterdir()} != set(names):
        raise ValueError("missing or unexpected public resource files")
    for name in names:
        p=folder/name
        if p.is_symlink() or not p.is_file():
            raise ValueError("unexpected public resource entry")

def write(root):
    render=root/"render"; ui=root/"ui"
    verify_paths(render, PUBLIC_FILES | {"public-render-manifest.json"})
    verify_paths(ui, {x[2] for x in UI})
    m=json.loads((render/"public-render-manifest.json").read_text(encoding="utf-8"))
    if m.get("flavor")!="public-temporary" or set(m.get("sha256",{}))!=PUBLIC_FILES:
        raise ValueError("expected public-render manifest")
    for name, h in m["sha256"].items():
        if hashlib.sha256((render/name).read_bytes()).hexdigest()!=h:
            raise ValueError("unexpected compiled input: "+name)
    data=header()
    data.extend(f'{i} {t} "ui/{n}"' for i,t,n in UI)
    data.extend(f'{i+103} PNG "render/toon{i:02}.png"' for i in range(11))
    data.extend(f'{i+115} RCDATA "render/skin_effect_sm{i}.fx"' for i in (2,3))
    with (root/"public-resources.rc").open("x",encoding="ascii",newline="\n") as f:
        f.write("\n".join(data)+"\n")

if __name__=="__main__":
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument("working_directory",type=Path)
    write(a.parse_args().working_directory)
