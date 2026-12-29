import Foundation

/// When the Mac's encoder makes a keyframe nobody asked for. Pure (Foundation only): `Tests/checks/keyframe-interval`,
/// and the model in `Tests/checks/home-pacing`.
///
/// Until 2026-12-27 one came every 4 s of frames whatever the devices had (`MaxKeyFrameInterval` = `fps * 4`). At Retina
/// size each is 1 to 2 MB, a 50 to 100 ms spike in every device's frame age (docs/steps/2026-09-22-trackpad-stutter.md,
/// cause 2), and nearly all of them were for nobody: a device that joins, loses a frame or has its picture interrupted
/// asks for its own. So the encoder's own interval is `long`, and `close` stays for as long as a device needs it
/// (`Device.needsClose`): it is what a request that was lost, a picture that fails again after each keyframe, a slow device
/// beside one that keeps up, a movie being recorded and a device that cannot ask have leaned on.
///
/// Counted in frames, as VideoToolbox counts: a still window makes none, as before.
package struct KeyframeInterval {
    /// Seconds of frames between two keyframes nobody asked for, while every device keeps up. Measured against 15, 60 and an hour
    /// (the step file): seven of eight spikes go, and 60 s would take one a minute more.
    package static let long = 30
    /// The same while a device needs them close: what every stream had before.
    package static let close = 4

    /// After a device asked for a keyframe (kind 44) they stay close this long. One whose picture fails again after each
    /// keyframe, or whose ask brought none, asks ever less often, every 32 s in the end (its KeyframeRecovery.longestSpacing, or
    /// 4 s for an answer, more only where a round trip takes over 8 s): in between only the encoder's own keyframes bring its
    /// picture back, and the host does not see it wait. Counted for the Mac, not for the connection it came on: a device that
    /// moves to another path keeps its wait, and is a new client here.
    package static let afterAsk: TimeInterval = 40

    /// The defaults key for comparing on one Mac (`defaults write me.saffer.sill.mac Sill.keyframeSeconds 4`: as before
    /// 2026-12-27), a whole number of seconds from `close` to an hour; read when an encoder session is made.
    package static let key = "Sill.keyframeSeconds"

    package static func seconds(stored: String?) -> Int {
        guard let stored, let n = Int(stored), (close...3_600).contains(n) else { return long }
        return n
    }

    /// The session's `MaxKeyFrameInterval`.
    package static func sessionFrames(fps: Int, stored: String?) -> Int { fps * seconds(stored: stored) }

    /// What the server knows of one device that takes the picture.
    package struct Device {
        /// It waits for a keyframe: a frame was dropped for it, or it has had none of this stream.
        package var waits: Bool
        /// It records the stream: the keyframes are where its movie can be sought, and where a recording that lost a
        /// frame goes on.
        package var records: Bool
        /// It asks for a keyframe whenever its picture is interrupted (DeviceGate.asksForKeyframes).
        package var asks: Bool
        /// It had a keyframe a few seconds into this stream (`Start`).
        package var settled: Bool

        package init(waits: Bool = false, records: Bool = false, asks: Bool = true, settled: Bool) {
            self.waits = waits; self.records = records; self.asks = asks; self.settled = settled
        }

        package var needsClose: Bool { waits || records || !asks || !settled }
    }

    /// Whether the encoder's keyframes stay close: `devices`, those that take the picture; `askedAgo`, seconds since any device
    /// last asked for one, on whatever connection (nil: never).
    package static func needsClose(_ devices: [Device], askedAgo: TimeInterval?) -> Bool {
        guard !devices.isEmpty else { return false }
        return askedAgo.map { $0 < afterAsk } == true || devices.contains { $0.needsClose }
    }

    /// One device's keyframes at the start of a stream. A device times its decoder over the frames after a keyframe, for Even
    /// Motion, and at a stream's first it does not know the screen's rhythm yet (FrameClock.timesDecoding); one that a second
    /// device's connect brings right behind it is as early. So they stay close until one came `after` the first or later.
    package struct Start {
        package static let after: TimeInterval = 3
        private var firstAt: TimeInterval?
        package private(set) var settled = false
        package init() {}
        package mutating func keyframeSent(now: TimeInterval) {
            guard let first = firstAt else { firstAt = now; return }
            if now - first >= Self.after { settled = true }
        }
    }

    /// Frames handed to the encoder since the last keyframe, or since a device began to need them close if that is later.
    /// From the need's beginning, because one begins with a dropped frame: a keyframe at once would go onto the very queue
    /// that had no room, ahead of the request the pacing makes when it has drained (HomePacing).
    private var frames = 0

    package init() {}

    /// A frame goes into the encoder: whether it must be made a keyframe. `close`: a device needs them close now.
    /// `keyframe`: it is one already (asked for).
    package mutating func handed(fps: Int, close: Bool, keyframe: Bool) -> Bool {
        guard close, !keyframe else { frames = 0; return false }
        frames += 1
        guard frames >= fps * Self.close else { return false }
        frames = 0
        return true
    }

    /// A keyframe came out of the encoder, its own among them. The next frame or two may have gone in before it was back, and
    /// are then not counted: the one after comes that much later, never sooner.
    package mutating func keyframeCame() { frames = 0 }
}
