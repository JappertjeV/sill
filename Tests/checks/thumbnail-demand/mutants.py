"""Mutants of ThumbnailPolicy.swift (Sources/StreamProtocol): each changes it in one place, is compiled with the check
(main.swift) and must make it fail. A mutant that does not compile is not counted as caught.
usage: mutants.py"""
import os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "thumbnail-demand")
os.makedirs(OUT, exist_ok=True)
SRC = os.path.join(ROOT, "Sources/StreamProtocol/ThumbnailPolicy.swift")
WITH = [os.path.join(ROOT, "Sources/StreamProtocol/DeviceTakes.swift"), os.path.join(ROOT, "Sources/SillHost/CatalogLook.swift")]
orig = open(SRC).read()
WANTED = "devices.isEmpty || devices.contains(where: \\.takesThumbnails)"
SIGHT = "strips > 0 && !underSettings && !inBackground"
MUTANTS = [
    ("always wanted", WANTED, "true"),
    ("only while every device shows it", WANTED, "devices.allSatisfy(\\.takesThumbnails)"),
    ("none wanted before a device", WANTED, "devices.contains(where: \\.takesThumbnails)"),
    ("a device's picture read for its strip", WANTED, "devices.isEmpty || devices.contains(where: \\.takesPicture)"),
    ("in sight with no strip", SIGHT, "!underSettings && !inBackground"),
    ("in sight with one strip only", SIGHT, "strips == 1 && !underSettings && !inBackground"),
    ("in sight under Settings", SIGHT, "strips > 0 && !inBackground"),
    ("in sight in the background", SIGHT, "strips > 0 && !underSettings"),
    ("the same picture drawn again", "        if shown, jpegs[window] == jpeg { return false }\n", ""),
    ("the same picture not drawn though none shows", "if shown, jpegs", "if jpegs"),
    ("the bytes not kept", "        jpegs[window] = jpeg\n", ""),
    ("a closed window's bytes kept", "        jpegs = jpegs.filter { live.contains($0.key) }\n", ""),
    ("the open windows' bytes dropped", "live.contains($0.key)", "!live.contains($0.key)"),
]
caught = 0
for name, old, new in MUTANTS:
    if orig.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {orig.count(old)} times)"); continue
    src = os.path.join(OUT, "ThumbnailPolicy.swift")
    open(src, "w").write(orig.replace(old, new, 1))
    exe = os.path.join(OUT, "mutant")
    if os.path.exists(exe): os.remove(exe)
    c = subprocess.run(["swiftc", "-O", src, *WITH, os.path.join(SP, "main.swift"), "-o", exe], capture_output=True, text=True)
    if c.returncode != 0:
        print(f"{name}: did not compile: {c.stderr.strip().splitlines()[0] if c.stderr.strip() else ''}"); continue
    r = subprocess.run([exe], capture_output=True, text=True, timeout=600)
    failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
    if r.returncode != 0:
        caught += 1
        print(f"{name}: caught ({failed[0][:110] if failed else f'exit {r.returncode}'})")
    else:
        print(f"{name}: NOT CAUGHT")
os.remove(os.path.join(OUT, "ThumbnailPolicy.swift"))
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) else 1)
