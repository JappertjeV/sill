"""Mutants of ThumbnailPolicy.swift (Sources/StreamProtocol), each compiled with the check (main.swift), and of the lines the
check reads as text, each in a copy of those files: every one changes one place and must make the check fail. A mutant that does not compile is not counted as caught.
usage: mutants.py"""
import os, shutil, subprocess, sys, tempfile
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "thumbnail-demand")
os.makedirs(OUT, exist_ok=True)
SRC = os.path.join(ROOT, "Sources/StreamProtocol/ThumbnailPolicy.swift")
WITH = [os.path.join(ROOT, "Sources/StreamProtocol/DeviceTakes.swift"), os.path.join(ROOT, "Sources/StreamProtocol/TrackpadOnly.swift"),
        os.path.join(ROOT, "Sources/SillHost/CatalogLook.swift")]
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
CATALOG, SERVER, COORDINATOR, CLIENT = ("Sources/SillHost/WindowCatalog.swift", "Sources/SillHost/StreamServer.swift",
                                        "Sources/SillHost/StreamCoordinator.swift", "iOSClient/StreamClient.swift")
WIRING = [
    ("W1 a pass whoever looks", CATALOG, "        guard thumbnailsShown else { return }\n", ""),
    ("W2 a pass under way goes on", CATALOG, " || !thumbnailsShown { return }", " { return }"),
    ("W3 a closed window's sent", CATALOG, "            guard listed.contains(where: { $0.id == w.windowID }) else { continue }\n", ""),
    ("W4 in sight again, no pass", CATALOG, "        didSet { if thumbnailsShown && !oldValue { lookNow() } }\n", ""),
    ("W5 the catalog never told", COORDINATOR, "self?.catalog.thumbnailsShown = shown", "_ = shown"),
    ("W6 told of nothing", SERVER, "        onThumbnailsShownChanged?(now)\n", ""),
    ("W7 a device that leaves not looked at", SERVER, "        updateThumbnailsShown()\n        if client.audioCodec", "        if client.audioCodec"),
    ("W8 the bytes never pruned", CLIENT, "                self.thumbnailData.keep(only: live)\n", ""),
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
for name, file, old, new in WIRING:
    with tempfile.TemporaryDirectory() as t:
        for f in (CATALOG, SERVER, COORDINATOR, CLIENT):
            os.makedirs(os.path.dirname(os.path.join(t, f)), exist_ok=True); shutil.copy(os.path.join(ROOT, f), os.path.join(t, f))
        text = open(os.path.join(t, file)).read()
        if text.count(old) != 1:
            print(f"{name}: NOT APPLIED (pattern found {text.count(old)} times)"); continue
        open(os.path.join(t, file), "w").write(text.replace(old, new, 1))
        # The check itself, built by run.sh just before.
        r = subprocess.run([os.path.join(OUT, "check")], capture_output=True, text=True, env={**os.environ, "SILL_CHECK_ROOT": t})
        failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if r.returncode != 0: caught += 1
        print(f"{name}: " + (f"caught ({failed[0][:110]})" if failed else "NOT CAUGHT"))
print(f"{caught} of {len(MUTANTS) + len(WIRING)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) + len(WIRING) else 1)
