#!/usr/bin/env python3
"""Every static check and Luau suite, from one list, with all failures reported at the end.

    python3 tools/run_tests.py                 # needs luau, luau-compile and luau-analyze on PATH

New suites are picked up by name: tests/luau/run-*.luau.
"""
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANALYZE = [
    "src/ReplicatedStorage/HaxballLab/GuiStadiumScene/init.luau",
    "src/ReplicatedStorage/HaxballLab/LobbyWorld/init.luau",
    "src/ServerScriptService/HaxballLab/LobbyRoom/init.luau",
]


def run(name, command, failed, timeout=300):
    started = time.time()
    try:
        done = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
        code, output = done.returncode, done.stdout + done.stderr
    except subprocess.TimeoutExpired:
        code, output = "timeout", ""
    passed = code == 0
    print("%s %-55s %5.1f s" % ("ok  " if passed else "FAIL", name, time.time() - started), flush=True)
    if not passed:
        failed.append(name)
        print("\n".join(output.splitlines()[-30:]))


def main():
    failed = []
    scripts = sorted(p.relative_to(ROOT).as_posix() for base in ("src", "tests") for p in (ROOT / base).rglob("*.luau"))
    broken = [s for s in scripts
              if subprocess.run(["luau-compile", "--null", s], cwd=ROOT, capture_output=True).returncode != 0]
    print("%s compile %d scripts" % ("FAIL" if broken else "ok  ", len(scripts)))
    if broken:
        failed.append("compile: " + ", ".join(broken))
    for path in ANALYZE:
        run("analyze " + path.split("/")[-2], ["luau-analyze", path], failed)
    run("sealed showcase physics", [sys.executable, "tools/showcase_seal.py"], failed)
    run("source checks", [sys.executable, "tools/source_checks.py"], failed)
    run("simulator Python regressions", [sys.executable, "-m", "unittest", "discover", "-s", "sim/tests"], failed)
    suites = sorted((ROOT / "tests/luau").glob("run-*.luau"))
    for suite in suites:
        run(suite.name, ["luau", suite.relative_to(ROOT).as_posix()], failed)
    print("\n%d suites, %d failures%s" % (len(suites), len(failed), ": " + "; ".join(failed) if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
