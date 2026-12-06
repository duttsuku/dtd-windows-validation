"""Validate paired VB witness stdout; synthetic transport evidence only."""
import math
import re
import sys

ORDER = ['managed', 'main_only', 'paired_plus_hud', 'main_only', 'managed']
NUM = r'[0-9]{1,9}\.[0-9]{5}'
ARM = re.compile(rf'arm=([a-z_]+) frames=180 lock_p95_ms=({NUM}) submit_p95_ms=({NUM}) '
                 rf'frame_avg_ms=({NUM}) terminal_readback_ms=({NUM}) '
                 rf'plus_tail_ms_per_frame=({NUM}) rgb_match=1')
DEVICE = re.compile(r'adapter_vendor=([0-9a-f]{4,8}) adapter_device=([0-9a-f]{4,8}) '
                    r'device_type_request=HAL physical_gpu_proven=0')
END = 'whole_rgb_matches=1 nonempty_main_edge_hud=1 motion_witness=1 reset_recreate_matches=1 presented_frames=0'

def parse(raw):
    rows = raw.splitlines()
    if len(rows) != 7 or rows[-1] != END:
        raise ValueError('truncated, extra or failed witness')
    device = DEVICE.fullmatch(rows[0])
    if not device:
        raise ValueError('missing adapter evidence or unjustified physical GPU assertion')
    arms = []
    for expect, line in zip(ORDER, rows[1:-1]):
        m = ARM.fullmatch(line)
        if not m or m[1] != expect:
            raise ValueError('wrong arm ordering, coverage or fields')
        lock, submit, frame, tail, incl = map(float, m.groups()[1:])
        if frame <= 0 or incl <= 0 or any(not math.isfinite(x) for x in (lock, submit, frame, tail, incl)):
            raise ValueError('invalid clock')
        if abs(frame + tail / 180 - incl) > 0.000015:
            raise ValueError('inconsistent total')
        arms.append(dict(lock=lock, submit=submit, frame=frame, tail=tail, incl=incl))
    left,right = arms[0]['incl'],arms[-1]['incl']
    pair = arms[2]['incl']
    # Preliminary signal only: one pair arm, not a confidence bound or release gate.
    stable = abs(left-right) / max(left,right) <= 0.05
    lower = stable and pair <= min(left,right) * 0.95 and pair < min(arms[1]['incl'],arms[3]['incl'])
    return dict(vendor=device[1], device=device[2], physical_gpu_proven=False,
                displayed_fps_measured=False, stable_managed_baselines=stable,
                preliminary_paired_transport_signal=lower, arms=arms)

def selftest():
    template = 'arm={} frames=180 lock_p95_ms=0.10000 submit_p95_ms=0.20000 frame_avg_ms={:.5f} terminal_readback_ms=0.18000 plus_tail_ms_per_frame={:.5f} rgb_match=1'
    head = 'adapter_vendor=1414 adapter_device=008c device_type_request=HAL physical_gpu_proven=0'
    def sample(values):
        return '\n'.join([head]+[template.format(m,t,t+0.001) for m,t in zip(ORDER,values)]+[END])
    good = sample([1.0,.98,.81,.99,1.01])
    assert parse(good)['preliminary_paired_transport_signal']
    assert not parse(sample([1.0,.98,.81,.99,1.08]))['preliminary_paired_transport_signal']
    assert not parse(sample([1.0,.98,.99,.99,1.01]))['preliminary_paired_transport_signal']
    for bad in (good.rsplit('\n',1)[0], good+'\nnoise',good.replace('physical_gpu_proven=0','physical_gpu_proven=1'),
                good.replace('frames=180','frames=181',1),good.replace('managed','main_only',1),
                good.replace('rgb_match=1','rgb_match=0',1),good.replace('0.81100','0.90000',1),
                good.replace('reset_recreate_matches=1','reset_recreate_matches=0'),
                good.replace('lock_p95_ms=0.10000','lock_p95_ms=nan',1)):
        try:
            parse(bad)
        except ValueError:
            continue
        raise AssertionError('accepted malformed witness')
    print('12 contract examples passed')

if __name__ == '__main__':
    import json
    if sys.argv[1:] == ['--self-test']:
        selftest()
    elif sys.argv[1:]:
        raise SystemExit('usage: python validate.py < witness.stdout')
    else:
        print(json.dumps(parse(sys.stdin.read()),indent=2))

