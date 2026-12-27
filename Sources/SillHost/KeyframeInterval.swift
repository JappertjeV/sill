import Foundation

/// When the Mac's encoder makes a keyframe nobody asked for. Pure (Foundation only): `Tests/checks/keyframe-interval`,
/// and the model in `Tests/checks/home-pacing`.
///
/// Until 2026-12-27 one came every 4 s of frames whatever the devices had (`MaxKeyFrameInterval` = `fps * 4`). At Retina
/// size each is 1 to 2 MB, a 50 to 100 ms spike in every device's frame age (docs/steps/2026-09-22-trackpad-stutter.md,
/// cause 2), and nearly all of them were for nobody: a device that joins, loses a frame or has its picture interrupted
/// asks for its own. So the encoder's own interval is `long`, and `close` stays for as long as a device needs it
/// (`Device.needsClose`): it is what a request that was lost, a slow device beside one that keeps up, a movie being
/// recorded and a device that cannot ask have leaned on.
///
/// Counted in frames, as VideoToolbox counts: a still window makes none, as before.
package struct KeyframeInterval {
    /// Seconds of frames between two keyframes nobody asked for, while every device keeps up.
    package static let long = 30
    /// The same while a device needs them close: what every stream had before.
    package static let close = 4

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
        /// It asks for a keyframe when its picture is interrupted (kind 44, DeviceGate.asksForKeyframes).
        package var asks: Bool
        /// Keyframes of this stream it was sent. Until its second it needs them close: a device times its decoder over the
        /// frames after a keyframe, for Even Motion, and at a stream's first it does not know the screen's rhythm yet
        /// (FrameClock.timesDecoding).
        package var keyframes: Int

        package init(waits: Bool = false, records: Bool = false, asks: Bool = true, keyframes: Int) {
            self.waits = waits; self.records = records; self.asks = asks; self.keyframes = keyframes
        }

        package var needsClose: Bool { waits || records || !asks || keyframes < 2 }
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

    /// A keyframe came out of the encoder, its own among them.
    package mutating func keyframeCame() { frames = 0 }
}
