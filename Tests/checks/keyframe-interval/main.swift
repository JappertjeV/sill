import Foundation

// KeyframeInterval on its own (docs/steps, perf-home-keyframe-interval): frames are counted, not seconds, as
// VideoToolbox counts its MaxKeyFrameInterval.

var checks = 0, failures = 0
func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    checks += 1
    if ok { print("ok   \(what())") } else { failures += 1; print("FAIL \(what())") }
}
typealias K = KeyframeInterval

/// Feeds frames 1... after a keyframe; `close` and `asked` by frame. The frames the rule made keyframes.
func run(_ frames: Int, fps: Int = 60, close: (Int) -> Bool, asked: (Int) -> Bool = { _ in false }) -> [Int] {
    var k = K(), made: [Int] = []
    k.keyframeCame()
    for i in 1...frames where k.handed(fps: fps, close: close(i), keyframe: asked(i)) { made.append(i) }
    return made
}

// The numbers.
check(K.close == 4, "a device that needs one has a keyframe every 4 s of frames, as every device had before")
check(K.long > 2 * K.close, "the long interval is well over it (\(K.long) s)")
check(K.sessionFrames(fps: 60, stored: nil) == 60 * K.long && K.sessionFrames(fps: 120, stored: nil) == 120 * K.long,
      "the encoder's own interval, in frames at the stream's rate")
check(K.seconds(stored: "4") == 4 && K.seconds(stored: "120") == 120, "the default for comparing: a number of seconds")
check(["", "x", "0", "-4", "3", "3601", "4.5"].allSatisfy { K.seconds(stored: $0) == K.long }, "any other value: the long interval")

// Who needs them close.
check(!K.Device(keyframes: 2).needsClose, "a device with its picture whole, past its first keyframe: no need")
check(K.Device(waits: true, keyframes: 2).needsClose, "one that waits for a keyframe")
check(K.Device(records: true, keyframes: 2).needsClose, "one that records the stream")
check(K.Device(asks: false, keyframes: 2).needsClose, "one that cannot ask for a keyframe (before kind 44)")
check(K.Device(keyframes: 0).needsClose && K.Device(keyframes: 1).needsClose,
      "one that has had none, or only its first: its second comes as soon as before (Even Motion times the decoder on it)")

// The count.
check(run(3_600, close: { _ in false }).isEmpty, "nobody needs one: the rule makes none in a minute (the encoder's own long interval stands)")
check(run(1_000, close: { _ in true }) == [240, 480, 720, 960], "a need all along: every 240 frames at 60 fps, as MaxKeyFrameInterval = fps × 4 did")
check(run(1_000, fps: 120, close: { _ in true }) == [480, 960], "at 120 fps every 480")
check(run(2_000, close: { $0 >= 1_000 }) == [1_239, 1_479, 1_719, 1_959],
      "a need that begins long after the last keyframe: 4 s from its beginning, never at once onto the queue that lost the frame")
check(run(2_000, close: { $0 % 200 != 0 }).isEmpty, "needs that end within 4 s, each by its own request: the rule adds none")
check(run(600, close: { _ in true }, asked: { $0 == 100 }) == [340, 580], "a keyframe asked for starts the count again")
do {
    var k = K(); k.keyframeCame()
    for _ in 1...200 { _ = k.handed(fps: 60, close: true, keyframe: false) }
    k.keyframeCame()
    let next = (1...400).first { _ in k.handed(fps: 60, close: true, keyframe: false) }
    check(next == 240, "the encoder's own keyframe starts it again too")
}

// An hour of random needs, requests and encoder keyframes against a model of the history.
do {
    struct Rng: RandomNumberGenerator {
        var s: UInt64 = 0x5111
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }
    var rng = Rng(), k = K(), close = false, broke = 0, made = 0
    var lastKey = 0, needSince: Int?
    k.keyframeCame()
    for i in 1...216_000 {
        if Int.random(in: 0..<300, using: &rng) == 0 { close.toggle() }
        let asked = Int.random(in: 0..<900, using: &rng) == 0
        if close { if needSince == nil { needSince = i } } else { needSince = nil }
        // Frames of need since the later of the last keyframe and the need's beginning.
        let due = !asked && needSince.map { i - max(lastKey, $0 - 1) >= 240 } == true
        let said = k.handed(fps: 60, close: close, keyframe: asked)
        if said != due { broke += 1 }
        if said { made += 1 }
        if said || asked { lastKey = i }
        if Int.random(in: 0..<2_000, using: &rng) == 0 { k.keyframeCame(); lastKey = i }
    }
    check(broke == 0 && made > 50, "216,000 random frames follow the model (\(made) keyframes made, \(broke) differ)")
}

print("\nkeyframe-interval: \(checks - failures) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
