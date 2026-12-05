"""Independent byte verifier; offsets match DTD VMD loader, not encoder calls."""
from hashlib import sha256
import argparse, json, struct
from pathlib import Path

def need(x):
    if not x: raise ValueError('invalid owned VMD fixture')
def check(raw):
    need(len(raw)>=74)
    need(raw[:30]==b'Vocaloid Motion Data 0002\0\0\0\0\0')
    need(raw[30:50]==b'DTD CPU grid'+b'\0'*8)
    n=int.from_bytes(raw[50:54],'little');need(n in (5,12000))
    tail=54+111*n
    need(len(raw)==tail+20 and raw[tail:]==bytes(20))
    items=[]
    for i in range(n):
        at=54+111*i
        need(raw[at:at+15]==b'Root'+b'\0'*11)
        frame=int.from_bytes(raw[at+15:at+19],'little')
        pos=struct.unpack_from('<3f',raw,at+19)
        need(pos[1:]==(0.,0.))
        need(raw[at+31:at+47]==bytes(12)+bytes.fromhex('0000803f'))
        for ch in range(4):
            # The loader keeps four scalar first bytes of each 16-byte lane.
            ip=at+47+16*ch
            need(tuple(raw[ip+k] for k in (0,4,8,12))==(20,20,107,107))
            need(raw[ip:ip+16]==bytes((20,)*8+(107,)*8))
        need(raw[at+49:at+51]==bytes([20,20]) and int.from_bytes(raw[at+49:at+51],'little')!=3939)
        items.append((frame,pos[0]))
    if n==5:
        need(items==[(2,.125),(8,.25),(5,.5),(8,-.75),(11,.875)])
    else:
        need(all(frame==i and x==((i%289)-144)/128 for i,(frame,x) in enumerate(items,1)))
    return dict(bytes=len(raw),sha256=sha256(raw).hexdigest(),bone_keys=n,distinct_frames=len(set(x[0] for x in items)),
                first_frame=items[0][0],last_frame=items[-1][0],has_strict_ascending_order=n==12000)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('files',type=Path,nargs='+')
    args=p.parse_args()
    print(json.dumps({f.name:check(f.read_bytes()) for f in args.files},indent=2,sort_keys=True))
if __name__=='__main__':main()
