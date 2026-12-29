#!/bin/bash
# ThumbnailPolicy and DeviceTakes (Sources/StreamProtocol) with CatalogLook's cadence: when the Mac takes its windows'
# thumbnails at all, when a device says its strip is out of sight, and which bytes a device keeps as windows close.
#   Tests/checks/thumbnail-demand/run.sh             compile and run the check
#   Tests/checks/thumbnail-demand/run.sh --mutants   one-line mutants; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
rm -f "$out/check"
swiftc -O Sources/StreamProtocol/ThumbnailPolicy.swift Sources/StreamProtocol/DeviceTakes.swift Sources/StreamProtocol/TrackpadOnly.swift Sources/SillHost/CatalogLook.swift "$here/main.swift" -o "$out/check"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py"; exit; fi     # they need the check built
"$out/check"
