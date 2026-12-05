"""Draft DTD UI graphics. No inputs are read from original UI art."""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ACTIVE=(69,231,222,255)
GOLD=(255,202,83,255)
LIGHT=(229,241,246,255)
DARK=(17,34,53,255)
ICON_SIZES=((16,16),(32,32),(48,48),(64,64),(96,96),(128,128))

def asset_icon(path):
    ico=Image.new("RGBA",(192,192))
    d=ImageDraw.Draw(ico)
    d.rounded_rectangle((6,6,185,185),radius=42,fill=DARK,outline=ACTIVE,width=5)
    # A duck silhouette and a play triangle, rather than inherited MMD branding.
    d.ellipse((30,91,145,145),fill=GOLD)
    d.ellipse((91,53,143,105),fill=GOLD)
    d.polygon(((137,73),(162,83),(140,91)),fill=(255,125,87,255))
    d.ellipse((123,68,132,77),fill=DARK)
    d.polygon(((57,104),(57,134),(87,119)),fill=DARK)
    ico.save(path,format="ICO",sizes=ICON_SIZES)

def sidebar(path):
    im=Image.new("RGB",(55,22))
    d=ImageDraw.Draw(im)
    for y in (0,11):
        for c,color in enumerate(((145,161,179),(112,154,245),(69,231,222),(255,202,83))):
            x=c*11
            d.polygon(((x+5,y+1),(x+9,y+5),(x+5,y+9),(x+1,y+5)),fill=color)
            if y==11:
                d.point((x+5,y+5),fill=(255,255,255))
        # Win32 SRCAND mask preserves the original background outside the shape.
        d.rectangle((44,y,54,y+10),fill=(255,255,255))
        d.polygon(((49,y+1),(53,y+5),(49,y+9),(45,y+5)),fill=(0,0,0))
    im.save(path)

def playing(path):
    im=Image.new("RGB",(49,24),DARK[:3]); d=ImageDraw.Draw(im)
    d.rounded_rectangle((2,2,46,21),radius=5,outline=ACTIVE[:3],width=1)
    d.polygon(((10,6),(10,17),(20,11)),fill=GOLD[:3])
    d.line((25,9,38,9),fill=LIGHT[:3],width=2)
    d.line((25,14,35,14),fill=LIGHT[:3],width=2)
    im.save(path)

def draw_label(d,text,center,color,px=13):
    font=ImageFont.load_default(size=px)
    d.text(center,text,anchor="mm",font=font,fill=color)

def hud(path):
    im=Image.new("RGBA",(512,512))
    d=ImageDraw.Draw(im)
    # Atlas addresses are part of the viewport interface; artwork is new.
    # Left: three-column tool strips. Keep a one-pixel guard around each tile.
    rows={
        1:("X","Y","Z"),31:("Move","Rotate","Pick"),61:("X","Y","Z"),
        91:("Orbit","Pan","Zoom"),121:("X","Y","Z"),151:("X","Y","Z"),
        181:("RX","RY","RZ"),211:("Front","Side","Top"),241:("World",),
        271:("Local",),301:("View",),
    }
    for y,labels in rows.items():
        if len(labels)==1:
            d.rounded_rectangle((2,y+1,117,y+27),radius=5,fill=DARK,outline=ACTIVE,width=2)
            draw_label(d,labels[0],(60,y+14),LIGHT,14)
        else:
            for j,name in enumerate(labels):
                x=1+40*j
                d.rounded_rectangle((x+1,y+1,x+37,y+27),radius=5,fill=DARK,
                                    outline=GOLD if y in (1,121) else ACTIVE,width=2)
                draw_label(d,name,(x+19,y+14),LIGHT,10)
    # Centre column: distinct markers for every bone status/type tile.
    tile_bands=(0,18,36,54,72,90,108,126,144,162,180,198,216,234,252,270,288,306,324,342,360,378,396)
    for i,y in enumerate(tile_bands):
        color=(LIGHT,ACTIVE,GOLD)[(i//5)%3]
        if y==180:
            d.ellipse((240,y+2,252,y+14),outline=color,width=2)
            d.line((239,y+8,253,y+8),fill=color,width=1)
            d.line((246,y+1,246,y+15),fill=color,width=1)
        elif i%3==0:
            d.polygon(((246,y+2),(252,y+8),(246,y+14),(240,y+8)),fill=color,outline=DARK)
        elif i%3==1:
            d.ellipse((240,y+2,252,y+14),fill=color,outline=DARK,width=2)
        else:
            d.rectangle((241,y+3,251,y+13),fill=color,outline=DARK,width=2)
    # Right: translation arrows / rotation guides and their active states.
    for col in (0,1):
        for row in range(4):
            x,y=256+col*128,row*128
            color=ACTIVE if col==0 else GOLD
            if row<2:
                d.line((x+29,y+63,x+98,y+63),fill=color,width=4)
                d.polygon(((x+102,y+63),(x+87,y+53),(x+87,y+73)),fill=color)
                d.polygon(((x+25,y+63),(x+40,y+53),(x+40,y+73)),fill=color)
                d.line((x+63,y+32,x+63,y+95),fill=color,width=3)
            else:
                d.arc((x+25,y+25,x+102,y+102),40,325,fill=color,width=5)
                d.polygon(((x+96,y+39),(x+99,y+55),(x+85,y+50)),fill=color)
                d.ellipse((x+61,y+61,x+67,y+67),fill=LIGHT)
    im.save(path)

def helper(path):
    im=Image.new("RGBA",(32,32))
    d=ImageDraw.Draw(im)
    d.ellipse((4,4,27,27),outline=(255,255,255,150),width=2)
    d.line((4,15,27,15),fill=(255,255,255,110),width=1)
    d.line((15,4,15,27),fill=(255,255,255,110),width=1)
    im.save(path)


def axis_mesh(path):
    # Three authored arrows, each visible on two planes; no authored texture dependency.
    verts, faces, normals, slots = [], [], [], []
    # Coordinates along an axis and to the side of its shaft.
    profile=((0,-.035),(.73,-.035),(.73,-.12),(1,0),(.73,.12),(.73,.035),(0,.035))
    triangles=((0,1,5),(0,5,6),(2,3,4))
    for direction in range(3):
        for width_axis in ((direction+1)%3, (direction+2)%3):
            normal_axis=3-direction-width_axis
            for reflected in (False,True):
                base=len(verts)
                n=[0.,0.,0.]
                n[normal_axis]=1. if (width_axis-direction)%3==1 else -1.
                if reflected: n[normal_axis]*=-1.
                for along,side in profile:
                    p=[0.,0.,0.]
                    p[direction]=along*(1. if direction!=2 else -1.)
                    p[width_axis]=side
                    verts.append(tuple(p)); normals.append(tuple(n))
                for t in triangles:
                    f=tuple(base+i for i in (t[::-1] if reflected else t))
                    faces.append(f); slots.append(direction)

    def vec(items):
        return ",\n".join(";".join(f"{x:.5f}" for x in item)+";" for item in items)+";"
    def tri(items):
        return ",\n".join("3;"+",".join(map(str,item))+";" for item in items)+";"
    materials=[]
    for rgb in ((.94,.27,.34),(.25,.86,.63),(.34,.57,1.)):
        color=";".join(str(v) for v in rgb)
        materials.append(f"Material {{ {color};1.0;; 4.0; 0;0;0;; {color};; }}")
    body=("xof 0303txt 0032\nMesh DtdAxis {\n"
          +str(len(verts))+";\n"+vec(verts)+"\n"+str(len(faces))+";\n"+tri(faces)+"\n"
          +"MeshNormals {\n"+str(len(normals))+";\n"+vec(normals)+"\n"
          +str(len(faces))+";\n"+tri(faces)+"\n}\n"
          +"MeshMaterialList {\n3;\n"+str(len(slots))+";\n"+",".join(map(str,slots))+";;\n"
          +"\n".join(materials)+"\n}\n}\n")
    path.write_text(body,encoding="ascii")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("new_output",type=Path)
    loc=p.parse_args().new_output
    loc.mkdir(exist_ok=False)
    for name,draw in {
        "app.ico":asset_icon,"sidebar_icon_sheet.bmp":sidebar,"playing_indicator.bmp":playing,
        "hud_sprites.png":hud,"accessory_helper.png":helper,"axis.x":axis_mesh,
    }.items():
        draw(loc/name)
