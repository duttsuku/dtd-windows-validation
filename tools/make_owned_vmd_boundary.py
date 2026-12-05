import hashlib,struct,sys
import public_grid_90f69a4 as base
P=lambda fn,*v:struct.pack('<'+fn,*v)
w=base.make_pmx(192)
root=base.text('Root')*2+P('3fiiH3f',0,0,0,-1,0,30,0,1,0)
assert w.endswith(P('i',1)+root+bytes(16))
wide='骨骨骨骨骨骨骨R'
child=base.text(wide)*2+P('3fiiH3f',0,1,0,0,0,30,0,1,0)
pmx=w[:-(len(root)+20)]+P('i',2)+root+child+bytes(16)
full=wide.encode('cp932')
lf=('骨R'.encode('cp932')+b'\nTAIL').ljust(15,b'\0')
assert full.hex()=='8d9c8d9c8d9c8d9c8d9c8d9c8d9c52' and len(full)==len(lf)==15
iv=bytearray(range(64));iv[2:4]=P('H',3939)
vmd=bytearray(b'Vocaloid Motion Data 0002'.ljust(30,b'\0')+b'DTD CPU grid'.ljust(20,b'\0')+P('I',12000))
for k in range(12000):
    if k==4:vmd+=full+P('I7f',5,.625,-0.,0.,-0.,0.,0.,1.)+iv
    else:vmd+=b'Root'.ljust(15,b'\0')+P('I7f',k+1,k/4096,0.,-0.,0.,0.,0.,1.)+bytes([20]*8+[107]*8)*4
vmd+=bytes(20)

from pathlib import Path
dst=Path(sys.argv[1])
assert len(pmx)==1590225 and hashlib.sha256(pmx).hexdigest()=="3a1063587d5061e97f1d2d31e930da8ab777f798b14e07947f26e9b1d6a9048d"
assert len(vmd)==1332074 and hashlib.sha256(vmd).hexdigest()=="b9cc7fb6d163e00b216d08843c60a7f83af5c092aa990e09bd467341c91e63cd"
dst.mkdir(exist_ok=False)
(dst/'vmd-boundary-model.pmx').write_bytes(pmx)
(dst/'vmd-packed-boundary.vmd').write_bytes(vmd)
