#!/usr/bin/env python3
"""Strict owned pair byte/raster witness. Invoked after separate ordinary UI phases."""
from pathlib import Path
from PIL import Image
import hashlib, json, ntpath, re, sys

PMX='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
FX='cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852'
CAP=16*1024*1024
def need(x, why):
    if not x: raise ValueError(why)
def read(p, cap=CAP):
    need(not p.is_symlink() and p.is_file() and 0<p.stat().st_size<=cap,'owned_file')
    b=p.read_bytes()
    need(0<len(b)<=cap,'owned_bound')
    return b
def emm(b,model,fx):
    need(b.isascii() and not any(x<32 and x not in (10,13) for x in b),'emm_ascii')
    parts={}; section=None
    for l in b.decode('ascii').splitlines():
        if not l:continue
        if l in ('[Info]','[Object]','[Effect]'):
            need(l not in parts,'duplicate_section');section=l;parts[l]={};continue
        need(section is not None and ' = ' in l,'emm_line')
        k,v=l.split(' = ',1)
        need(k not in parts[section],'duplicate_row');parts[section][k]=v
    need(list(parts)==['[Info]','[Object]','[Effect]'] and parts['[Info]']=={'Version':'3'},'emm_sections')
    obj=parts['[Object]'];effect=parts['[Effect]']
    need(len(obj)==1,'emm_object_count')
    slot,path=next(iter(obj.items()))
    def path_exact(got,want):
        return re.fullmatch(r'[A-Za-z]:[\\/][ -~]+',got) and ntpath.normcase(ntpath.normpath(got))==ntpath.normcase(ntpath.normpath(want)) and '..' not in re.split(r'[\\/]',got)
    need(re.fullmatch(r'Pmd(?:0|[1-9][0-9]{0,2})',slot) and path_exact(path,model),'emm_object_identity')
    need(set(effect) in ({'Default',slot},{'Default',slot,slot+'.show'}) and effect['Default']=='none' and path_exact(effect[slot],fx)
         and effect.get(slot+'.show','true')=='true','emm_effect_identity')
def rgb(p):
    from io import BytesIO
    with Image.open(BytesIO(read(p))) as im:
        need(im.format=='PNG' and im.size==(640,360) and getattr(im,'n_frames',1)==1,'raster_shape')
        return im.convert('RGB').tobytes()
def mask(a,b):
    raw=bytearray(640*360)
    for j in range(len(raw)):
        i=j*3
        x,y,z=b[i:i+3]
        raw[j]=int(max(abs(x-159),abs(y-64),abs(z-191))<=3 and max(abs(x-a[i]),abs(y-a[i+1]),abs(z-a[i+2]))>=24)
    return raw
def solid(m):
    for y in range(353):
        pos=y*640
        for x in range(633):
            if m[pos+x:pos+x+8]==b'\1'*8 and all(m[pos+i*640+x:pos+i*640+x+8]==b'\1'*8 for i in range(1,8)):
                return True
    return False
def run(root):
    model=root/'model/UvColorProbe.pmx';fx=root/'effect/UvColorProbe.fx'
    need(not (model.with_suffix('.fx')).exists(),'adjacent_fx')
    need(hashlib.sha256(read(model)).hexdigest()==PMX and hashlib.sha256(read(fx)).hexdigest()==FX,'owned_assets')
    pair=root/'project'; p=read(pair/'positive.pmm'); neutral=read(root/'control/positive.pmm')
    need(p==neutral and p.startswith(b'Polygon Movie maker 0002') and not (root/'control/positive.emm').exists(),'pair_control')
    emm(read(pair/'positive.emm',32768),str(model),str(fx))
    renders=root/'renders'
    before,mapped,reopened,negative=[rgb(renders/(n+'.png')) for n in ('unmapped','mapped','reopened','negative')]
    # Capture exact restoration, not a weaker per-picture independent color count.
    need(before==negative and mapped==reopened,'same_pose_bookends')
    m=mask(before,mapped)
    need(sum(m)>=128 and solid(m),'right_authored_signature')
    return {'status':'owned_pair_file_and_raster_checks','exactMapping':True,
            'byteIdenticalNoSidecarControl':True,'right_signature_pixels':sum(m)}
if __name__=='__main__':
    try: print(json.dumps(run(Path(sys.argv[1])),separators=(',',':')))
    except (ValueError,OSError,KeyError,IndexError,Image.DecompressionBombError):
        print('{"status":"owned_pair_positive_not_qualified"}')
        raise SystemExit(2)
