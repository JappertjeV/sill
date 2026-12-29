import Foundation

// The window thumbnails (kind 3): whether anyone sees them, on the Mac and on a device, and which a device keeps. While no
// connected device shows its window strip the Mac takes none (kind 65's `thumbnails`, DeviceTakes): until 2026-12-27 it took a
// screenshot of every window every 6 s, whoever looked. Pure, checked by Tests/checks/thumbnail-demand.

public enum ThumbnailPolicy {
    /// The Mac's side: some connected device shows its strip, or says nothing of it, as every device before generation 2.
    /// True with no device: each connection starts with everything, and the catalog rests by itself with none.
    public static func wanted(by devices: some Collection<DeviceTakes>) -> Bool {
        devices.isEmpty || devices.contains(where: \.takesThumbnails)
    }

    /// The device's side: a person can see a strip now. `strips`: how many are on screen and not tucked away (the swipe in's
    /// preview has one of its own beside the layout's).
    public static func inSight(strips: Int, underSettings: Bool, inBackground: Bool) -> Bool {
        strips > 0 && !underSettings && !inBackground
    }

    /// How long a strip is out of sight before the Mac is told: a layout that swaps one strip for another says nothing. Back
    /// in sight, it is told at once.
    public static let settle: TimeInterval = 1
}

/// The compressed bytes a device's thumbnails were made from, by window, to know the same picture when it comes again.
public struct ThumbnailData: Sendable {
    private var jpegs: [UInt32: Data] = [:]
    public init() {}

    public var count: Int { jpegs.count }
    public var bytes: Int { jpegs.values.reduce(0) { $0 + $1.count } }

    /// Keeps `jpeg` as `window`'s newest; false when it is the one it has and it is `shown` already: nothing to draw.
    public mutating func take(_ jpeg: Data, for window: UInt32, shown: Bool) -> Bool {
        if shown, jpegs[window] == jpeg { return false }
        jpegs[window] = jpeg
        return true
    }

    /// The Mac's list has only `live` now: a closed window's bytes go with it (until 2026-12-27 they stayed all session).
    public mutating func keep(only live: Set<UInt32>) {
        jpegs = jpegs.filter { live.contains($0.key) }
    }
}
