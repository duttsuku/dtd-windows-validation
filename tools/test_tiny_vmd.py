"""Synthetic fail-closed regression for the tiny reducer; no Windows/tapes."""
import copy,importlib.util,struct,sys
from pathlib import Path
p=Path(sys.argv[1]) if __name__=='__main__' and len(sys.argv)>1 else Path(__file__).with_name('reduce_tiny_vmd.py')
spec=importlib.util.spec_from_file_location('tiny',p)
tiny=importlib.util.module_from_spec(spec)
spec.loader.exec_module(tiny)

def blobs():
    blank=tiny.KEY.pack(0,0,0,bytes(16),0,0,0,0,0,0,1,0,0,0,0)
    pre=[blank]*9
    def stage(occupied):
        block=list(pre)
        for j,idx in enumerate(tiny.ORDER[:occupied]):
            frame=tiny.FRAMES[j]
            p=tiny.ORDER[j-1] if j else 0
            n=tiny.ORDER[j+1] if j+1<occupied else 0
            allocated=int(j>0 and (occupied==5 or j>=5))
            block[idx]=tiny.KEY.pack(frame,p,n,tiny.CURVES if j else bytes(16),
                    tiny.VALUES[j],0,0,0,0,0,1,allocated,0,0,0)
        return block
    first=stage(5);second=stage(9)
    env={};pages={}
    for i,(label,mode) in enumerate(tiny.CASES.items()):
        base=1_000+i*1_000
        m={'nonce':'ab'[i]*32,'pmx':tiny.PMX,'pmx_after':tiny.PMX,'vmd':tiny.VMD,
           'vmd_after':tiny.VMD,'pe':'c'*64,'pe_after':'c'*64,
           'pid':66+i,'tid':50+i,'birth':100000+i,'frequency':1000,
           'boot':90000,'boot_after':90000,'launch_begin':base,'exit_end':base+199,
           'valid_exit':True,'ui':[]}
        env[label]=m
        for tag,keys in enumerate((first,pre,first,second),1):
            b0=base+25*tag; b1=b0+10
            before,after,undo,redo=tiny.UI[tag]
            m['ui'].append(dict(tag=tag,begin=b0,end=b1,before_frame=before,after_frame=after,
                                  undo_enabled=undo,redo_enabled=redo,owned_model=True,modal_free=True))
            snaps=([(j,pre[j]) for j in range(5)] if tag==1 else
                   [(j,tiny.same_alloc_cleared(first[j])) for j in range(4,9)] if tag==4 else [])
            q=b0+4
            cursor,latest=((0,0),(29,0),(0,0),(1,1))[tag-1]
            h=tiny.HEAD.pack(tiny.MAGIC,m['nonce'].encode('ascii'),m['pid'],m['tid'],tag,
                             mode,mode if tag==1 else 0,mode if tag==1 else 0,after,cursor,latest,
                             9,9 if tag==1 else 0,len(snaps),m['frequency'],q)
            pages[label,tag]=(h+b''.join(keys)+(b''.join(pre) if tag==1 else b'')+
                              b''.join(tiny.SNAP.pack(j,k) for j,k in snaps)+tiny.SEAL)
    return env,pages

def changed_page(pages,case,tag,offset,data):
    a=bytearray(pages[case,tag]);a[offset:offset+len(data)]=data;pages[case,tag]=bytes(a)
def word(pages,case,tag,offset,x):
    changed_page(pages,case,tag,offset,struct.pack('<I',x))

def main():
    env,pages=blobs()
    assert len(tiny.HEAD.pack(tiny.MAGIC,b'x'*32,*([0]*14)))==104
    assert tiny.reduce(env,lambda c,t:pages[c,t])['on_first_hint_hits']==1
    for name,cb in {
      'changed fixture':lambda e,p:e['on'].__setitem__('pmx_after','d'*64),
      'other image':lambda e,p:e['on'].update(pe='d'*64,pe_after='d'*64),
      'other boot':lambda e,p:e['on'].update(boot=91000,boot_after=91000),
      'nonce reuse':lambda e,p:e['on'].__setitem__('nonce',e['off']['nonce']),
      'pid birth reuse':lambda e,p:e['on'].update(pid=66,birth=100000),
      'overlapping processes':lambda e,p:e['on'].__setitem__('launch_begin',1001),
      'bad exit':lambda e,p:e['off'].__setitem__('valid_exit',False),
      'modal':lambda e,p:e['on']['ui'][2].__setitem__('modal_free',False),
      'wrong undo flag':lambda e,p:e['off']['ui'][1].__setitem__('undo_enabled',True),
      'redo intervening seek':lambda e,p:e['on']['ui'][2].__setitem__('before_frame',45),
      'wrong clock frequency':lambda e,p:e['on'].__setitem__('frequency',1001),
      'wrong UI QPC':lambda e,p:e['on']['ui'][2].__setitem__('begin',2080),
      'stale pid':lambda e,p:word(p,'on',1,40,66),
      'wrong tid':lambda e,p:word(p,'off',4,44,72),
      'nonzero fallback hint':lambda e,p:word(p,'on',4,60,1),
      'missing seals':lambda e,p:p.__setitem__(('off',2),p['off',2][:-8]),
      'wrong undo cursor':lambda e,p:word(p,'on',2,68,0),
      'old key mutation':lambda e,p:word(p,'on',4,104+60+28,0),
      'forged undo bytes':lambda e,p:word(p,'off',2,104+60*8+28,0x3f800000),
      'wrong second snapshot':lambda e,p:word(p,'on',4,104+60*9,2),
      'distinct undos but matching shape':lambda e,p:[
          word(p,'on',tag,104+28,0x3f800000) for tag in (1,2,3,4)] or None,
    }.items():
        e=copy.deepcopy(env);p=copy.deepcopy(pages);cb(e,p)
        try: tiny.reduce(e,lambda c,t:p[c,t])
        except ValueError: continue
        raise AssertionError(f'mutant accepted: {name}')
    # Alter only a blank slot's serialized position on both corresponding ON
    # stages and PRE1. Shape remains valid, A/B byte check must still reject.
    e=copy.deepcopy(env);p=copy.deepcopy(pages)
    for stage in (1,2,3):
        word(p,'on',stage,104+60*8+28,0x3f800000)
    word(p,'on',1,104+60*9+60*8+28,0x3f800000)
    word(p,'on',4,104+60*9+64*4+4+28,0x3f800000)
    try: tiny.reduce(e,lambda c,t:p[c,t])
    except ValueError as er: assert str(er)=='off_on_storage_bytes',str(er)
    else: raise AssertionError('per-process storage-byte divergence accepted')
    print('PASS synthetic owned OFF/ON four-stage result; 22 classified negatives rejected')
if __name__=='__main__': main()
