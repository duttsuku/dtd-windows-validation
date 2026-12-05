import runpy
import unittest
from pathlib import Path

calibrate=runpy.run_path(str(Path(__file__).with_name("calibrate-etw-clock.py")))["calibrate"]
HZ=10_000_000
ORIGIN=8_000_000_000


def fixture(units=1_000, jitter=30_000):
    return dict(frequency=HZ, anchors=[
        dict(token=f"dtd-{'1'*32}-{i}",trace_stamp=t*units,qpc_before=ORIGIN+t*HZ-jitter,
             qpc_after=ORIGIN+t*HZ+jitter) for i,t in enumerate((1,6,12,20), 1)],
             windows=[dict(label="play-a",frequency=HZ,inner_begin=ORIGIN+3*HZ,inner_end=ORIGIN+11*HZ),
                      dict(label="stopped",frequency=HZ,inner_begin=ORIGIN+12*HZ,inner_end=ORIGIN+19*HZ)])


class TestCalibration(unittest.TestCase):
    def test_each_unit_maps_to_microseconds(self):
        for rate,unit in ((1_000,"ms"),(1_000_000,"us"),(1_000_000_000,"ns")):
            with self.subTest(unit=unit):
                result=calibrate(fixture(rate))
                self.assertEqual(result["exported_stamp_unit"],unit)
                self.assertGreater(result["windows"][0]["range_start_us"],3_000_000)
                self.assertLess(result["windows"][0]["range_end_us"],11_000_000)
                self.assertLessEqual(result["clock_margin_us"],8_000)

    def test_bad_units_or_clock_fail_closed(self):
        p=fixture()
        p["anchors"][2]["trace_stamp"] += 1000
        with self.assertRaises(ValueError):
            calibrate(p)

    def test_cross_trace_or_replayed_token_rejected(self):
        for token in ("dtd-"+"2"*32+"-4","dtd-"+"1"*32+"-1"):
            p=fixture()
            p["anchors"][3]["token"]=token
            with self.subTest(token=token), self.assertRaises(ValueError):
                calibrate(p)

    def test_reject_late_marker(self):
        with self.assertRaises(ValueError):
            calibrate(fixture(jitter=2_000_000))

    def test_do_not_extrapolate(self):
        p=fixture()
        p["windows"][-1]["inner_end"]=ORIGIN+21*HZ
        with self.assertRaises(ValueError):
            calibrate(p)


if __name__=="__main__":
    unittest.main()
