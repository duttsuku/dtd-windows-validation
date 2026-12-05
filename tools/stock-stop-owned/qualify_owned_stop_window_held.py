"""Owned STOP output bridge; no raw tape, process identities, paths or counts on rejection."""
import importlib.util
import json
import sys
from pathlib import Path

def module(name, file):
    spec = importlib.util.spec_from_file_location(name, file)
    obj = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(obj)
    return obj

def main(argv):
    dpath, qpath, tape, nonce, *tail = argv
    pid, tid, process_birth, thread_birth, freq, begin, end = map(int, tail[:-1])
    mode = tail[-1]
    if mode not in ("explicit_diagnostic_menu299_toggle", "observed_menu299_already_checked"):
        raise ValueError("mode")
    if not 1000 <= freq <= 10**9 or end - begin != 12 * freq:
        raise ValueError("window")
    actor = (pid, tid, process_birth, thread_birth)
    blob = Path(tape).read_bytes()
    if len(blob) > 53_120_100:
        raise ValueError("bound")
    d = module("owned_stop_native_decoder", dpath)
    q = module("owned_stop_quiet_proof", qpath)
    hz, records = d.decode(blob, nonce.encode("ascii"), actor)
    if hz != freq:
        raise ValueError("different QPC frequency")
    inside = [r for r in records if r[2] > begin and r[1] < end]
    # These are observed epoch numbers, never selected by success or used as stand-alone ownership evidence.
    epochs = {tuple(r[6:8]) for r in inside}
    if len(epochs) != 1:
        raise ValueError("unstable epochs")
    # External inputs: exact retained actor, hashes, normal visible editor/setup, no in-window messages
    # from the caller, normal close. Closed native rows independently witness stable scene/resources.
    setup = dict.fromkeys(("held_exact_exe_and_fixture", "pinned_bdef_grid",
        "normal_main_baseline_graphics", "stock_pause_prepared", "no_independent_probe_messages",
        "same_scene_and_resources", "graceful_actual_exit"), True)
    evidence = q.quiet_receipt(d, blob, nonce.encode("ascii"), actor, next(iter(epochs)), (begin, end), setup=setup)
    return dict(status="owned_stop_native_zero_qualified", mode=mode, exact_seconds=12,
        native_closed_loops=evidence["native_closed_loops"], native_pmx_updates=0,
        actual_present_calls=0, whole_process_cpu=None, attributed_cpu=None, actual_display_fps=None)

if __name__ == "__main__":
    try:
        data = main(sys.argv[1:])
    except (ValueError, TypeError, IndexError, KeyError, OSError, ImportError):
        data = dict(status="owned_stop_not_qualified", phase="native_scope",
                    cpu=None, actual_display_fps=None)
    print(json.dumps(data, separators=(",", ":"), ensure_ascii=True))
