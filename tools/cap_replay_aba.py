#!/usr/bin/env python3
"""Same-EXE cap cap-60 legacy/short-high-resolution/legacy operating-system wait app-cadence probe."""
import argparse,hashlib,json,math,re,sys
from pathlib import Path
import pipeline_replay as pipeline
import pump_parse as pump

NEED=pipeline.need
HEX=re.compile('[0-9a-f]{64}')
PHASE='ray-off-play-a'
def load(root,name,cap):
    with (root/name).open('rb') as f:
        b=f.read(cap+1)
    NEED(len(b)<=cap,'input_too_large')
    return b

def native_cap(raw,meta,w,rows,full,lim):
    NEED(hashlib.sha256(raw).hexdigest()==meta['sealed_cap_sha256'],'cap_digest')
    NEED(raw.endswith(b'\n'),'cap_truncated')
    lines=raw.decode('ascii').splitlines()
    def fields(s,n):
        xs=s.split(',')
        NEED(len(xs)==n and all(re.fullmatch(r'-?[0-9]{1,20}',x) for x in xs),'cap_malformed')
        return tuple(map(int,xs))
    NEED(len(lines)==len(rows)+2 and lines[0].startswith('cap_v2,') and
         lines[-1]==f'end,{len(rows)}','cap_count_or_schema')
    h=fields(lines[0].removeprefix('cap_v2,'),8)
    NEED(h==(w['pid'],w['window_tid'],w['frequency'],w['process_created_100ns'],0,1,0,len(rows)),
         'cap_identity_or_play_origin')
    complete={r['i'] for r in full}; prev=-1; start=None
    modes=[0,0,0]
    for r,s in zip(rows,lines[1:-1]):
        k,a,b,c60,c1000,other,recording,fst,last,backward,legacy,high,fallback=fields(s,13)
        NEED((k,a,b)==(r['i'],r['begin'],r['end']) and
             min(c60,c1000,other,recording,backward)>=0 and
             c60+c1000+other==r['loops'],'cap_pump_mismatch')
        if k not in complete: continue
        NEED(0<=legacy and 0<=high and 0<=fallback and legacy+high+fallback<=r['loops'],'timer_counter_scope')
        for k2,v2 in enumerate((legacy,high,fallback)): modes[k2]+=v2
        NEED((c60,c1000)==((r['loops'],0) if lim==60 else (0,r['loops'])) and
             other==recording==0,'runtime_cap_or_recording_drift')
        NEED(backward==0 and 0<=max(0,prev)<=fst<=last<29000000,'play_cursor_wrap_or_invalid')
        if start is None:start=fst
        prev=last
    NEED(start is not None and start<4000000 and prev-start>=3000000,'probe_play_cursor_does_not_progress')
    policy=meta['control']['wait_policy']
    NEED(type(policy) is int and policy in (0,1),'invalid_wait_policy')
    l,h,f=modes
    NEED((policy==0 and l>=20 and h==f==0) or (policy==1 and l>=0 and f==0 and h>=10),'native_wait_route_unverified')
    return (prev-start)/1000000,modes

def summarize(raw_pipe,raw_pump,raw_cap,meta):
    w=meta['window']; i=meta['identity']; c=meta['control']
    lim=c['cap']
    NEED(type(lim) is int and lim in (60,1000),'invalid_requested_cap')
    NEED(c['before_checked']==lim==c['after_checked'] and c['normal'] is True and
         c['mme'] is False and c['recording'] is False and c['capture_fence'] is False,
         'invalid_menu_or_route')
    move=w['observed_model_movement_px']
    NEED(type(move) in (int,float) and math.isfinite(move) and move>=3,'missing_visible_motion_proxy')
    NEED(w['label']==PHASE and i['process_created_100ns']==w['process_created_100ns']>0,'generation_or_phase')
    NEED(all(HEX.fullmatch(i[k]) for k in ('exe','pmx','vmd','config')),'identity_hash')
    NEED(hashlib.sha256(raw_pump).hexdigest()==meta['sealed_pump_sha256'],'pump_digest')
    dec=pump.decode(raw_pump.decode('ascii')); rows=dec[-1]; hz=w['frequency']
    original=pump.summarize(dec,w)
    full=[r for r in rows if r['partial']==0 and w['inner_begin']<=r['begin'] and r['end']<=w['inner_end']]
    a,b=full[0]['begin'],full[-1]['end']
    advance,modes=native_cap(raw_cap,meta,w,rows,full,lim)
    NEED(original['qpc_wall_s'] is not None and original['ui_thread_cpu'] is not None,'pump_wall_or_ui_unavailable')
    m=dict(child_exit_ok=meta['child_exit_ok'],sealed_tape_sha256=meta['sealed_tape_sha256'],
           pid=w['pid'],ui_tid=w['window_tid'],qpc_frequency=hz,
           stable_windows=[dict(name=PHASE,begin_qpc=a,end_qpc=b)])
    r=pipeline.replay(raw_pipe,m)
    NEED(r['status']=='ok' and r['phases'][PHASE]['status']=='ok','pipeline_unavailable')
    v=r['phases'][PHASE]
    rate=v['present_api_d3d_ok_per_s']
    counts=original['counts']
    NEED(rate>0 and v['present_api_d3d_ok_start_intervals'].get('p95_ms') is not None,'present_samples_too_few')
    ndriver=counts['driver_pump']+counts['driver_paint']
    NEED(abs(ndriver-v['complete_attempts'])<=2+v['fringe_attempts'],'incompatible_pump_and_pipeline_origin')
    sec=original['covered_s']; q=original['qpc_wall_s']
    raw_cpu=w['process_cpu']; outer_start=w['outer_begin']; outer_stop=w['outer_end']
    NEED(type(raw_cpu) in (int,float) and math.isfinite(raw_cpu) and raw_cpu>=0 and
         type(outer_start) is int and type(outer_stop) is int and outer_start<=a<b<=outer_stop and
         6*hz<=outer_stop-outer_start<=20*hz,'bad_owned_process_cpu_scope')
    process_cores=raw_cpu*hz/(outer_stop-outer_start)
    NEED(0<=process_cores<=64,'bad_process_cpu_value')
    p95=v['present_api_d3d_ok_start_intervals']['p95_ms']
    driver=q['driver_wall']/sec
    dispatch=q['dispatch_wall']/sec
    sleep=q['sleep_wall']/sec
    return dict(identity=i, generation=(w['pid'],w['process_created_100ns']),bounds=(w['inner_begin'],w['inner_end']),
                cap=lim,wait_policy=c["wait_policy"],wait_route_counts=modes,qpc_hz=hz,covered_s=sec,rate=rate,p95_ms=p95,simulation_cursor_advance_s=advance,
                p99_ms=v['present_api_d3d_ok_start_intervals'].get('p99_ms'),
                api_status=v['stage_hresult_counts'].get('present',{}),stage_wall=v['stage_wall_spans'],
                pump_top_wall_fraction=dict(cap_sleep=sleep,dispatch_including_paint=dispatch,
                    no_message_driver=driver,unmeasured=1-sleep-dispatch-driver),
                ui_cores=original['ui_thread_cpu']['logical_cpu_equivalent'],
                process_logical_cores_outer=process_cores,
                driver_pump_hz=counts['driver_pump']/sec,driver_paint_hz=counts['driver_paint']/sec,
                sleep_calls_hz=counts['sleep_calls']/sec,sleep_zero_hz=counts['sleep_zero']/sec)

def compare(rs):
    a,x,b=rs
    NEED([r['cap'] for r in rs]==[60,60,60] and [r['wait_policy'] for r in rs]==[0,1,0],'wrong_aba_order')
    NEED(len({r['generation'] for r in rs})==3,'not_fresh_processes')
    NEED(all(r['qpc_hz']==a['qpc_hz'] for r in rs) and a['bounds'][1]<x['bounds'][0] and
         x['bounds'][1]<b['bounds'][0],'overlap_or_clock_mismatch')
    canonical=lambda r:tuple(r['identity'][k] for k in ('exe','pmx','vmd','config'))
    NEED(all(canonical(r)==canonical(a) for r in rs),'unmatched_binary_fixture_or_config')
    base=(a['rate']+b['rate'])/2
    aa_rate_delta=abs(a['rate']-b['rate'])/base
    aa_p95_delta=abs(a['p95_ms']-b['p95_ms'])
    aa_sleep_delta=abs(a['pump_top_wall_fraction']['cap_sleep']-b['pump_top_wall_fraction']['cap_sleep'])
    status='inconclusive_AA_drift'
    if aa_rate_delta<=.05 and aa_p95_delta<=2 and aa_sleep_delta<=.05:
        p95_base=(a['p95_ms']+b['p95_ms'])/2
        matched=(min(a['simulation_cursor_advance_s'],b['simulation_cursor_advance_s'])-.2<=
                 x['simulation_cursor_advance_s']<=max(a['simulation_cursor_advance_s'],b['simulation_cursor_advance_s'])+.2)
        if matched and base*.97<=x['rate']<=63 and x['p95_ms']<=min(a['p95_ms'],b['p95_ms'])-max(2,.10*p95_base) and x['ui_cores']<=max(a['ui_cores'],b['ui_cores'])+.05:
            cpu_max=max(a['process_logical_cores_outer'],b['process_logical_cores_outer'])
            status=('app_cadence_improved_at_unchanged_cap' if
                    x['process_logical_cores_outer']<=cpu_max+max(.05,.05*cpu_max)
                    else 'cadence_gain_with_raised_process_cpu')
        else:
            status='no_clear_fixed_cap_timing_gain'
    process_cpu_delta_vs_A_mean=x['process_logical_cores_outer']-(a['process_logical_cores_outer']+b['process_logical_cores_outer'])/2
    clean=[{k:v for k,v in r.items() if k not in ('identity','generation','bounds','qpc_hz')} for r in rs]
    return dict(status=status,phase='owned_normal_route_replay',high_resolution_only_for_waits_ms_at_most=4,cases=clean, aa_rate_relative_delta=aa_rate_delta,
                aa_p95_ms_delta=aa_p95_delta,aa_sleep_fraction_delta=aa_sleep_delta,process_cpu_delta_vs_A_mean=process_cpu_delta_vs_A_mean,displayed_fps=None,
                qualification='Selected same-QPC pump buckets; Present start cadence restricted to D3D_OK. Wall is not CPU or GPU attribution. Paint already nested in dispatch. No compositor or displayed-frame claim.')

def cli():
    p=argparse.ArgumentParser()
    p.add_argument('case',nargs=3,type=Path)
    args=p.parse_args()
    try:
        rows=[]
        for root in args.case:
            meta=json.loads(load(root,'pacing.json',512*1024).decode('utf-8-sig'),object_pairs_hook=pipeline.no_duplicates)
            rows.append(summarize(load(root,'pipeline.csv',8*1024*1024),load(root,'pump.csv',128*1024),load(root,'cap.csv',128*1024),meta))
        print(json.dumps(compare(rows),allow_nan=False))
        return 0
    except (ValueError,TypeError,KeyError,AttributeError,OverflowError,OSError) as e:
        reason=str(e)
        if not isinstance(e,(ValueError,pump.Invalid)) or not re.fullmatch(r'[A-Za-z0-9_ ()+,/.-]{1,100}',reason):
            reason='missing_or_invalid_inputs'
        print(json.dumps({'status':'unmeasurable','reason':reason}))
        return 2
if __name__=='__main__': raise SystemExit(cli())
