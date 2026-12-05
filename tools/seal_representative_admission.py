#!/usr/bin/env python3
"""Seal a successful exact admission in the disposable benchmark workspace."""
import hashlib
import json
from pathlib import Path
import sys
import reduce_representative_admission as phase

def seal(case, exe, fixture):
    file = case/'representative-admission.private.json'
    raw = phase.path_read(file,32768)
    result = phase.run(case,exe,fixture)
    phase.need(result['status']=='representative_admission_qualified' and
               raw==phase.path_read(file,32768),'admission_continuity')
    body=json.loads(raw.decode('utf-8-sig'),object_pairs_hook=phase.no_duplicates)
    proof=dict(result,admission_manifest_sha=hashlib.sha256(raw).hexdigest(),
               **{k:body[k] for k in ('exe_sha','fixture_sha','seed_sha')})
    out=case/'representative-admission-validated.private.json'
    with out.open('xb') as f:
        f.write(json.dumps(proof,separators=(',',':'),allow_nan=False).encode())
    return result

if __name__=='__main__':
    try:
        phase.need(len(sys.argv)==4,'arguments')
        print(json.dumps(seal(*map(Path,sys.argv[1:])),separators=(',',':'),allow_nan=False))
    except (OSError,ValueError,TypeError,KeyError,UnicodeError) as e:
        # All supported guards are fixed small identifiers; no path/tick disclosure.
        s=str(e)
        gate=s if type(e) is ValueError and s and len(s)<75 and all(c in 'abcdefghijklmnopqrstuvwxyz_' for c in s) else 'invalid_scope'
        print(json.dumps({'status':'representative_admission_unqualified','gate':gate},separators=(',',':')))
        sys.exit(2)
