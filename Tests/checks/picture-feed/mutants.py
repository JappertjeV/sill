"""Mutants of HEVCDisplayView.swift: each changes it in one place, is built with the check and must make it fail.
usage: mutants.py RUN.SH"""
import os
import subprocess
import sys
import tempfile
RUN = sys.argv[1]
VIEW = "iOSClient/HEVCDisplayView.swift"
MUTANTS = [
    ("every frame to the covered layer too", "        guard systemFeed == .stream else {\n", "        guard systemFeed != .nothing else {\n"),
    ("no picture shared as frames come", "if systemFeed == .decoded { shareSoon() }", ""),
    ("no bridge", "        if bridges { bridge = ownRenderer }\n", ""),
    ("the bridge goes on after the keyframe", "                stopSharing()           // the layer decodes for itself from here on\n", ""),
    ("a paused picture goes on", "        guard !frozen, let image = (systemFeed", "        guard let image = (systemFeed"),
    ("the bridge outlives a pause", "        stopSharing()       // paused: a bridge ends too, since it misses the frames in between\n", ""),
    ("the bridge outlives the lock", "        stopSharing()                   // no picture from before the lock comes after the flush\n", ""),
    ("nothing at once when offered", "            shareDecoded()\n            shareSoon()\n        }\n", "        }\n"),
    ("the layer keeps a picture no longer offered", "if system == .nothing, !handover.keepSystem { displayLayer.flushAndRemoveImage() }", ""),
    ("a keyframe asked for to be offered", "let starts = (system == .stream && systemFeed != .stream)", "let starts = system != systemFeed"),
    ("no keyframe asked for as Picture in Picture starts", "let starts = (system == .stream && systemFeed != .stream)", "let starts = false"),
]
caught = 0
source = open(VIEW).read()
for name, old, new in MUTANTS:
    if source.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {source.count(old)} times)")
        continue
    with tempfile.TemporaryDirectory() as t:
        view = os.path.join(t, "HEVCDisplayView.swift")
        with open(view, "w") as f:
            f.write(source.replace(old, new, 1))
        r = subprocess.run([RUN], capture_output=True, text=True, timeout=600, env=dict(os.environ, PICTURE_FEED_VIEW=view, PICTURE_FEED_OUT=t))
        fails = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if fails:
            caught += 1
            print(f"{name}: caught ({fails[0][:100]})")
        else:
            print(f"{name}: " + ("NOT CAUGHT" if r.returncode == 0 else f"did not run: {(r.stderr or r.stdout)[-200:]}"))
print(f"mutants caught: {caught} of {len(MUTANTS)}")
sys.exit(0 if caught == len(MUTANTS) else 1)
