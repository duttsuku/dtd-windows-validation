"""Drive the owned workload and emit only a PASS/FAIL label, never raw counters."""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("assess", HERE / "assess-thread-identity-aba.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("executable", type=Path)
parser.add_argument("cases", nargs="*", choices=("persistent", "phase-sensitive"))
args = parser.parse_args()
with tempfile.TemporaryDirectory(prefix="dtd-fixture-") as raw:
    for case in args.cases or ("persistent", "phase-sensitive"):
        folder = Path(raw) / case
        subprocess.run([str(args.executable.resolve()), case, str(folder)], check=True, timeout=35)
        result = mod.assess([
            json.loads((folder / (label + ".json")).read_text(encoding="utf-8"))
            for label in mod.PHASES
        ])
        expected = "dominant_thread_generations" if case == "persistent" else "inconclusive"
        generations = 3 if case == "persistent" else 1
        if (result["status"] != expected or not result["window_counters_valid"]
                or len(result["persistent_generations"]) != generations):
            # Static label only; never expose local records in workflow output.
            raise SystemExit(f"FAIL: {case}: counters or expected attribution did not confirm")
        print(f"PASS: {case}")
