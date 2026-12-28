"""Mutants of HEVCDisplayView.swift and MetalStreamRenderer.swift: each changes one of them in one place, is built with the check and must make it fail.
usage: mutants.py RUN.SH"""
import os
import subprocess
import sys
import tempfile
RUN = sys.argv[1]
VIEW = "iOSClient/HEVCDisplayView.swift"
RENDERER = "iOSClient/MetalStreamRenderer.swift"
MUTANTS = [
    ("every frame to the covered layer too", "        guard systemFeed == .stream else {\n", "        guard systemFeed != .nothing else {\n"),
    ("no picture shared as frames come", "if systemFeed == .decoded { shareSoon() }", ""),
    ("no bridge", "        if bridges { bridge = ownRenderer }\n", ""),
    ("the bridge goes on after the keyframe", "                stopSharing()           // the layer decodes for itself from here on\n", ""),
    ("the bridge outlives a pause", "        stopSharing()       // paused: a bridge ends too, since it misses the frames in between\n", ""),
    ("the bridge outlives the lock", "        stopSharing()                   // no picture from before the lock comes after the flush\n", ""),
    ("nothing at once when offered", "            shareDecoded()\n            shareSoon()\n        }\n", "        }\n"),
    ("the layer keeps a picture no longer offered", "if systemFeed == .nothing, !handover.keepSystem { displayLayer.flushAndRemoveImage() }", ""),
    ("a keyframe asked for to be offered", "let starts = !hdr.isOn && ((system == .stream && systemFeed != .stream)", "let starts = !hdr.isOn && ((system != systemFeed)"),
    ("no keyframe asked for as Picture in Picture starts", "let starts = !hdr.isOn && ((system == .stream && systemFeed != .stream)", "let starts = !hdr.isOn && ((false)"),
    ("an HDR keyframe lost before its route", "{ hdr.isOn ? .stream : routedFeed }", "{ routedFeed }"),
    ("the renderer's layer left over an HDR picture", "            if system == .stream, !waitingForKeyframe { systemShowed() }\n", ""),
    ("said to be back with no decoder", "waitedCount += 1; back = false }", "waitedCount += 1 }"),
    ("a renderer that stopped decoding still asks", "guard let self, let renderer, renderer === self.ownRenderer || renderer === self.bridge, renderer.isBroken else { return }", "guard let self else { return }"),
    ("a clean-up clears the next route's decoder", "guard let self, self.routes == route, self.clearAfterSystem === r else { return }\n            DispatchQueue", "guard let self else { return }\n            DispatchQueue",
     "guard let self, self.routes == route, self.clearAfterSystem === r else { return }\n                    self", "guard let self else { return }\n                    self"),
    ("a lock leaves the renderer's last picture", "        clearAfterSystem?.blank() ", "        // "),
    ("an interrupted covered layer left alone", "            shareSoon()\n            return true\n", "            return true\n"),
    ("a slow last picture never shared", "        return newest.decoding\n", "        return false\n"),
    ("an ask heard after a new decoder started", ", renderer.isBroken else", " else"),
    ("a late SDR route over an HDR picture", "let starts = !hdr.isOn && (", "let starts = ("),
    ("a refused keyframe said to be back", RENDERER, " || (status != noErr && isKeyframe)", ""),
    ("a keyframe found bad asks for no other", RENDERER, " || (isKeyframe && status != noErr)", ""),
    ("the bridge's end draws in the background", "bridge.clear(black: false)", "bridge.clear()"),
    ("a refused frame counted as decoding", RENDERER, "        if status != noErr { handedBack(generation: gen) }\n", ""),
    ("a stopped layer never flushed", "if !layerHasDecoded || layerStopped {", "if !layerHasDecoded {"),
    ("frames never counted as decoding", RENDERER, "if current != nil { underway += 1 }; ", ""),
    ("frames decoding for ever", RENDERER, "        if underway > 0 { underway -= 1 }       // with its picture", "        // with its picture"),
]
caught = 0
for name, *change in MUTANTS:
    which = change.pop(0) if change[0] == RENDERER else VIEW
    source = open(which).read()
    pairs = list(zip(change[::2], change[1::2]))
    wrong = [source.count(old) for old, _ in pairs if source.count(old) != 1]
    if wrong:
        print(f"{name}: NOT APPLIED (pattern found {wrong[0]} times)")
        continue
    for old, new in pairs:
        source = source.replace(old, new, 1)
    with tempfile.TemporaryDirectory() as t:
        copy = os.path.join(t, os.path.basename(which))
        with open(copy, "w") as f:
            f.write(source)
        env = {"PICTURE_FEED_VIEW": VIEW, "PICTURE_FEED_OUT": t, "PICTURE_FEED_VIEW" if which == VIEW else "PICTURE_FEED_RENDERER": copy}
        r = subprocess.run([RUN], capture_output=True, text=True, timeout=600, env=dict(os.environ, **env))
        fails = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if fails:
            caught += 1
            print(f"{name}: caught ({fails[0][:100]})")
        else:
            print(f"{name}: " + ("NOT CAUGHT" if r.returncode == 0 else f"did not run: {(r.stderr or r.stdout)[-200:]}"))
print(f"mutants caught: {caught} of {len(MUTANTS)}")
sys.exit(0 if caught == len(MUTANTS) else 1)
