#!/usr/bin/env python3
"""Stage only the held V1 pair to an explicit new hosted-runner directory."""
import hashlib,os,runpy,sys
from pathlib import Path
fixture_gen,base_gen,out=map(Path,sys.argv[1:])
if os.name!='nt' or os.getenv('RUNNER_OS')!='Windows' or os.getenv('GITHUB_ACTIONS')!='true' or os.getenv('RUNNER_ENVIRONMENT')!='github-hosted':
    raise SystemExit('requires disposable hosted Windows')
temp=Path(os.environ['RUNNER_TEMP']).resolve()
if out.exists() or not out.is_absolute() or not out.parent.resolve().is_relative_to(temp):
    raise SystemExit('requires new scoped folder')
class Source:
    def __init__(self,d):self.__dict__.update(d)
pmx,vmd,_=runpy.run_path(str(fixture_gen))['make_fresh_owned_v1'](Source(runpy.run_path(str(base_gen))))
expected=((1211,'8df3229c05540a326d41fdb77026d88a6b1f0a8e87c5c6ca317f479878543d44'),
          (523,'c70a60a3a5a04a1d575f63fc3d1d17492559ba5aad03e5b1dea7c0362f136849'))
for b,(size,sha) in zip((pmx,vmd),expected):
    if len(b)!=size or hashlib.sha256(b).hexdigest()!=sha:raise SystemExit('fixture pins')
out.mkdir()
for leaf,b in [('owned-v1.pmx',pmx),('owned-v1.vmd',vmd)]:
    with (out/leaf).open('xb') as f:f.write(b)
