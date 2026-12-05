"""Synthetic tape/manifest controls only; fixture bytes themselves stay valid."""
from copy import deepcopy
from pathlib import Path
import importlib.util,struct,sys
p=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).with_name('reduce_boundary_vmd_tape.py')
spec=importlib.util.spec_from_file_location('b',p)
b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)

def make():
    m={};t={}
    for i,(name,mode) in enumerate(b.CASES):
        nonce='cd'[i]*32
        m[name]={'nonce':nonce,'pmx':b.PMX,'pmx_after':b.PMX,'vmd':b.VMD,'vmd_after':b.VMD,
                 'pe':'a'*64,'pe_after':'a'*64,'pid':81+i,'tid':90+i,'birth':1100+i,
                 'import_begin':1000+i*1000,'import_end':1100+i*1000,
                 'frequency':10_000_000}
        t[name]=b.HEADER.pack(b.MAGIC,nonce.encode(),81+i,90+i,mode,4*mode,2*mode,4*mode,
                               6,5,0x3f200000,0x80000000,0,1,11999,10_000_000,1020+i*1000,
                               498*mode,609*mode,498*mode,1332054)+b.SEAL
    return m,t

def field(t,c,index,value):
    row=list(b.HEADER.unpack_from(t[c]));row[index]=value
    t[c]=b.HEADER.pack(*row)+b.SEAL

def main():
    assert b.HEADER.size==140 and b.SIZE==148
    m,t=make()
    ans=b.reduce(m,t.__getitem__)
    assert ans['native_cursor_restored'] and ans['child_signed_position_bits_matched']
    negatives={
      'extra byte':lambda m,t:t.__setitem__('off',t['off']+b'x'),
      'truncated':lambda m,t:t.__setitem__('on',t['on'][:-1]),
      'other seal':lambda m,t:t.__setitem__('off',t['off'][:-8]+b'DTDVPEND'),
      'other magic':lambda m,t:field(t,'on',0,b'DTDVPK01'),
      'other nonce':lambda m,t:field(t,'on',1,b'c'*32),
      'pid mismatched':lambda m,t:field(t,'on',2,81),
      'thread mismatched':lambda m,t:field(t,'on',3,90),
      'wrong mode':lambda m,t:field(t,'off',4,1),
      'four prefix missing':lambda m,t:field(t,'on',5,3),
      'off prefix hit':lambda m,t:field(t,'off',5,1),
      'reason wrong':lambda m,t:field(t,'on',6,1),
      'ordinal wrong':lambda m,t:field(t,'on',7,5),
      'wrong slot':lambda m,t:field(t,'on',8,5),
      'wrong frame':lambda m,t:field(t,'on',9,6),
      'x bits wrong':lambda m,t:field(t,'on',10,0x3f1fffff),
      'y loses minus zero':lambda m,t:field(t,'on',11,0),
      'z gains minus zero':lambda m,t:field(t,'off',12,0x80000000),
      'marker lost':lambda m,t:field(t,'on',13,0),
      'one root lost':lambda m,t:field(t,'on',14,11998),
      'clock mismatched':lambda m,t:field(t,'off',15,10_000_001),
      'certificate too late':lambda m,t:field(t,'on',16,2101),
      'initial wrong cursor':lambda m,t:field(t,'on',17,497),
      'attempt wrong cursor':lambda m,t:field(t,'on',18,608),
      'restored off by one':lambda m,t:field(t,'on',19,499),
      'off reported restore':lambda m,t:field(t,'off',19,498),
      'final off by one':lambda m,t:field(t,'on',20,1332053),
      'old birth':lambda m,t:m['on'].__setitem__('birth',1100),
      'other exe':lambda m,t:m['on'].update(pe='9'*64,pe_after='9'*64),
      'changing fixture':lambda m,t:m['on'].__setitem__('vmd_after','b'*64),
      'overlap':lambda m,t:m['on'].__setitem__('import_begin',1090),
    }
    for name,change in negatives.items():
        other=deepcopy(m);tape=dict(t);change(other,tape)
        try: b.reduce(other,tape.__getitem__)
        except ValueError: continue
        raise AssertionError('invalid evidence accepted '+name)
    print(f'PASS valid owned OFF/ON shape and {len(negatives)} invalid receipt/envelope controls; no VMD parsing or native launch.')

if __name__=='__main__':main()
