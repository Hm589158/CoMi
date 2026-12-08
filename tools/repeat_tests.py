"""C1: 20 runs of each named test; preserve every log and report failures without retries."""
import concurrent.futures
import os
from pathlib import Path
import subprocess
import sys

names = sys.argv[1:] or ["koh_test", "skills_test", "hero_skills_810_test", "weapon_fx_test"]
output = Path(os.environ.get("COMI_REPEAT_LOGS", "/tmp/comi-repeat-tests"))
output.mkdir(parents=True, exist_ok=True)
godot = os.environ.get("GODOT_BIN", "godot")


def run(job):
    name, number = job
    env = os.environ.copy()
    # Godot's standard user data and this environment's wrapper both stay isolated.
    data = output / "data" / name / str(number)
    data.mkdir(parents=True, exist_ok=True)
    env["XDG_DATA_HOME"] = str(data)
    env["COMI_QA_DATA_HOME"] = str(data)
    log = output / f"{name}-{number:02}.log"
    with log.open("w") as stream:
        try:
            result = subprocess.run(
                [godot, "--headless", "--path", ".", "--script", f"tools/{name}.gd"],
                env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=180,
            )
            contents = log.read_text()
            failed = result.returncode != 0 or any(
                error in contents for error in ["FAIL", "SCRIPT ERROR", "Parse Error"]
            )
        except Exception as error:
            stream.write(str(error))
            failed = True
    return name, number, failed


jobs = [(name, number) for number in range(1, 21) for name in names]
failures = []
counts = dict.fromkeys(names, 0)
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    for name, number, failed in pool.map(run, jobs):
        if failed:
            failures.append((name, number))
        else:
            counts[name] += 1
        print(f"{name} run={number:02} {'FAIL' if failed else 'PASS'}", flush=True)
print("Successful runs:", counts, "Failures:", failures, flush=True)
sys.exit(bool(failures))
