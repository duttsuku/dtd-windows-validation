"""Independent parser for exactly the authored one-offset grid, not general PMX."""
import hashlib
import struct


class BadFixture(ValueError): pass


class Reader:
    def __init__(self,b): self.b=b; self.p=0
    def take(self,n):
        if type(n) is not int or n<0 or self.p+n>len(self.b):
            raise BadFixture("truncated or unbounded record")
        v=self.b[self.p:self.p+n]; self.p+=n; return v
    def read(self,fmt):
        fmt="<"+fmt
        return struct.unpack(fmt,self.take(struct.calcsize(fmt)))
    def name(self):
        n,=self.read("i")
        if not 0<=n<=128 or n%2: raise BadFixture("invalid fixture text size")
        return self.take(n).decode("utf-16-le","strict")
    def expect(self,fmt,*want):
        if self.read(fmt)!=want: raise BadFixture("unexpected layout or fixture value")
    def names(self,*names):
        for n in names:
            if self.name()!=n: raise BadFixture("unexpected fixture text")


def parse(data):
    r=Reader(data)
    r.expect("4sfB8B",b"PMX ",2.,8,0,0,4,4,4,4,4,4)
    r.names("DTD CPU grid","DTD CPU grid","DTD-owned CPU fixture","DTD-owned CPU fixture")
    r.expect("i",24576)
    # Fixed-length BDEF1 in authored grid; independently check all vertex bone
    # selectors and their expected weight mode, not just skip that byte.
    for _ in range(24576):
        r.take(8*4); r.expect("Bi",0,0); r.take(4)
    indices=6*191*127
    r.expect("i",indices)
    r.take(indices*4)
    r.expect("ii",0,1); r.names("Grid","Grid");r.take(struct.calcsize("<11fB5fiiBBB"))
    r.names(""); r.expect("ii",indices,1);r.names("Root","Root")
    r.expect("3fiiH3f",0.,0.,0.,-1,0,30,0.,1.,0.)
    r.expect("i",2);r.names("ProbeDummy","ProbeDummy");r.expect("BBi",4,1,0)
    r.names("IdleProbe","IdleProbe"); r.expect("BBi",4,2,1)
    r.expect("i7f",0,.125,0.,0.,0.,0.,0.,1.)
    r.expect("i",1);r.names("Diagnostic","Diagnostic");r.expect("BiBiBi",0,2,0,0,1,1)
    r.expect("ii",0,0)
    if r.p!=len(data): raise BadFixture("trailing data")
    return {"sha256":hashlib.sha256(data).hexdigest(),"morph_index":1,"bone":0,"work_records":1}
