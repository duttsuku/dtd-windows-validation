"""Owned native code-identity binder. Fails closed; output never includes image paths, IPs, names or IDs."""
import bisect, hashlib, json, os, re, struct, sys
from pathlib import Path

PIDS=2**32-1
ADDR=2**64-1
MAX_IMAGE=128*1024*1024
MODS={'vcomp140.dll':'vcomp','d3d10warp.dll':'warp','d3d12warp.dll':'warp','d3d9.dll':'dx9',
      'd3d9on12.dll':'dx9','ntdll.dll':'ntdll','mikudancestudio.exe':'dtd','dxgi.dll':'dxgi',
      'd3d11.dll':'d3d11','d3d12.dll':'d3d12','kernelbase.dll':'other','kernel32.dll':'other'}
CATEGORIES=sorted(set(MODS.values())|{'unknown'})
QUALITY=('exact_export_entry','unwind_range_only','executable_only','unknown')
def req(x):
    if not x:raise ValueError
def integer(x,hi=ADDR):
    req(type(x) is int and 0<x<=hi)
    return x
def obj(pairs):
    d={}
    for k,v in pairs:req(k not in d);d[k]=v
    return d
class PE:
    def __init__(self,b):
        self.data=b; self.sha=hashlib.sha256(b).hexdigest()
        req(64<=len(b)<=MAX_IMAGE and b[:2]==b'MZ')
        at=self.get(60,'<I')[0]; req(b[at:at+4]==b'PE\0\0')
        machine,n,_,_,_,opt,_=self.get(at+4,'<HHIIIHH')
        o=at+24
        req(machine==0x8664 and 1<=n<=96 and 144<=opt<=512 and self.get(o,'<H')[0]==0x20b)
        self.size,head=self.get(o+56,'<II')
        req(o+opt+n*40<=head<=len(b) and self.size>=head and self.get(o+108,'<I')[0]>=4)
        self.sec=[]
        for i in range(n):
            q=o+opt+40*i
            vs,va,rs,rp=self.get(q+8,'<IIII')
            flags=self.get(q+36,'<I')[0]
            req(va and va+max(vs,rs)<=self.size and rp+rs<=len(b) and (not rs or rp>=head))
            self.sec.append((va,max(vs,rs),rp,rs,bool(flags&0x20000000)))
        self.sec.sort()
        req(all(a[0]+a[1]<=b[0] for a,b in zip(self.sec,self.sec[1:])))
        ex=self.get(o+112,'<II'); exc=self.get(o+112+3*8,'<II')
        self.exports=set()
        if ex!=(0,0):
            r,n=ex;req(n>=40)
            raw=self.off(r,40)
            *_,nfn,nnm,fn,nm,ordinals=self.get(raw,'<IIHHIIIIIII')
            req(nfn<=65536 and nnm<=65536 and (nfn or not nnm))
            if nnm:
                self.off(nm,nnm*4)
                start=self.off(ordinals,nnm*2);array=self.off(fn,nfn*4)
                for i in range(nnm):
                    idx=self.get(start+2*i,'<H')[0];req(idx<nfn)
                    addr=self.get(array+4*idx,'<I')[0]
                    if addr and not r<=addr<r+n and self.code(addr):
                        self.exports.add(addr)
        self.ranges=[]
        if exc!=(0,0):
            r,n=exc;req(n and n%12==0 and n//12<=150000)
            raw=self.off(r,n)
            for i in range(raw,raw+n,12):
                lo,hi,unwind=self.get(i,'<III')
                if lo==hi==unwind==0:continue # linker zero padding
                req(lo<hi and self.code(lo,hi-lo) and unwind and unwind<self.size)
                self.ranges.append((lo,hi))
        self.ranges.sort()
        req(all(a[1]<=b[0] for a,b in zip(self.ranges,self.ranges[1:])))
    def get(self,at,fmt):
        req(0<=at<=len(self.data)-struct.calcsize(fmt))
        return struct.unpack_from(fmt,self.data,at)
    def off(self,r,n):
        a=[raw+(r-v) for v,_,raw,size,_ in self.sec if v<=r and r+n<=v+size]
        req(len(a)==1)
        return a[0]
    def code(self,r,n=1):
        return any(x and v<=r and r+n<=v+size for v,size,_,_,x in self.sec)
    def quality(self,r,caller=False):
        # Caller frames are return addresses. Using pc-1 disambiguates exact
        # function/section boundaries, without pretending it is a call opcode.
        if not self.code(r):return 'unknown'
        if not caller and r in self.exports:return 'exact_export_entry'
        i=bisect.bisect_right(self.ranges,(r,self.size))-1
        if i>=0 and r<self.ranges[i][1]:return 'unwind_range_only'
        return 'executable_only'

def load_modules(m,path):
    req(type(m['modules']) is list and 1<=len(m['modules'])<=len(MODS))
    names=set(); mods=[]
    for x in m['modules']:
        req(type(x) is dict and x.keys()=={'image','attestation','before','after','load','unloaded','pe_key'})
        name=x['image'];req(name in MODS and name not in names and x['pe_key']==name)
        names.add(name)
        req(x['attestation']==('pinned_dtd' if name=='mikudancestudio.exe' else 'microsoft_signed'))
        pre,post=x['before'],x['after']
        req(type(pre) is list and len(pre)==3 and pre==post)
        base,size,digest=pre;integer(base);integer(size,MAX_IMAGE);req(base+size<=ADDR)
        req(type(digest) is str and re.fullmatch(r'[a-f0-9]{64}',digest))
        loc=path/(name+'.pe')
        req(not loc.is_symlink() and loc.is_file() and loc.resolve().parent==path.resolve() and
            64<=loc.stat().st_size<=MAX_IMAGE)
        pe=PE(loc.read_bytes());req(pe.sha==digest and pe.size==size)
        if m['source']=='etw_raw_stack':
            load=x['load'];req(type(load) is list and len(load)==4)
            ft,pid,lb,ls=load
            req(integer(ft)<m['phase'][0] and integer(pid,PIDS)==m['pid'] and
                integer(lb)==base and integer(ls)==size and x['unloaded'] is False)
        else:req(x['load'] is None and x['unloaded'] is None)
        mods.append((base,base+size,MODS[name],pe))
    req('mikudancestudio.exe' in names)
    mods.sort()
    req(all(a[1]<=b[0] for a,b in zip(mods,mods[1:])))
    return mods

def bind(m, rows, path):
    req(type(m) is dict and m.keys()=={'schema','source','pid','birth','epoch','phase','modules','frames_sha256'})
    req(type(m['schema']) is int and m['schema']==1 and m['source'] in ('etw_raw_stack','pss_rip'))
    pid=integer(m['pid'],PIDS);birth=integer(m['birth']);req(m['epoch']=='verified_unchanged')
    a,b=map(integer,m['phase']);req(a<b)
    mods=load_modules(m,path)
    leafs=dict.fromkeys(CATEGORIES,0);callers=dict.fromkeys(CATEGORIES,0)
    lp=dict.fromkeys(QUALITY,0);cp=dict.fromkeys(QUALITY,0)
    def oner(ip,caller=False):
        if caller: ip-=1
        for lo,hi,group,pe in mods:
            if lo<=ip<hi:
                q=pe.quality(ip-lo,caller)
                break
        else:return 'unknown','unknown'
        return (group,q) if q!='unknown' else ('unknown','unknown')
    seen=set()
    for r in rows:
        req(type(r) is dict and r.keys()=={'kind','pid','process_birth','tgen','qpc','frames','exact_join'})
        req(r['kind']==m['source'] and integer(r['pid'],PIDS)==pid and integer(r['process_birth'])==birth)
        generation=integer(r['tgen']);q=integer(r['qpc']);req(a<=q<b and (generation,q) not in seen)
        seen.add((generation,q));req(len(seen)<=100000)
        pcs=r['frames']
        req(type(pcs) is list and 1<=len(pcs)<=192 and (len(pcs)==1 if m['source']=='pss_rip' else r['exact_join'] is True))
        group,qual=oner(integer(pcs[0]));leafs[group]+=1;lp[qual]+=1
        per=set()
        for ip in pcs[1:]:
            group,qual=oner(integer(ip),True);per.add(group);cp[qual]+=1
        for group in per:callers[group]+=1
    req(seen)
    return {'status':'owned_execution_frame_counts','source':m['source'],'observations':len(seen),
            'leaf_module_counts':leafs,'leaf_resolution':lp,
            'above_leaf_module_presence':callers if m['source']=='etw_raw_stack' else None,
            'above_leaf_resolution':cp if m['source']=='etw_raw_stack' else None,
            'pdb_symbols':'not_attested'}

def main():
    try:
        req(len(sys.argv)==4)
        manifest,spool,path=map(Path,sys.argv[1:])
        req(0<manifest.stat().st_size<=32768 and 0<spool.stat().st_size<=12*1024**2)
        m=json.loads(manifest.read_text(encoding='utf-8-sig'),object_pairs_hook=obj)
        raw=spool.read_bytes()
        req(len(raw)<=12*1024**2 and hashlib.sha256(raw).hexdigest()==m['frames_sha256'] and raw.endswith(b'\n'))
        out=bind(m,(json.loads(s,object_pairs_hook=obj) for s in raw.splitlines()),path)
    except (OSError,ValueError,TypeError,KeyError,OverflowError,struct.error):
        print('{"status":"unverified_execution_frames"}')
        return 2
    print(json.dumps(out,separators=(',',':')))
    return 0
if __name__=='__main__':raise SystemExit(main())
