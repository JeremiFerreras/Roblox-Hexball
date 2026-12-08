#!/usr/bin/env python3
"""Runs the simulator scenarios and writes a report.

    python3 sim/run.py                     # every scenario
    python3 sim/run.py smoke mobile        # some of them
    python3 sim/run.py --luau path/to/luau

Output (build/sim/report): report.md, results.json, screenshots, videos and plots.
Exit status 1 when a check fails, a script errors or a scenario does not finish.
"""
import argparse
import json
import os
import pathlib
import shlex
import subprocess
import sys
import time

SIM = pathlib.Path(__file__).resolve().parent
ROOT = SIM.parent
sys.path.insert(0, str(SIM))
import bundle  # noqa: E402
import render  # noqa: E402
import report  # noqa: E402
import sheets  # noqa: E402


def run_scenario(name, work, luau, timeout):
    entry = work / ("entry_%s.luau" % name)
    up = os.path.relpath(SIM, work).replace(os.sep, "/")
    if not up.startswith("."):
        up = "./" + up
    entry.write_text(
        'local Harness = require("%s/runtime/harness")\n'
        'local bundle = require("./game")\n'
        'local scenario = require("%s/scenarios/%s")\n'
        'Harness.main(bundle, scenario, "%s")\n' % (up, up, name, name),
        encoding="utf-8")
    log = work / ("%s.log" % name)
    started = time.time()
    with open(log, "w", encoding="utf-8") as sink:
        try:
            status = subprocess.run(luau + [str(entry)], stdout=sink, stderr=subprocess.STDOUT, cwd=ROOT,
                                    timeout=timeout).returncode
        except subprocess.TimeoutExpired:
            status = "timeout"
    return log, status, time.time() - started


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenarios", nargs="*", help="names from sim/scenarios (default: all)")
    parser.add_argument("--luau", default=os.environ.get("LUAU", "luau -O2"), help="Luau interpreter command")
    parser.add_argument("--src", default=str(ROOT / "src"))
    parser.add_argument("--out", default=str(ROOT / "build/sim"))
    parser.add_argument("--timeout", type=int, default=180, help="maximum seconds per scenario before a diagnostic timeout")
    parser.add_argument("--no-render", action="store_true", help="skip screenshots and videos")
    args = parser.parse_args()

    available = sorted(path.stem for path in (SIM / "scenarios").glob("*.luau"))
    chosen = args.scenarios or available
    unknown = [name for name in chosen if name not in available]
    if unknown:
        parser.error("unknown scenario(s) %s; available: %s" % (", ".join(unknown), ", ".join(available)))

    work = pathlib.Path(args.out).resolve()
    out = work / "report"
    out.mkdir(parents=True, exist_ok=True)
    text, count = bundle.build(pathlib.Path(args.src))
    (work / "game.luau").write_text(text, encoding="utf-8")
    print("bundled %d game scripts" % count, flush=True)

    results = []
    for name in chosen:
        print("== %s" % name, flush=True)
        log, status, seconds = run_scenario(name, work, shlex.split(args.luau), args.timeout)
        result = report.parse(name, log, None if args.no_render else render.Media(out))
        result["status"], result["wall"] = status, seconds
        if status != 0 or not result["done"]:
            tail = log.read_text(encoding="utf-8", errors="replace").splitlines()[-25:]
            result["crash"] = "\n".join(line[:300] for line in tail if not line.startswith("@@FRAME"))
        results.append(result)
        failed = [check for check in result["checks"] if check["failed"]]
        print("   %s in %.0f s: %d checks passed, %d failed" % (
            "ok" if result["ok"] else "FAILED", seconds, len(result["checks"]) - len(failed), len(failed)),
            flush=True)
        for check in failed:
            print("   x %s: %s" % (check["name"], check["detail"][:400]))
        # Name every passed check too: the log is then enough to see which one a run did not reach.
        for check in result["checks"]:
            if not check["failed"]:
                print("   + %s (%d)" % (check["name"], check["passed"]))
        if result.get("crash"):
            print(result["crash"])

    (out / "results.json").write_text(json.dumps(results, ensure_ascii=False, indent=1), encoding="utf-8")
    (out / "report.md").write_text(report.markdown(results), encoding="utf-8")
    sheets.export(results, out)
    print("report: %s" % (out / "report.md"))
    return 0 if all(result["ok"] for result in results) else 1


if __name__ == "__main__":
    sys.exit(main())
