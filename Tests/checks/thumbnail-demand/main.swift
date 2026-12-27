// When window thumbnails are taken, and what a device keeps of them (README.md).
import Foundation

var failures = 0, passes = 0
func check(_ ok: Bool, _ what: String) {
    if ok { passes += 1; print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
}

// MARK: Who wants them

let shows = DeviceTakes.everything, hides = DeviceTakes(thumbnails: false)
check(ThumbnailPolicy.wanted(by: [shows]) && !ThumbnailPolicy.wanted(by: [hides]), "one device: as its strip")
check(ThumbnailPolicy.wanted(by: [hides, shows]) && ThumbnailPolicy.wanted(by: [shows, hides]), "one of two shows it: taken")
check(!ThumbnailPolicy.wanted(by: [hides, hides]), "neither does: none taken")
check(ThumbnailPolicy.wanted(by: []), "no device: as a connection starts")
check(ThumbnailPolicy.wanted(by: [hides, DeviceTakes.read(Data(#"{"picture":false,"sound":false}"#.utf8))!]),
      "an older device, whatever else it takes, gets them as before")

check(ThumbnailPolicy.inSight(strips: 1, underSettings: false, inBackground: false)
      && ThumbnailPolicy.inSight(strips: 2, underSettings: false, inBackground: false), "a strip on screen is in sight")
check(!ThumbnailPolicy.inSight(strips: 0, underSettings: false, inBackground: false), "none is: full screen")
check(!ThumbnailPolicy.inSight(strips: 1, underSettings: true, inBackground: false), "Settings covers it")
check(!ThumbnailPolicy.inSight(strips: 1, underSettings: false, inBackground: true), "Sill is in the background")

// MARK: A minute of the catalog's passes (WindowCatalog.refreshThumbnails): 42 windows, the first the streamed one, which moves

let windows = 42, poll = 2.0, interval = 6.0
let polls = Array(stride(from: 0, to: 60, by: poll))
/// The captures of each pass, with the strip shown where `shown` says so.
func captures(at passes: [TimeInterval] = polls, _ shown: (TimeInterval) -> Bool) -> [Int] {
    var taken = [TimeInterval?](repeating: nil, count: windows)
    return passes.map { now in
        guard ThumbnailPolicy.wanted(by: [DeviceTakes(thumbnails: shown(now))]) else { return 0 }
        var n = 0
        for w in 0..<windows where CatalogLook.takesThumbnail(age: taken[w].map { now - $0 }, changed: false, interval: interval,
                                                               streamed: w == 0, repaintedAt: now, takenAt: taken[w] ?? 0) {
            taken[w] = now; n += 1
        }
        return n
    }
}
let always = captures { _ in true }, never = captures { _ in false }
check(always.reduce(0, +) == 41 * 10 + 30, "shown all minute: \(always.reduce(0, +)) captures (41 windows every 6 s, the streamed one every 2 s)")
check(never.reduce(0, +) == 0, "hidden all minute: \(never.reduce(0, +)) captures")
let long = captures { $0 < 10 || $0 >= 40 }
check(long[5..<20].allSatisfy { $0 == 0 } && long[20] == windows, "hidden 30 s: none meanwhile, every window at the first pass back")
// Hidden at 6.5 s, back at 7.7 s, between two polls, with the pass that brings.
let off = captures(at: polls[..<4] + [7.7] + polls[4...]) { !(6.5..<7.7).contains($0) }
check(off[4] == 1 && off.reduce(0, +) == always.reduce(0, +) + 1, "hidden 1.2 s between two polls: the streamed window once more, no other")

// MARK: What a device keeps

var kept = ThumbnailData()
let a = Data([1, 2, 3]), b = Data([1, 2, 4])
check(kept.take(a, for: 1, shown: false) && !kept.take(a, for: 1, shown: true), "the same picture again draws nothing")
check(kept.take(a, for: 1, shown: false), "…unless none is shown")
check(kept.take(b, for: 1, shown: true) && !kept.take(b, for: 1, shown: true) && kept.count == 1, "a new one does, in the old one's place")
kept.keep(only: [])
check(kept.count == 0 && kept.bytes == 0 && kept.take(b, for: 1, shown: true), "a closed window's bytes are gone")

// 1,000 windows, ten open at a time, each 5 kB: what a session kept before is every one.
var churn = ThumbnailData(), most = 0
for w in UInt32(0)..<1000 {
    _ = churn.take(Data(count: 5000), for: w, shown: false)
    churn.keep(only: Set((w >= 9 ? w - 9 : 0)...w))
    most = max(most, churn.count)
}
check(most == 10 && churn.count == 10 && churn.bytes == 50_000, "1,000 windows, ten open: at most \(most) kept, \(churn.bytes / 1000) kB at the end (5,000 kB unpruned)")

// MARK: The wiring, read as text: what the pure rules above cannot see

/// `path`'s text; the mutants give another folder.
func text(_ path: String) -> String {
    let root = ProcessInfo.processInfo.environment["SILL_CHECK_ROOT"] ?? "."
    return (try? String(contentsOfFile: root + "/" + path, encoding: .utf8)) ?? ""
}
/// From `head` to the end of its function or property, holding `parts` in this order.
func holds(_ path: String, _ head: String, _ parts: String...) -> Bool {
    let t = text(path)
    guard let r = t.range(of: head) else { return false }
    let rest = t[r.lowerBound...], body = rest[..<(rest.range(of: "\n    }\n")?.upperBound ?? rest.endIndex)]
    var from = body.startIndex
    for p in parts {
        guard let f = body.range(of: p, range: from..<body.endIndex) else { return false }
        from = f.upperBound
    }
    return true
}
let catalog = "Sources/SillHost/WindowCatalog.swift", server = "Sources/SillHost/StreamServer.swift", client = "iOSClient/StreamClient.swift"
check(holds(catalog, "    private func refreshThumbnails() async {", "guard thumbnailsShown else { return }", "sendThumbnail(id, last)", "for w in windows {",
            "|| withholding || !thumbnailsShown { return }", "SCScreenshotManager.captureImage(", "if withholding { return }",
            "guard listed.contains(where: { $0.id == w.windowID }) else { continue }", "sendThumbnail(w.windowID, jpeg)"),
      "wiring: a pass out of sight takes none, one under way stops at the next window, and a closed window's is dropped")
check(holds(catalog, "    var thumbnailsShown = true {", "if thumbnailsShown && !oldValue { lookNow() }")
      && holds(catalog, "    private func lookNow() {", "passOwed = true", "sleeper?.cancel()"), "wiring: in sight again, a pass at once, asleep or not")
check(text("Sources/SillHost/StreamCoordinator.swift").contains("server.onThumbnailsShownChanged = { [weak self] shown in Task { @MainActor in self?.catalog.thumbnailsShown = shown } }"),
      "wiring: the catalog hears what the server found")
check(holds(server, "    private func updateThumbnailsShown() {", "ThumbnailPolicy.wanted(by: clients.values.map(\\.takes))", "onThumbnailsShownChanged?(now)")
      && text(server).components(separatedBy: "        updateThumbnailsShown()\n").count == 4, "wiring: …as a device joins, leaves, or says so")
check(text(client).contains("self.thumbnailData.keep(only: live)"), "wiring: the device's list prunes the bytes")

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
