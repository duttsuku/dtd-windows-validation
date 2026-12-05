"""Synthetic reducer tests, not native Windows observations."""
import copy, hashlib, json, unittest
from reduce_representative_abba import *

HZ=10_000_000
MS=HZ//1000
def roundtrip(off=(1000,1030),on=(650,660)):
    arms={};w={}
    base={'exe_sha':'1'*64,'fixture_sha':VMD,'seed_sha':'2'*64,'clock_frequency':HZ}
    def row(k):
        return dict(pid=100+k,tid=200+k,birth=300+k,frequency=HZ,reopened_frame=37,
                    initial_undo=False,initial_redo=False,undo_redo_followup=True,visible=copy.deepcopy(VISIBLE))
    seed_probe=row(0)
    seed_probe.pop('visible')
    seed_probe.pop('undo_redo_followup')
    seed_probe.update(begin=HZ,end=2*HZ,exit_end=2*HZ+1,seed_lift=.875,
                      seed_goal=dict(visible=True,goal_on=False),
                      post_undo=True,post_redo=False,exit_kind='clean_exit')
    prior=seed_probe['exit_end']
    for mode,n in enumerate(('off','on')):
        c=row(mode+1);lo=prior+HZ;hi=lo+HZ
        c.update(mode=mode,nonce=('%032x'%(mode+1)),action=dict(begin=lo,ready=hi,actual_frame=41),exit_end=hi+1)
        arms[n]=c;prior=hi+1
        w[n]=WIRE.pack(b'DTDVGN01',c['nonce'].encode(),bytes.fromhex(VMD),c['pid'],c['tid'],
                       mode,mode,mode,0,UINT,18000,mode*18000,mode*2060474,HZ,lo+50,hi-50,
                       54,54,1998054 if mode else 54,1998054,2060474,2060474)+b'DTDVGEND'
    a=dict(base,scope='representative_admission_only',arms=arms,seed_probe=seed_probe)
    t=dict(base,order=list(ORDER),admission_prequalified=True,arms=[])
    for i,(mode,d) in enumerate(zip(MODES,(off[0],on[0],on[1],off[1])),1):
        lo=prior+HZ;hi=lo+int(d*MS);c=row(i+2)
        t['arms'].append(dict(c,mode=mode,arm=i,timing=dict(begin=lo,ready=hi,actual_frame=41),
                              milliseconds=d,exit_end=hi+1))
        prior=hi+1
    hs=lambda z:hashlib.sha256(json.dumps(z,sort_keys=True).encode()).hexdigest()
    am_hash=hs(a)
    proof=dict(status='representative_admission_qualified',exe_sha=t['exe_sha'],seed_sha=t['seed_sha'],
               fixture_sha=t['fixture_sha'],admission_manifest_sha=am_hash,stock_rows=0,snapshot_rows=18000,
               visible_early_and_late_match=True,elapsed_comparison=False)
    proof_hash=hs(proof)
    t.update(admission_manifest_sha=am_hash,admission_validated_sha=proof_hash,
             route_corroboration='same_job_same_pe_sibling_arms')
    return t,a,w,proof,am_hash,proof_hash
def with_wire(w,which,index,new):
    data=list(WIRE.unpack_from(w[which]));data[index]=new
    w[which]=WIRE.pack(*data)+b'DTDVGEND'

class Test(unittest.TestCase):
    def reduced(self,*a):
        t,m,w,p,h,g=roundtrip(*a);return reduce(t,m,w.__getitem__,p,h,g)
    def test_effect_floor_and_output_only_normalized(self):
        o=self.reduced()
        self.assertEqual(o['classification'],'resolved_lower_observed_wait')
        self.assertEqual(o['sequence_ms'],[1000,650,660,1030])
        self.assertEqual(o['effect_floor_ms'],104)
        self.assertEqual(o['minimum_all_pairs_saving_ms'],340)
        self.assertIs(o['seed_probe_isolated'],True)
        self.assertNotIn('fixture_sha',o)
        self.assertNotIn('pid',json.dumps(o))
        self.assertIn('timed child actual route unobserved',o['route_scope'])
    def test_neither_favorable_median_nor_warm_drift_is_enough(self):
        cases=[((1000,1030),(650,1010)),((1000,1030),(896,897)),((930,1190),(750,810))]
        for off,on in cases:
            self.assertEqual(self.reduced(off,on)['classification'],'no_resolved_difference')
    def test_floor_boundary_and_higher_observed(self):
        self.assertEqual(self.reduced((1000,1030),(895,896))['classification'],'resolved_lower_observed_wait')
        self.assertEqual(self.reduced((680,690),(900,910))['classification'],'resolved_higher_observed_wait')
    def test_both_known_seed_closes_and_no_post_history_assumption(self):
        for kind,u,d in [('clean_exit',False,False),('clean_exit',True,False),
                         ('owned_dirty_discard',True,False),('owned_dirty_discard',True,True)]:
            a,b,w,p,h,g=roundtrip()
            b['seed_probe'].update(exit_kind=kind,post_undo=u,post_redo=d)
            self.assertIs(reduce(a,b,w.__getitem__,p,h,g)['seed_probe_isolated'],True)
    def test_all_identity_and_semantic_negatives(self):
        cases=[
          ('wrong order',lambda t,a,w:t.update(order=['A','B','A','B'])),
          ('stale proof hash',lambda t,a,w:t.update(admission_validated_sha='3'*64)),
          ('stale raw admission hash',lambda t,a,w:t.update(admission_manifest_sha='3'*64)),
          ('invalid provenance claim',lambda t,a,w:t.update(route_corroboration='same_timing_child')),
          ('environment boolean alone',lambda t,a,w:w.update(on=b'')),
          ('no independent seed probe',lambda t,a,w:a.pop('seed_probe')),
          ('fabricated baseline in arm',lambda t,a,w:t['arms'][0]['visible'].update(seed_lift=.875)),
          ('fabricated baseline in admission arm',lambda t,a,w:a['arms']['off']['visible'].update(seed_lift=.875)),
          ('bad seed Lift proof',lambda t,a,w:a['seed_probe'].update(seed_lift=.625)),
          ('bad seed Goal proof',lambda t,a,w:a['seed_probe']['seed_goal'].update(goal_on=True)),
          ('already dirty seed history flags',lambda t,a,w:a['seed_probe'].update(initial_undo=True)),
          ('post flag is not boolean',lambda t,a,w:a['seed_probe'].update(post_undo=1)),
          ('wrong seed exit path',lambda t,a,w:a['seed_probe'].update(exit_kind='force_killed')),
          ('seed actor is reused',lambda t,a,w:a['seed_probe'].update(pid=a['arms']['off']['pid'],birth=a['arms']['off']['birth'])),
          ('seed sampling overlaps close',lambda t,a,w:a['seed_probe'].update(end=a['seed_probe']['exit_end'])),
          ('seed process overlaps admission',lambda t,a,w:a['seed_probe'].update(exit_end=a['arms']['off']['action']['begin'])),
          ('different sibling exe',lambda t,a,w:a.update(exe_sha='5'*64)),
          ('different seed PMM',lambda t,a,w:a.update(seed_sha='3'*64)),
          ('sibling different motion',lambda t,a,w:a.update(fixture_sha='9'*64)),
          ('strategy fallback under ON',lambda t,a,w:with_wire(w,'on',8,4)),
          ('memory records missing',lambda t,a,w:with_wire(w,'on',11,23999)),
          ('legacy control incorrect count',lambda t,a,w:with_wire(w,'off',11,18000)),
          ('ready on wrong cursor',lambda t,a,w:with_wire(w,'on',20,2664053)),
          ('wire nonce not sibling',lambda t,a,w:with_wire(w,'on',1,b'1'*32)),
          ('wire actual QPC outside',lambda t,a,w:with_wire(w,'on',14,1)),
          ('late Lift aliases seed missing proof',lambda t,a,w:t['arms'][0]['visible'].update(late_lift=.625)),
          ('early seeded Lift not overwritten',lambda t,a,w:t['arms'][0]['visible'].update(early_lift=.875)),
          ('early IK no change',lambda t,a,w:t['arms'][0]['visible']['early_goal'].update(goal_on=False)),
          ('followup missing',lambda t,a,w:t['arms'][0].update(undo_redo_followup=False)),
          ('arm stale birth',lambda t,a,w:t['arms'][1].update(birth=t['arms'][0]['birth'])),
          ('wrong actual frame',lambda t,a,w:t['arms'][0]['timing'].update(actual_frame=37)),
          ('wrong clock',lambda t,a,w:t['arms'][1].update(frequency=HZ//2)),
          ('stop outside timing envelope',lambda t,a,w:t['arms'][0].update(exit_end=1)),
          ('trusted presented ms tampered',lambda t,a,w:t['arms'][1].update(milliseconds=.001)),
        ]
        for n,mutate in cases:
            t,a,w,p,h,g=roundtrip()
            mutate(t,a,w)
            with self.subTest(n=n),self.assertRaises(ValueError):
                reduce(t,a,w.__getitem__,p,h,g)

if __name__=='__main__':unittest.main()
