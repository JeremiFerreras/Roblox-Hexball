#!/usr/bin/env python3
"""Checks the emulation against Roblox's published API dump.

The simulator is only trustworthy if the names it accepts exist in Roblox. This reads
results.json and fails when the game wrote a property or used an enum item that Roblox does not
have; members modelled by the simulator but missing from the dump are listed as warnings.
Needs internet access (GitHub Actions); pass --dump to use a local copy.
"""
import argparse
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
# A class the game depends on; a dump without it is older than the game.
SENTINEL_CLASS = "UnreliableRemoteEvent"


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "simple-soccer-sim"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def version_dump():
    """Dump of the Studio release Roblox is shipping right now."""
    info = json.loads(fetch("https://clientsettingscdn.roblox.com/v2/client-version/WindowsStudio64"))
    return "https://setup.rbxcdn.com/%s-API-Dump.json" % info["clientVersionUpload"]


def mirror_dump():
    return "https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/API-Dump.json"


def load_dump(path):
    if path:
        return json.loads(pathlib.Path(path).read_text(encoding="utf-8")), str(path)
    failures = []
    for source in (version_dump, mirror_dump):
        try:
            url = source()
            dump = json.loads(fetch(url))
            # Roblox still serves outdated dumps from some old addresses; validating against one
            # would pass or fail for the wrong reasons.
            if not any(entry["Name"] == SENTINEL_CLASS for entry in dump["Classes"]):
                raise ValueError("%s is outdated (no %s)" % (url, SENTINEL_CLASS))
            return dump, url
        except Exception as error:  # noqa: BLE001 - any problem falls through to the next source
            failures.append(str(error))
    raise RuntimeError("; ".join(failures))


def check(dump, api):
    classes = {entry["Name"]: entry for entry in dump["Classes"]}
    enums = {entry["Name"]: {item["Name"] for item in entry["Items"]} for entry in dump["Enums"]}

    def member(class_name, name):
        while class_name in classes:
            for found in classes[class_name]["Members"]:
                if found["Name"] == name:
                    return found
            class_name = classes[class_name].get("Superclass")
        return None

    errors, warnings = [], []
    for key in sorted(api["properties"]):
        class_name, name = key.split(".", 1)
        found = member(class_name, name)
        if class_name not in classes:
            errors.append("class %s does not exist (property write %s)" % (class_name, key))
        elif not found or found["MemberType"] not in ("Property", "Callback"):
            errors.append("%s is not a Roblox property" % key)
    for key in sorted(api["enums"]):
        enum_name, item = key.split(".", 1)
        if item not in enums.get(enum_name, ()):
            errors.append("Enum.%s does not exist" % key)
    for key in sorted(api["model"]):
        class_name, name = key.split(".", 1)
        if class_name not in classes:
            warnings.append("modelled class %s is not in the dump" % class_name)
        elif not member(class_name, name):
            warnings.append("modelled member %s is not in the dump" % key)
    return errors, sorted(set(warnings))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", default=str(ROOT / "build/sim/report/results.json"))
    parser.add_argument("--dump", help="local API-Dump.json")
    args = parser.parse_args()
    results = json.loads(pathlib.Path(args.results).read_text(encoding="utf-8"))
    api = {"properties": set(), "enums": set(), "model": set()}
    for result in results:
        for key, values in (result.get("api") or {}).items():
            api[key].update(values)
    if not api["properties"]:
        print("no API usage recorded in %s" % args.results)
        return 1
    lines = ["", "## Validación contra la API de Roblox", ""]
    try:
        dump, source = load_dump(args.dump)
    except Exception as error:  # noqa: BLE001
        lines.append("⚠️ No se pudo descargar el volcado de la API; esta validación no se hizo (%s)." % error)
        status = 0
        print("::warning::API dump unavailable: %s" % error)
    else:
        errors, warnings = check(dump, api)
        lines.append("Fuente: %s" % source)
        lines.append("")
        lines.append("%d escrituras de propiedades y %d elementos de Enum usados por el juego: %s." % (
            len(api["properties"]), len(api["enums"]),
            "todos existen en Roblox" if not errors else "%d NO existen" % len(errors)))
        lines += ["- ❌ " + text for text in errors]
        if warnings:
            lines += ["", "Miembros del simulador que el volcado no lista:", ""] + ["- ⚠️ " + t for t in warnings]
        status = 1 if errors else 0
    text = "\n".join(lines) + "\n"
    print(text)
    report = pathlib.Path(args.results).with_name("report.md")
    if report.exists():
        with open(report, "a", encoding="utf-8") as stream:
            stream.write(text)
    return status


if __name__ == "__main__":
    sys.exit(main())
