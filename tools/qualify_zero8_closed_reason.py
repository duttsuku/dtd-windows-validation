# Runner on file-bounds only, before cleanup (native files remain local).
import pathlib, struct, sys
p=pathlib.Path(sys.argv[1])
if not p.is_file() or p.is_symlink() or p.stat().st_size!=72:
    raise SystemExit("ZERO8 status absent: verify compile/normal shutdown/early launch envelope or status create")
m,n,pid,tid,mode,config,scope,loss,phases,finish=struct.unpack("<8s32s8I",p.read_bytes())
want=sys.argv[2]
if m!=b"DTDZ8ST1" or n!=want.encode() or (pid,tid,mode)!=tuple(map(int,sys.argv[3:6])):
    raise SystemExit("ZERO8 status identity mismatch")
if config not in (0,2,3,4,5) or scope not in (0,10,11,12,13,14,15,16,17,18) or loss not in (0,20,21,22,23,24) or phases&~63 or finish not in (0,30,31,32,33,34,35,36,37,38):
    raise SystemExit("ZERO8 status malformed")
print(f"ZERO8 failed phase: config={config} initial_scope={scope} first_loss={loss} reached={phases} finish={finish}")

