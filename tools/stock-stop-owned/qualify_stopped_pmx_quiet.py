"""Pure admission proof for a single planned quiet-only sample, not launcher."""
def need(ok,why):
 if not ok: raise ValueError(why)

def quiet_receipt(decoder,blob,nonce,actor,epochs,window,*,setup):
 # There are no self-authenticating booleans here; admitted owner/setup from
 # runner is required and must refer to the exact same held PE/fixture/actor.
 need(all(setup[k] is True for k in ('held_exact_exe_and_fixture','pinned_bdef_grid',
     'normal_main_baseline_graphics','stock_pause_prepared','no_independent_probe_messages',
     'same_scene_and_resources','graceful_actual_exit')),'unverified independent setup')
 hz,raw=decoder.decode(blob,nonce,actor)
 a,b=window
 need(type(a) is int and type(b) is int and a>0 and b-a==12*hz,'predeclared fixed quiet window')
 # Include boundary-straddling loops only when complete from the native tape,
 # and retain their *entire* scope when proving they had zero native work.
 touched=[r for r in raw if r[2]>a and r[1]<b]
 need(touched and raw[0][1]<a and raw[-1][2]>b,'incomplete window guards')
 lo=min(a,touched[0][1]);hi=max(b,touched[-1][2])
 rows=decoder.collect(raw,(lo,hi),epochs,verified_fixture_and_route=True)
 need(len(rows)==len(touched) and all(x['gate']==0 and not x['present_s_ok'] and
        not x['morph_skin_wall_leaf_qpc'] and x['wnd'][0]==x['poll'][0]==x['shift_stock_state']==0 and
        not x['shift_raw_observed'] and x['low_power'] for x in rows),'not true native gate-zero setup')
 first=rows[0]['seq'];last=rows[-1]['seq']
 need(raw[0][0]<first<=last<raw[-1][0],'unsealed leading/trailing closure')
 return dict(scope='owned_stop_only_native_gate_zero_no_input_not_B_or_CPU',
     native_closed_loops=len(rows),window_qpc_duration_ticks=b-a,qpc_hz=hz,
     exact_window_seconds=12,whole_process_cpu_100ns=None,
     ui_cpu_100ns=None,worker_cpu_100ns=None,
     native_pmx_updates=0,actual_present_calls=0,
     supported_model_morph_and_skin_wall_qpc_ticks=0)
