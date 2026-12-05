"""Bridge sealed native multi-section tape to offline/UI qualifier, no raw export."""
from pathlib import Path
import json,os,struct,sys
import make_sections as fixture
import qualify_sections as q

HEAD=struct.Struct('<8s32s7I7q')
SAMPLE=struct.Struct('<4I')
EXPECTED=((42,10,0x3f000000,0),(46,8,0xbf400000,1),(45,12,0x3ec00000,0),
          (45,2,0x3f600000,1),(42,2,1,0),(46,3,0,1))
SEAL=b'DTDVMEND'
SIZE=HEAD.size+6*SAMPLE.size+5*32+len(SEAL)
# Mode, packed, frame, section offsets, and digests must come from tape, not outer JSON.
# Full logical graph is certified by the exact compiled probe only after all slot checks.
NATIVE=set('packed_records current_frame offsets observed byte_sha capture_qpc'.split())

def parse(raw,outer):
    q.need(type(raw) is bytes and len(raw)==SIZE and raw[-8:]==SEAL,'native_format')
    magic,nonce,pid,tid,mode,packed,frame,undo,nsel,freq,stamp,*offset=HEAD.unpack_from(raw)
    q.need(magic==b'DTDVMS01' and nonce==outer['nonce'].encode('ascii') and
           (pid,tid,mode,freq)==tuple(outer[k] for k in ('pid','tid','mode','frequency')),'native_owner')
    q.need(q.natural(mode,0,1) and frame==37 and undo==11 and 1<=nsel<=6 and packed==mode*9,
           'native_mode_or_undo')
    base=HEAD.size
    q.need(tuple(SAMPLE.unpack_from(raw,base+i*SAMPLE.size) for i in range(6))==EXPECTED,'native_key_sample')
    base+=6*SAMPLE.size
    hashes={name:raw[base+32*i:base+32*(i+1)].hex() for i,name in enumerate(q.SECTIONS)}
    return dict(packed_records=packed,current_frame=frame,
            offsets=dict(zip(('bone_begin','bone_end','morph_end','display_begin','display_end'),offset)),
            observed=fixture.expected(),byte_sha=hashes,capture_qpc=stamp)

def reduce(manifest,fetch):
    q.need(type(manifest) is dict and set(manifest)==set(q.CASES),'case_set')
    merged={}
    for name in q.CASES:
        c=manifest[name]
        q.need(type(c) is dict and set(c)==q.FIELDS-NATIVE,'outer_section_fields')
        merged[name]={**c,**parse(fetch(name),c)}
    return q.reduce(merged)

def private(file,size):
    q.need(file.is_file() and not file.is_symlink() and file.resolve().parent==file.parent.resolve(),'private_file')
    with file.open('rb') as f:
        a=os.fstat(f.fileno());raw=f.read(size+1);z=os.fstat(f.fileno())
    q.need(0<len(raw)<=size and a.st_size==z.st_size==len(raw) and a.st_mtime_ns==z.st_mtime_ns,'changed_or_large')
    return raw

if __name__=='__main__':
    try:
        q.need(len(sys.argv)==2,'argument')
        root=Path(sys.argv[1])
        q.need(root.is_dir() and not root.is_symlink(),'root')
        manifest=json.loads(private(root/'manifest.json',32768).decode('utf-8-sig'),object_pairs_hook=q.unique)
        def fetch(name):
            d=root/name
            q.need(d.is_dir() and not d.is_symlink() and d.resolve().parent==root.resolve(),'case_directory')
            return private(d/'vmd-multisection.bin',SIZE)
        print(json.dumps(reduce(manifest,fetch),separators=(',',':'),allow_nan=False))
    except (ValueError,KeyError,TypeError,OSError,UnicodeError,OverflowError,struct.error):
        print('{"status":"owned_vmd_multisection_unverified"}')
        sys.exit(2)
