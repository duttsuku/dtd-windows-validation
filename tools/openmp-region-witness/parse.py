"""Strict contract and bounded interpretation of the synthetic regions probe."""
from collections import defaultdict
import itertools
import json
import re
import sys
from statistics import median

HEADER=re.compile(r'compiler=(msvc|clang|gnu|other) openmp_macro=([1-9]\d{0,7}) reported_processors=([1-9]\d{0,5}) application_measurement=0 displayed_fps_measured=0')
NUM=r'(\d{1,8}\.\d{3})'
ROW=re.compile(rf'case=(many_small|few_large) kernel=(minimal|compute) trial=([123]) arm=(A1|B|A2) '
               rf'requested=([124]) nonempty=([124]) reps=(8|16) groups=(4|12) items=(3072|32768) '
               rf'regions_per_frame=(1|4|12) p50_us={NUM} p95_us={NUM} whole_output_match=1 digest=([0-9a-f]{{8}})')
CASES={'many_small':(16,12,3072),'few_large':(8,4,32768)}
DIGEST={('many_small','minimal'):'4aa09e91',('many_small','compute'):'6aeb8f7f',
        ('few_large','minimal'):'222012e5',('few_large','compute'):'76dc2067'}
ORDER=list(itertools.product(CASES,(1,2,4),('minimal','compute'),(1,2,3),('A1','B','A2')))
FINAL='completed=1 exact=1 actual_nonempty=1'

def parse(text, require_msvc=False):
    lines=text.splitlines()
    if len(lines)!=len(ORDER)+2 or lines[-1]!=FINAL: raise ValueError('incomplete fixture output')
    h=HEADER.fullmatch(lines[0])
    if not h or (require_msvc and h[1]!='msvc'): raise ValueError('unexpected compiler or machine metadata')
    data=defaultdict(list)
    for emit,expected in zip(lines[1:-1],ORDER):
        m=ROW.fullmatch(emit)
        if not m: raise ValueError('malformed arm')
        shape,kernel,t,arm,rq,actual,reps,groups,n,regions,p50,p95,digest=m.groups()
        if (shape,int(rq),kernel,int(t),arm)!=expected or rq!=actual: raise ValueError('partition/order mismatch')
        if tuple(map(int,(reps,groups,n)))!=CASES[shape] or int(regions)!=(1 if arm=='B' else int(groups)):
            raise ValueError('layout not matched')
        a,b=float(p50),float(p95)
        if digest!=DIGEST[shape,kernel] or not 0<a<=b: raise ValueError('digest/quantile mismatch')
        data[(shape,int(rq),kernel)].append((a,b))
    rows=[]
    for (shape,rq,kernel),m in data.items():
        samples=[]
        for i in (0,3,6):
            a,b,c=m[i:i+3]
            drift=abs(a[0]-c[0])/max(a[0],c[0])
            gain=1-b[0]/min(a[0],c[0])
            samples.append(dict(baseline_drift=drift,gain_vs_faster_baseline=gain,
                   p95_b_vs_worst_a=b[1]/max(a[1],c[1]), stable=drift<=0.10))
        rows.append(dict(shape=shape,workers=rq,kernel=kernel,
            controlled_repeat_no_tail_regression=all(s['stable'] and s['gain_vs_faster_baseline']>=0.05 and
                s['p95_b_vs_worst_a']<=1.05 for s in samples),
            median_absolute_gain_us=median(min(m[i][0],m[i+2][0])-m[i+1][0] for i in (0,3,6)),
            median_b_p50_us=median(m[i+1][0] for i in (0,3,6)),trials=samples))
    return dict(compiler=h[1],openmp_macro=int(h[2]),reported_processors=int(h[3]),
        fixture_match=True,application_speed_measured=False,displayed_fps_measured=False,cells=rows)

def selftest():
    head='compiler=msvc openmp_macro=200203 reported_processors=4 application_measurement=0 displayed_fps_measured=0'
    arms=[]
    for s,w,k,t,a in ORDER:
        n,g,i=CASES[s]
        p=8 if a=='B' else 10
        arms.append(f'case={s} kernel={k} trial={t} arm={a} requested={w} nonempty={w} reps={n} groups={g} '
                    f'items={i} regions_per_frame={1 if a=="B" else g} p50_us={p}.000 '
                    f'p95_us=11.000 whole_output_match=1 digest={DIGEST[s,k]}')
    good='\n'.join([head]+arms+[FINAL])
    x=parse(good,True)
    assert len(x['cells'])==12 and all(c['controlled_repeat_no_tail_regression'] for c in x['cells'])
    assert not parse(good.replace('p50_us=8.000','p50_us=10.000',1))['cells'][0]['controlled_repeat_no_tail_regression']
    assert not parse(good.replace('p50_us=8.000 p95_us=11.000','p50_us=8.000 p95_us=16.000',1))['cells'][0]['controlled_repeat_no_tail_regression']
    for bad in (good[:-1],good+'\n\n',good.replace('compiler=msvc','compiler=gnu'),
                good.replace('requested=2 nonempty=2','requested=2 nonempty=1',1),
                good.replace('trial=2 arm=A1','trial=1 arm=A1',1),good.replace('regions_per_frame=1 ','regions_per_frame=4 ',1),
                good.replace('digest=4aa09e91','digest=deadbeef',1), good.replace('p95_us=11.000','p95_us=0.110',1),
                good.replace('items=3072','items=32768',1),good.replace('whole_output_match=1','whole_output_match=0',1)):
        try: parse(bad,True)
        except ValueError: continue
        raise AssertionError('accepted invalid fixture')
    print('13 contract scenarios passed')

if __name__=='__main__':
    args=sys.argv[1:]
    if args==['--self-test']: selftest()
    elif args in ([],['--require-msvc']): print(json.dumps(parse(sys.stdin.read(),bool(args)),indent=2))
    else: raise SystemExit('usage: parse.py [--require-msvc] < probe.stdout')

