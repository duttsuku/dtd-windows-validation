"""Independent strict reader for these authored texture-free PMX 2.0 grids."""
import argparse,hashlib,json,struct
from pathlib import Path

class Read:
    def __init__(self,b):self.b=b;self.at=0
    def raw(self,n):
        if n<0 or n>len(self.b)-self.at:raise ValueError("truncated fixture")
        out=self.b[self.at:self.at+n];self.at+=n;return out
    def read(self,fmt):
        fmt="<"+fmt
        return struct.unpack(fmt,self.raw(struct.calcsize(fmt)))
    def integer(self):
        return self.read("i")[0]
    def name(self):
        return self.raw(self.integer()).decode('utf-16-le')

def inspect(data):
    r=Read(data)
    assert r.raw(4)==b"PMX " and r.read("fB")==(2.,8)
    h=r.raw(8)
    assert h[0]==0 and h[2:]==bytes([4]*6) and 1<=h[1]<=4
    for _ in range(4):r.name()
    n=r.integer()
    assert 1<=n<=24576
    verts=[]
    for _ in range(n):
        a=r.raw(32);aux=r.raw(16*h[1])
        assert r.read("Bi")== (0,0)
        assert r.read("f")==(1.,)
        verts.append([a[24:32]]+[aux[i*16:(i+1)*16] for i in range(h[1])])
    count=r.integer()
    assert count>0 and count%3==0
    for _ in range(count):assert 0<=r.integer()<n
    assert r.read("ii")== (0,1)
    r.name();r.name()
    r.raw(45+20)
    assert r.read("iiBBB")==(-1,-1,0,1,0)
    assert r.name()==""
    assert r.read("ii")== (count,1)
    r.name();r.name()
    assert r.read("3fiiH3f")== (0.,0.,0.,-1,0,30,0.,1.,0.)
    m=r.integer()
    assert 0<=m<=65536
    morph_lists=[[] for _ in range(5)]
    for k in range(m):
        assert r.name()==r.name()
        panel,typ,nentries=r.read("BBi")
        assert 0<=panel<=4 and 3<=typ<=3+h[1] and 0<=nentries<=200000
        arr=[]
        for i in range(nentries):
            v=r.integer()
            assert 0<=v<n
            r.raw(16)
            arr.append(v)
        morph_lists[typ-3].append(arr)
    assert r.read("iii")== (0,0,0) and r.at==len(data)
    offered=[];counted=[];hashes=[]
    for fam,entries in enumerate(morph_lists):
        offered.append(sum(map(len,entries)))
        lowest={}
        for i in range(len(entries)-1,-1,-1):
            lowest.update({v:i for v in entries[i]})
        keep=[v for i,line in enumerate(entries) for v in line if lowest[v]==i]
        counted.append(len(keep))
        out=hashlib.sha256()
        for v in keep:out.update(struct.pack('<i',v)+verts[v][fam])
        hashes.append(out.hexdigest())
    return dict(pmx_sha256=hashlib.sha256(data).hexdigest(),bytes=len(data),vertex_count=n,
                additional_uv=h[1],morph_count=m,offered=offered,restore_counts=counted,defined_restore_sha256=hashes)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('fixtures',nargs='+',type=Path)
    args=p.parse_args()
    print(json.dumps({f.name:inspect(f.read_bytes()) for f in args.fixtures},indent=2,sort_keys=True))
if __name__=='__main__':main()
