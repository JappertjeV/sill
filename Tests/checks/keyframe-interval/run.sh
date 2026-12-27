#!/bin/bash
# KeyframeInterval (Sources/SillHost/KeyframeInterval.swift): when the Mac's encoder makes a keyframe nobody asked for.
#   Tests/checks/keyframe-interval/run.sh             compile and run the check
#   Tests/checks/keyframe-interval/run.sh --mutants   one-line mutants of the file; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
