#!/usr/bin/env python3
"""Guards the sealed physics of the menu showcase (src/.../HaxballLab/ShowcasePhysics).

    python tools/showcase_seal.py            verify that the sealed files are untouched
    python tools/showcase_seal.py --reseal   accept a deliberate change and record new fingerprints
"""
import argparse, hashlib, json, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
BUNDLE = ROOT / 'src/ReplicatedStorage/HaxballLab/ShowcasePhysics'
SEAL = ROOT / 'tools/showcase_seal.json'
FILES = ('Core/init.luau', 'Profile/init.luau', 'Reference/init.luau')

def fingerprint(name):
    # Line endings may change between Windows and Linux checkouts without changing the physics.
    source = (BUNDLE / name).read_bytes().replace(b'\r\n', b'\n')
    if b'require(' in source:
        sys.exit(f'SEAL BROKEN: {name} must be self-contained, but it requires another module')
    return hashlib.sha256(source).hexdigest()

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--reseal', action='store_true')
    args = parser.parse_args()
    current = {name: fingerprint(name) for name in FILES}
    if args.reseal:
        SEAL.write_text(json.dumps(current, indent=2) + '\n', encoding='utf-8')
        print('Showcase physics resealed. Run the Luau tests: every play must still end in a goal.')
    else:
        sealed = json.loads(SEAL.read_text(encoding='utf-8'))
        changed = [name for name in FILES if sealed.get(name) != current[name]]
        if changed:
            sys.exit('SEAL BROKEN: ' + ', '.join(changed) + ' changed. The menu demos depend on these exact '
                     'physics; edit the live modules instead, or run with --reseal if this is deliberate.')
        print('PASS: sealed showcase physics is intact')
