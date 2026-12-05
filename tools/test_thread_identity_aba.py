import runpy
import unittest
from pathlib import Path

m = runpy.run_path(str(Path(__file__).with_name("assess-thread-identity-aba.py")))
assess, PHASES = m["assess"], m["PHASES"]


def phases():
    return [
        dict(format=1, label=label, pid=42, process_created_100ns=100, frequency=10, window_tid=1,
             outer_begin=101+100*i, inner_begin=102+100*i,
             inner_end=180+100*i, outer_end=181+100*i, process_cpu=1.0,
             threads=[dict(Tid=tid, Created100ns=100+tid, User=cpu, Kernel=0., Total=cpu)
                      for tid, cpu in ((1, .03), (2, .32), (3, .33), (4, .32))])
        for i, label in enumerate(PHASES)
    ]


class ThreadIdentityTest(unittest.TestCase):
    def test_same_three_threads_are_dominant(self):
        out = assess(phases())
        self.assertEqual(out["status"], "dominant_thread_generations")
        self.assertEqual([t["tid"] for t in out["persistent_generations"]], [2, 3, 4])
        self.assertEqual(out["phases"][0]["persistent_share"], .97)

    def test_reused_tid_excluded(self):
        windows = phases()
        windows[1]["threads"][2]["Created100ns"] += 100
        result = assess(windows)
        self.assertEqual(result["status"], "inconclusive")
        self.assertEqual([t["tid"] for t in result["persistent_generations"]], [2, 4])

    def test_sparse_samples_inconclusive(self):
        windows = phases()
        windows[2]["threads"] = windows[2]["threads"][:2]
        self.assertFalse(assess(windows)["window_counters_valid"])

    def test_prevent_cross_process(self):
        for key in ("pid", "process_created_100ns", "frequency", "window_tid"):
            windows = phases()
            windows[2][key] += 1
            with self.subTest(key=key), self.assertRaises(ValueError):
                assess(windows)

    def test_prevent_phase_overlap(self):
        windows = phases()
        windows[1]["outer_begin"] = windows[0]["outer_end"]
        with self.assertRaises(ValueError):
            assess(windows)


if __name__ == "__main__":
    unittest.main()
