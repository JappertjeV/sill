#!/bin/bash
# Who decodes the stream (iOSClient/HEVCDisplayView.swift, MetalStreamRenderer.swift): the picture's own view, built for Mac
# Catalyst, fed frames with Picture Smoothing on and Picture in Picture offered, started, paused, left, and a Mac that locks.
#   Tests/checks/picture-feed/run.sh             compile and run the check, with the stream's own range and with 420f
#   Tests/checks/picture-feed/run.sh --mutants   one-line mutants of HEVCDisplayView.swift and MetalStreamRenderer.swift; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$here/run.sh"; exit; fi
# PICTURE_FEED_VIEW, PICTURE_FEED_RENDERER: a mutant's copy; PICTURE_FEED_OUT: where it is built.
view="${PICTURE_FEED_VIEW:-iOSClient/HEVCDisplayView.swift}"
out="${PICTURE_FEED_OUT:-$out}"
sdk="$(xcrun --show-sdk-path)"; ios="$sdk/System/iOSSupport"
catalyst=(-target arm64-apple-ios18.0-macabi -sdk "$sdk" -Fsystem "$ios/System/Library/Frameworks" -L "$ios/usr/lib"
          -I "$ios/usr/lib/swift" -L "$ios/usr/lib/swift" -suppress-warnings)
# The wire's module, kept while its sources stay the same (mutants share it).
module="$root/.build/checks/picture-feed/module"
sum="$(cat Sources/StreamProtocol/*.swift | shasum | cut -d' ' -f1)-$(xcrun swiftc --version 2>/dev/null | shasum | cut -c1-8)"
if [ "$(cat "$module/sum" 2>/dev/null)" != "$sum" ]; then
    mkdir -p "$module"
    (cd "$module" && swiftc "${catalyst[@]}" -parse-as-library -module-name StreamProtocol -emit-library -static -emit-module "$root"/Sources/StreamProtocol/*.swift)
    echo "$sum" > "$module/sum"
fi
# The view without its SwiftUI half, which names the whole app, and with the probe; both with the faults of stubs.swift.
build() {       # build FOLDER RENDERER
    mkdir -p "$1"
    rm -f "$1/check"
    sed -e '/^struct StreamView: UIViewRepresentable/,$d' \
        -e 's/displayLayer\.enqueue(sample)$/&; given = luma(CMSampleBufferGetImageBuffer(sample)) ?? -1/' \
        -e 's/displayLayer\.flushAndRemoveImage()/given = nil; &/' \
        -e 's/displayLayer\.flush()/stopped = false; &/' \
        -e 's/^        displayLayer\.status == \.failed ||/        stopped || &/' "$view" > "$1/HEVCDisplayView.swift"
    sed -e 's/fileprivate static func makeSession(.*{$/&\
        if failing { return nil }/' -e 's/private func decoded(status: OSStatus.*{$/&\
        if slow > 0 { Thread.sleep(forTimeInterval: slow) }\
        let status: OSStatus = spoiling ? -12909 : status/' -e 's/private func drawBlack() {$/&\
        blacks += 1/' \
        -e 's/let status = VTDecompressionSessionDecodeFrame(current,/let status = rejecting ? -12909 : VTDecompressionSessionDecodeFrame(current,/' "$2" > "$1/Renderer.swift"
    [ "$(grep -c 'if failing {\|if slow >\|rejecting ?\|spoiling ?\|blacks += 1' "$1/Renderer.swift") $(grep -c 'stopped ||' "$1/HEVCDisplayView.swift")" = "5 1" ] || { echo "FAIL a fault could not be put in"; exit 1; }
    swiftc "${catalyst[@]}" -I "$module" -L "$module" -lStreamProtocol "$1/HEVCDisplayView.swift" "$1/Renderer.swift" "$here/stubs.swift" "$here/main.swift" \
        iOSClient/{PictureSmoothing,StreamShader,FramePace,FrameCushion,HDRPicture,PictureFit,StreamZoom}.swift -o "$1/check"
}
build "$out/own" "${PICTURE_FEED_RENDERER:-iOSClient/MetalStreamRenderer.swift}"
"$out/own/check" "$here/frames.plist"
[ -n "${PICTURE_FEED_VIEW:-}" ] && exit 0
# The same whatever format the renderer has its decoder give: 420f alone, where it takes the stream's own range, 420v or 420f.
mkdir -p "$out/420f"
sed 's/kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange/kCVPixelFormatType_420YpCbCr8BiPlanarFullRange/' iOSClient/MetalStreamRenderer.swift > "$out/420f/MetalStreamRenderer.swift"
build "$out/420f" "$out/420f/MetalStreamRenderer.swift"
echo "-- with a decoder that gives 420f"
"$out/420f/check" "$here/frames.plist"
