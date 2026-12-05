import copy, unittest
from pacing_reduce import Invalid,reduce_window
class Test(unittest.TestCase):
    def sample(self):
        return {"qpc_hz":1000,"sealed":True,"lost":0,"overflow":0,"ui_birth_tid":"p7:t8@123",
          "ordinary_success_present_ends":[5,25,45],
          "exclusive_spans":[
            {"ui_birth_tid":"p7:t8@123","kind":"sleep","start":7,"end":22,"requested_ms":7},
            {"ui_birth_tid":"p7:t8@123","kind":"present","start":22,"end":25},
            {"ui_birth_tid":"p7:t8@123","kind":"scene","start":32,"end":42},
            {"ui_birth_tid":"p7:t8@123","kind":"present","start":42,"end":45}],
          "scheduler":{"schema":"dtd_pacing_sched_join_v1","qualified":True,"lost":0,
            "qpc_alignment_verified":True,"lost_log_buffers":0,"lost_realtime_buffers":0,
            "same_runner_boot_trace_session":True,"generation_independently_verified":True,"coverage_complete":True,
            "qpc_hz":1000,"begin":1,"end":47,"ui_birth_tid":"p7:t8@123","exact_sleep_joins":[
            {"ui_birth_tid":"p7:t8@123","sleep_start":7,"sleep_end":22,"switch_out":8,"ready":17,"switch_in":21,
             "sole_chain_in_sleep":True,"old_thread_state":"Waiting","switch_out_id":71,"ready_id":72,"switch_in_id":73,"switch_out_reason":"DelayExecution"}]}}
    def red(self,x):return reduce_window(x,required_gaps=2,minimum_slow=2)
    def test_exclusive(self):
        r=self.red(self.sample()); self.assertTrue(r["all_slow_sleep_split"])
        v=r["slow_total_ms"]
        self.assertEqual([v[k] for k in ("blocked_excess","blocked_non_excess","ready_delay","sleep_call_edges","present","scene","unattributed")],[2,7,4,2,6,10,9])
        self.assertEqual(sum(z for k,z in v.items() if k!="sleep_wall_excess"),40)
    def test_loss_falls_back(self):
        x=self.sample();x["scheduler"]["lost"]=1
        r=self.red(x);self.assertFalse(r["all_slow_sleep_split"])
        self.assertEqual(r["slow_total_ms"]["sleep_wall_excess"],8)
        self.assertIsNone(r["slow_total_ms"]["ready_delay"])
    def test_ambiguous_wait_reason(self):
        x=self.sample(); x["scheduler"]["exact_sleep_joins"][0]["switch_out_reason"]="UserRequest"
        r=self.red(x); self.assertIsNone(r["slow_total_ms"]["blocked_excess"])
        self.assertEqual(r["slow_total_ms"]["sleep_unsplit"],15)
    def test_clock_or_lifecycle_missing_is_unknown(self):
        for key in ("qpc_alignment_verified","generation_independently_verified","coverage_complete"):
            x=self.sample();x["scheduler"][key]=False
            self.assertIsNone(self.red(x)["slow_total_ms"]["ready_delay"])
    def test_sleep_zero(self):
        x=self.sample();x["exclusive_spans"][0]["requested_ms"]=0
        self.assertEqual(self.red(x)["slow_total_ms"]["blocked_excess"],0)
    def test_fails_closed(self):
        cases=[lambda s:s["exclusive_spans"][0].update(end=23),
               lambda s:s["exclusive_spans"][0].update(start=4),
               lambda s:s["exclusive_spans"][0].update(ui_birth_tid="reused"),
               lambda s:s["scheduler"]["exact_sleep_joins"][0].update(ready=22),
               lambda s:s.update(overflow=1),
               lambda s:s["scheduler"]["exact_sleep_joins"].append(copy.copy(s["scheduler"]["exact_sleep_joins"][0]))]
        for alter in cases:
            x=self.sample();alter(x)
            with self.assertRaises(Invalid): self.red(x)
if __name__=="__main__":unittest.main()
