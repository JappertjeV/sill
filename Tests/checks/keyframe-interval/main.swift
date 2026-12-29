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
check(!K.Device(settled: true).needsClose, "a device with its picture whole, past its first keyframe: no need")
check(K.Device(waits: true, settled: true).needsClose, "one that waits for a keyframe")
check(K.Device(records: true, settled: true).needsClose, "one that records the stream")
check(K.Device(asks: false, settled: true).needsClose, "one that cannot ask for a keyframe (before kind 44)")
check(K.Device(settled: false).needsClose, "one that has had no keyframe a few seconds into its stream")
let calm = K.Device(settled: true)
check(!K.needsClose([calm, calm], askedAgo: nil) && K.needsClose([calm, K.Device(records: true, settled: true)], askedAgo: nil),
      "one device's need is enough, and no need is none")
check(K.needsClose([calm], askedAgo: 0) && K.needsClose([calm], askedAgo: 39.9) && !K.needsClose([calm], askedAgo: 40),
      "a device asked for a keyframe: for 40 s, whichever connection it came on (one that moves is a new client, already settled)")
check(!K.needsClose([], askedAgo: 1), "with no device that takes the picture nothing is needed")
check(K.afterAsk > KeyframeRecovery.longestSpacing + KeyframeRecovery.shortestWait,
      "that is longer than a device whose asks bring nothing ever waits between two")

// A stream's start (review of 2026-12-28, finding 3): two keyframes in a row, as a second device's connect makes, are one start.
func settled(_ at: [Double]) -> Bool { var s = K.Start(); for t in at { s.keyframeSent(now: t) }; return s.settled }
check(!settled([]) && !settled([10]) && !settled([10, 10.4]) && !settled([10, 10.4, 12.9]), "keyframes in a stream's first 3 s do not settle a device")
check(settled([10, 13]) && settled([10, 11, 13.5]), "one 3 s after the first or later does")

// The device's own recovery (iOSClient/KeyframeRecovery) against the rule, 60 fps for 3 minutes (the same review, finding 1). Its
// picture fails again 0.1 s after each keyframe until `heals`; `answers`: whether its asks bring a keyframe (the host has read them either way). The host does not see
// it wait. The longest time without a keyframe while it fails, and how many came in the last minute.
func recovers(answers: Bool, heals: Double, rule: Bool = true) -> (gap: Double, late: Int) {
    var k = K(), r = KeyframeRecovery(), askedAt: Double?, forced = false, failAt: Double? = 30, keys: [Double] = [0]
    for i in 1...10_800 {
        let t = Double(i) / 60
        if let f = failAt, t >= f { failAt = nil; r.interrupted(now: t) }
        if case .askNow = r.consider(now: t, active: true, streaming: true, wait: KeyframeRecovery.shortestWait) {
            askedAt = t
            if answers { forced = true }
        }
        let close = rule && K.needsClose([calm], askedAgo: askedAt.map { t - $0 })
        let own = t - keys.last! >= Double(K.long)
        let made = k.handed(fps: 60, close: close, keyframe: forced || own)
        if made || forced || own {
            forced = false
            keys.append(t)
            r.pictureBack(now: t, active: true)
            if t >= 30, t < heals { failAt = t + 0.1 }
        }
    }
    let failing = [30] + keys.filter { $0 > 30 && $0 <= heals }
    return (zip(failing, failing.dropFirst()).map { $1 - $0 }.max() ?? .infinity, keys.filter { $0 > 120 }.count)
}
for (label, answers) in [("fails again after each keyframe", true), ("fails again, its asks unanswered", false)] {
    let now = recovers(answers: answers, heals: 100), without = recovers(answers: answers, heals: 100, rule: false)
    check(now.gap <= 4.2, "a picture that \(label): a keyframe at most every 4 s still (\(now.gap) s; \(without.gap) s with the long interval alone)")
    check(without.gap > 10, "the long interval alone would leave it longer (\(without.gap) s)")
}
check(recovers(answers: true, heals: 31).late <= 3, "a picture back for good: the long interval again within the minute")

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
