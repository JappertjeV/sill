import Foundation

// What a device takes of the stream now (kind 65, device → host; docs/COMPATIBILITY.md): a session goes on, but nobody
// hears its sound (the device is muted) or sees its picture (Sill is in the background), so the Mac need not send them.
//
// Pure: Foundation only, so it is checked on its own with swiftc.

/// Kind 65, device → host, only to a host whose window list says `deviceTakes` 1 or more: what the device wants sent from
/// now on, whole each time. `{}` is everything, as each connection starts; `{"sound":false}` no sound (kind 43),
/// `{"picture":false}` no picture (kind 1). Everything else of the session goes on, and each comes back with the message
/// that no longer says it: the picture with a keyframe, the sound with the next packet (after a while with none, once the Mac
/// captures it again).
///
/// `{"thumbnails":false}`, only to a host that says 2: nobody sees this device's window strip now. While no connected device
/// shows one the Mac takes no thumbnails (kind 3); while another does, they still go to every device, so each has the newest.
/// Left out, as by every device before it, the Mac takes them all the time, as it did.
public struct DeviceTakes: Codable, Sendable, Equatable {
    /// What this host says in its window list.
    public static let generation = 2
    /// The generation from which a host reads kind 65 at all, and the one from which it reads `thumbnails`.
    public static let firstGeneration = 1, thumbnailsGeneration = 2
    /// False, or left out.
    public var picture: Bool?
    public var sound: Bool?
    /// False while nobody sees this device's window strip, or left out. Never beside `trackpadOnly`, which has none.
    public var thumbnails: Bool?
    /// True while this device is in Trackpad Only mode (issue #551), or left out. Sent only to a host whose
    /// window list says `trackpadPointer` 1 or more (`TrackpadOnly.takes`).
    public var trackpadOnly: Bool?
    /// True while a Trackpad Only device's person has left Sill, or left out: its session goes on, but the ticks that
    /// keep its Wi-Fi awake for the next movement rest with it. Said only beside `trackpadOnly`: a device that shows the
    /// picture says it with `picture`.
    public var resting: Bool?

    public init(picture: Bool = true, sound: Bool = true, thumbnails: Bool = true, trackpadOnly: Bool = false, resting: Bool = false) {
        if trackpadOnly {
            self.picture = false
            self.sound = false
            self.thumbnails = nil
            self.trackpadOnly = true
            self.resting = resting ? true : nil
        } else {
            self.picture = picture ? nil : false
            self.sound = sound ? nil : false
            self.thumbnails = thumbnails ? nil : false
            self.trackpadOnly = nil
            self.resting = nil
        }
    }

    public static let everything = DeviceTakes()
    public var isTrackpadOnly: Bool { trackpadOnly == true }
    /// Whether the ticks are kept up for this device as a trackpad: its next movement must not wait for a radio that dozed.
    public var ticksAsTrackpad: Bool { isTrackpadOnly && resting != true }
    /// Whether this device is sent ticks at all: one that takes the picture, or is a trackpad in use.
    public var takesTicks: Bool { takesPicture || ticksAsTrackpad }
    public var takesPicture: Bool { picture != false && !isTrackpadOnly }
    public var takesSound: Bool { sound != false && !isTrackpadOnly }
    /// Whether this device may show a window strip: a trackpad has none, so it keeps no thumbnails going.
    public var takesThumbnails: Bool { thumbnails != false && !isTrackpadOnly }

    /// The most such a message may weigh: a host drops one larger whole.
    public static let maxPayload = 4096

    /// A kind 65's payload; nil for one that is none, which a host ignores.
    public static func read(_ payload: Data) -> DeviceTakes? {
        guard payload.count <= maxPayload, let takes = try? JSONDecoder().decode(DeviceTakes.self, from: payload) else { return nil }
        return DeviceTakes(picture: takes.takesPicture, sound: takes.takesSound, thumbnails: takes.takesThumbnails,
                           trackpadOnly: takes.isTrackpadOnly, resting: takes.resting == true)
    }

    /// A host whose window list said `deviceTakes` (nil from every host before it) reads kind 65.
    public static func hostSays(_ listed: Int?) -> Bool { (listed ?? 0) >= firstGeneration }

    /// What a device takes now. In Trackpad Only mode it takes neither picture nor sound, in a call or not, and rests once its
    /// person has `left` Sill. Otherwise: no sound while it is `muted`, unless it is `recording` the stream (its movie has the
    /// sound whatever Mute says). Once its person has `left` Sill nobody sees the picture, and nobody hears the sound but in a
    /// call: `inCall`, an app on the Mac listens to this device's microphone, which goes on (LiveActivities.hearsMac).
    /// `thumbnails`: its window strip is in sight (ThumbnailPolicy.inSight).
    public static func now(muted: Bool, recording: Bool, left: Bool, inCall: Bool = false, thumbnails: Bool = true,
                           trackpadOnly: Bool = false) -> DeviceTakes {
        if trackpadOnly { return DeviceTakes(picture: false, sound: false, trackpadOnly: true, resting: left) }
        return DeviceTakes(picture: !left, sound: left ? inCall && !muted : recording || !muted, thumbnails: !left && thumbnails)
    }

    /// What a connection has said before its first kind 65: Trackpad Only if its hello asked for it (`helloTrackpadOnly`)
    /// and the host reads that, else everything, as an older host starts every connection.
    public static func saidByHello(trackpadOnly asked: Bool, hostTrackpad: Int?) -> DeviceTakes {
        asked && TrackpadOnly.takes(hostTrackpad) ? DeviceTakes(trackpadOnly: true) : .everything
    }

    /// What a device says next: nothing (nil) to a host that does not read it, or when it said the same last.
    /// A host of generation 1 hears no `thumbnails`, so a change of that alone says nothing to it.
    /// `hostTrackpad`: strips `trackpadOnly` for hosts that do not advertise `WindowList.trackpadPointer >= 1`.
    public static func next(hostSays listed: Int?, hostTrackpad: Int? = nil, said: DeviceTakes, now: DeviceTakes) -> DeviceTakes? {
        guard hostSays(listed) else { return nil }
        var wire = (now.isTrackpadOnly && !TrackpadOnly.takes(hostTrackpad))
            ? DeviceTakes(picture: now.takesPicture, sound: now.takesSound)
            : now
        if (listed ?? 0) < thumbnailsGeneration { wire.thumbnails = nil }
        return wire != said ? wire : nil
    }
}
