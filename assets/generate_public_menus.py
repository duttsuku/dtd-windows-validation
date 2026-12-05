"""Author DTD's JP/EN menus from positional command contracts, without source menus."""
import argparse
import json
from pathlib import Path

ROOT=Path(__file__).resolve().parent
GROUPS=(("Project","プロジェクト"),("Edit","編集"),("Preview","表示"),
        ("Scene","シーン"),("Expressions","表情"),("Physics","物理演算"),
        ("Capture","キャプチャ"),("Help","ヘルプ"))
EN={
 "NEW_PROJECT":"New project", "OPEN_PROJECT":"Open project…", "SAVE_PROJECT_AS":"Save project as…",
 "LOAD_MOTION":"Import motion…", "SAVE_MOTION":"Export motion…", "RENDER_VIDEO":"Export video…",
 "RENDER_IMAGE":"Export image…", "LOAD_WAVE":"Load audio…", "TOGGLE_WAVE_ON_FRAME":"Show waveform",
 "TOGGLE_WAVE_DISABLED":"Mute audio", "NUMERIC_INPUT":"Edit selected values…",
 "TOGGLE_FULL_SCREEN":"Full screen", "FPS_UNLIMITED":"Unlimited FPS",
 "FPS_30":"Limit to 30 FPS", "FPS_60":"Limit to 60 FPS",
 "ABOUT":"About DTD", "ABOUT_PHYSICS":"About the physics engine",
 "PHYSICS_ON_OFF":"Physics follows keys", "TOGGLE_LOW_POWER":"Low power mode",
}

def quoted(s):
    if '"' in s or "\n" in s: raise ValueError("invalid menu label")
    return '"'+s+'"'

def generate():
    c=json.loads((ROOT/"menu-contract.json").read_text(encoding="utf-8"))
    if len(c["out"])!=len(GROUPS) or c["out"][2][28]!="TOGGLE_FULL_SCREEN" or not isinstance(c["out"][7][2],list):
        raise ValueError("host menu positional contract changed")
    lines=(ROOT/"menu-ja.tsv").read_text(encoding="utf-8").splitlines()
    jp=dict(row.split("\t",1) for row in lines)
    if len(jp)!=len(lines) or set(jp)!=set(c["ids"]): raise ValueError("Japanese labels not exhaustive")
    out=["#pragma code_page(65001)","LANGUAGE 0x11, 0x01"]
    for name,is_jp in (("SAMPLE02",True),("SAMPLE02E",False)):
        lang=1 if is_jp else 0
        out.extend([name+" MENU", "BEGIN"])
        def nodes(items, depth):
            pad="   "*depth
            for item in items:
                if item is None:
                    out.append(pad+"MENUITEM SEPARATOR")
                elif isinstance(item,list):
                    out.extend([pad+"POPUP "+quoted(("Model tools","モデル設定")[lang]), pad+"BEGIN"])
                    nodes(item,depth+1)
                    out.append(pad+"END")
                else:
                    label=jp[item] if is_jp else EN.get(item,item.replace("TOGGLE_","",1).replace("_"," ").capitalize())
                    out.append(pad+"MENUITEM "+quoted(label)+", "+str(c["ids"][item]))
        for (en,ja),group in zip(GROUPS,c["out"]):
            out.extend(["   POPUP "+quoted(ja if is_jp else en),"   BEGIN"])
            nodes(group,2)
            out.append("   END")
        out.append("END")
    return "\n".join(out)+"\n"

if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("new_script",type=Path)
    o=ap.parse_args().new_script
    with o.open("x",encoding="utf-8",newline="\n") as f:
        f.write(generate())
