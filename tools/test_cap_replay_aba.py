from cap_replay_aba import *
import copy,unittest
def make(pid,policy,rate,sleep):
    cap=60
    hz=1000000;b=pid*20*hz; rows=[]; detail=[]; caprows=[]
    n=7
    for bucket in range(n):
        start=b+bucket*hz
        count=rate
        vals=[bucket,start,start+hz,0,1,5200000,200000,rate,0,0,0,0,0,
              rate if sleep else 0,0,count,0,count,0,count,0,0,sleep,420000]
        rows.append(','.join(map(str,vals)))
        caprows.append(f'{bucket},{start},{start+hz},{rate if cap==60 else 0},{rate if cap==1000 else 0},0,0,{bucket*900000},{bucket*900000+850000},0,{0 if policy else rate},{rate if policy else 0},0')
        for index in range(count):
            i=len(detail)//2+1;a=start+index*(hz//rate)+600
            detail.append(f'{i},present,{a+50},{a+90},0x00000000')
            detail.append(f'{i},driver_attempt,{a},{a+200},-')
    rawpu=(f'pump_v1,{pid},10,{hz},0,1,{n}\n'+'\n'.join(rows)+f'\nend,{n}\n').encode()
    rawpi=(f'DTD_PIPELINE_V1,{pid},10,{hz}\n'+'\n'.join(detail)+f'\nend,{len(detail)},{len(detail)//2},{len(detail)//2},0,0\n').encode()
    w=dict(pid=pid,window_tid=10,frequency=hz,process_created_100ns=pid+66,label=PHASE,
           inner_begin=b+100,inner_end=b+7*hz-100,outer_begin=b,outer_end=b+7*hz,process_cpu=21.,observed_model_movement_px=5)
    i=dict(exe='f'*64,pmx='a'*64,vmd='b'*64,config='c'*64,process_created_100ns=w['process_created_100ns'])
    c=dict(cap=cap,wait_policy=policy,before_checked=cap,after_checked=cap,normal=True,mme=False,recording=False,capture_fence=False,start_frame=0,no_loop=True)
    m=dict(window=w,identity=i,control=c,child_exit_ok=True,sealed_tape_sha256=hashlib.sha256(rawpi).hexdigest(),
        sealed_pump_sha256=hashlib.sha256(rawpu).hexdigest())
    rawcap=(f'cap_v2,{pid},10,{hz},{pid+66},0,1,0,{n}\n'+'\n'.join(caprows)+f'\nend,{n}\n').encode()
    m['sealed_cap_sha256']=hashlib.sha256(rawcap).hexdigest()
    return rawpi,rawpu,rawcap,m
S=lambda pid,policy,rate,sleep:summarize(*make(pid,policy,rate,sleep))
class Tests(unittest.TestCase):
    def test_gain(self):
        a,b,c=S(1,0,56,300000),S(2,1,60,120000),S(3,0,56,300000)
        a['p95_ms']=30
        c['p95_ms']=31
        b['p95_ms']=24
        r=compare([a,b,c])
        self.assertEqual(r['status'],'app_cadence_improved_at_unchanged_cap')
        self.assertIsNone(r['displayed_fps'])
        b['process_logical_cores_outer']=3.5
        self.assertEqual(compare([a,b,c])['status'],'cadence_gain_with_raised_process_cpu')
    def test_removed_without_gain(self):
        self.assertEqual(compare([S(1,0,56,250000),S(2,1,55,0),S(3,0,56,270000)])['status'],'no_clear_fixed_cap_timing_gain')
    def test_aa_drift(self):
        self.assertEqual(compare([S(1,0,56,250000),S(2,1,80,0),S(3,0,47,250000)])['status'],'inconclusive_AA_drift')
    def test_negatives(self):
        for key, val, reason in (
            ('after_checked',30,'invalid_menu_or_route'),('recording',True,'invalid_menu_or_route'),('mme',True,'invalid_menu_or_route')):
            with self.subTest(key=key):
                p,u,c,m=make(1,0,56,250000);m['control'][key]=val
                with self.assertRaisesRegex(ValueError,reason):summarize(p,u,c,m)
        p,u,c,m=make(1,0,56,250000);m['sealed_pump_sha256']='0'*64
        with self.assertRaisesRegex(ValueError,'pump_digest'):summarize(p,u,c,m)
        with self.assertRaisesRegex(ValueError,'not_fresh'):compare([S(1,0,56,250000),S(1,1,80,0),S(3,0,56,250000)])
        q=S(3,0,56,250000);q['identity']['config']='0'*64
        with self.assertRaisesRegex(ValueError,'unmatched_binary'):compare([S(1,0,56,250000),S(2,1,80,0),q])
    def test_runtime_disagreement_and_cursor(self):
        p,u,c,m=make(1,0,56,250000)
        x=c.decode().splitlines()
        for reason,index,mutate in (
            ('cap_identity_or_play_origin',0,lambda a:a.__setitem__(7,'18')),
            ('runtime_cap_or_recording_drift',2,lambda a:(a.__setitem__(3,'0'),a.__setitem__(4,'56'))),
            ('runtime_cap_or_recording_drift',2,lambda a:a.__setitem__(6,'1')),
            ('play_cursor_wrap_or_invalid',4,lambda a:a.__setitem__(9,'1')),
            ('native_wait_route_unverified',3,lambda a:(a.__setitem__(10,'55'),a.__setitem__(12,'1'))),
        ):
            rows=x.copy()
            bits=rows[index].split(',');mutate(bits);rows[index]=','.join(bits)
            z=('\n'.join(rows)+'\n').encode()
            m['sealed_cap_sha256']=hashlib.sha256(z).hexdigest()
            with self.subTest(reason=reason),self.assertRaisesRegex(ValueError,reason):
                summarize(p,u,z,m)
if __name__=='__main__': unittest.main()
