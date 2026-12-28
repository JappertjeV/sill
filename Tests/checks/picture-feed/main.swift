// Who decodes the stream, and what the system's layer is given, run through the picture's own view and renderer
// (HEVCDisplayView, MetalStreamRenderer) as StreamClient drives them: built for Mac Catalyst, in no window, with the real
// decoders of this Mac and stand-ins for the clock and the client (stubs.swift). `run.sh` puts one probe in a copy of the
// view: what the layer was given last (`given`).
import UIKit
import AVFoundation
import StreamProtocol
setvbuf(stdout, nil, _IONBF, 0)
var bad = 0, checks = 0
func check(_ ok: Bool, _ s: String) { checks += 1; print((ok ? "ok   " : "FAIL ") + s); if !ok { bad += 1 } }
func pump(_ t: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: t)) }

// 240 frames of 320×240, each a flat grey of its own number, keyframes 0 and 120 alone: frames.plist (README.md).
func grey(_ i: Int) -> Int { 30 + i % 200 }
let stored = try! PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), format: nil) as! [String: Any]
let frames = zip(stored["f"] as! [Data], stored["k"] as! [Bool]).map { ($0, $1) }
let sets = ParameterSets(nalUnitHeaderLength: 4, sets: stored["s"] as! [Data])

let queue = DispatchQueue(label: "q")
let view = HEVCDisplayView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
view.renderQueue = queue
var asks = 0, backs = 0
view.onNeedsKeyframe = { asks += 1 }
view.onPictureBack = { backs += 1 }

let r = MetalStreamRenderer(filter: .nearest)!
/// What the layer was given last: a decoded picture's grey, -1 for a frame it decodes itself, nil once emptied (the probe).
func shown() -> Int? { queue.sync { given } }
/// Frames a..<b at 120 a second.
func play(_ a: Int, _ b: Int) { for i in a..<b { queue.sync { view.enqueue(frames[i].0, isKeyframe: frames[i].1) }; pump(1.0 / 120) } }
func fed() -> HEVCDisplayView.Fed { queue.sync { view.takeFed() } }
func route(_ s: PictureSmoothing.SystemFeed, _ own: MetalStreamRenderer?, from: PictureSmoothing.Route) {
    let h = PictureSmoothing.handover(from: from, to: .init(system: s, own: own != nil))
    view.showRenderer(own, handover: h)
    queue.sync { view.useRoute(system: s, own: own, handover: h) }
}
let twice = PictureSmoothing.Route(system: .stream, own: true), pip = PictureSmoothing.Route(system: .decoded, own: true), only = PictureSmoothing.Route(system: .nothing, own: true)
queue.sync { view.apply(sets) }
route(.stream, r, from: .systemOnly)
var t = CACurrentMediaTime(); play(0, 240); var el = CACurrentMediaTime() - t
var f = fed(); print(String(format: "BEFORE (both): %.2f s: ", el) + f.line)
check(f.system == 240 && f.own == 240, "before: every frame decoded twice")
queue.sync { view.clear(); view.apply(sets) }
route(.decoded, r, from: twice); asks = 0; _ = fed()
t = CACurrentMediaTime(); play(0, 240); el = CACurrentMediaTime() - t
f = fed(); print(String(format: "AFTER (offered): %.2f s: ", el) + f.line)
check(f.system == 0 && f.own == 240 && f.decoded <= Int(el * 10) + 2 && f.decoded > 5, "after: decoded once, about ten shared a second")
pump(0.3); check(shown().map { abs($0 - grey(239)) <= 2 } ?? false, "the covered layer holds the last frame")
_ = fed(); pump(0.4); check(fed() == .init(), "a still window: nothing more is shared")
// Lock: frames in flight, then blank.
play(0, 60); queue.sync { view.blank() }; _ = fed(); play(60, 110); pump(0.2)
f = fed(); check(f.decoded == 0 && f.own == 0, "blanked mid-stream: nothing onto either until a keyframe (\(f.line))")
check(shown() == nil, "blanked: the layer holds no picture")
// PiP starts mid-stream, the Mac's keyframe 0.5 s away.
play(0, 60); asks = 0; _ = fed(); queue.sync { blacks = 0 }
route(.stream, nil, from: pip)
check(asks == 1, "Picture in Picture starts: one keyframe asked for")
check(r.layer.superlayer == nil, "the renderer's layer is off the system's at once, so its pictures are seen (Automatic chosen too)")
play(60, 119); f = fed(); print("until the keyframe: " + f.line)
check(f.system == 0 && f.own == 59 && f.decoded >= 9, "until the keyframe the picture moves on, about thirty a second")
check(shown().map { abs($0 - grey(118)) <= 6 } ?? false, "and it is current")
play(119, 180); f = fed(); print("from the keyframe on: " + f.line)
check(f.system == 60 && f.own == 1, "from the keyframe on the layer decodes for itself, once")
pump(0.1); check(shown().map { $0 == -1 } ?? false, "and the layer has the stream's own frame")
check(view.sampleBufferLayer.sampleBufferRenderer.status != .failed, "the layer never failed")
check(queue.sync { blacks } == 0, "the bridge ends with nothing drawn: Sill is in the background")
// Paused and played.
queue.sync { view.setFrozen(true) }; _ = fed(); play(180, 200); check(fed() == .init(), "paused: nothing onto the layer")
check(shown().map { $0 == -1 } ?? false, "paused: the last picture stays")
asks = 0; queue.sync { view.setFrozen(false) }; check(asks == 1, "played: a keyframe asked for"); play(120, 150)
// Back in Sill, still offered.
asks = 0; route(.decoded, r, from: .systemOnly); check(asks == 1, "back in Sill: one keyframe asked for"); _ = fed()
play(0, 60); f = fed(); check(f.system == 0 && f.own == 60 && f.decoded >= 3, "back in Sill: decoded once (\(f.line))")
pump(0.2); check(shown().map { abs($0 - grey(59)) <= 2 } ?? false, "and the covered layer follows")
// Paused right as it starts, before the keyframe.
queue.sync { blacks = 0 }; route(.stream, nil, from: pip); queue.sync { view.setFrozen(true) }; _ = fed(); play(60, 90); pump(0.1)
check(queue.sync { blacks } == 0, "nor by a pause")
check(fed() == .init(), "paused before its keyframe: nothing more onto the layer"); queue.sync { view.setFrozen(false) }
play(90, 100); check(fed() == .init(), "and played: the bridge is over, a keyframe alone goes on")
// Locked while bridging.
route(.decoded, r, from: .systemOnly); play(0, 30); route(.stream, nil, from: pip); play(30, 40)
queue.sync { view.blank() }; _ = fed(); play(40, 70); pump(0.1); check(fed() == .init() && shown() == nil, "locked while bridging: nothing until a keyframe")
// Out and in within a tenth of a second.
route(.decoded, r, from: .systemOnly); play(0, 30); route(.stream, nil, from: pip); play(120, 124); route(.decoded, r, from: .systemOnly); play(0, 60); pump(0.2)
_ = fed(); play(60, 100); f = fed(); check(f.own == 40, "Picture in Picture left at once: the renderer is not cleared under the picture (\(f.line))")
// Offered while it plays, no keyframe.
route(.nothing, r, from: pip); pump(0.1); check(shown() == nil, "no longer offered: the layer keeps nothing")
asks = 0; _ = fed(); route(.decoded, r, from: only); check(asks == 0 && fed().decoded == 1, "offered: a picture at once, no keyframe asked")
pump(0.1); check(shown().map { abs($0 - grey(99)) <= 2 } ?? false, "and it is the newest")

// What the review of 2026-12-27 found.
func isGrey(_ i: Int) -> Bool { shown().map { abs($0 - grey(i)) <= 2 } ?? false }
func waited() -> Int { queue.sync { view.takeWaited() } }
// The last frame takes longer to decode than the layer is looked after: a still window sends no other.
slow = 0.25; play(120, 121); check(!isGrey(120), "a slow last frame is not there yet"); pump(0.7); slow = 0
check(isGrey(120), "a last frame that takes 0.25 s to decode reaches the layer"); _ = fed(); pump(0.3); check(fed() == .init(), "and then nothing more is shared")
// The covered layer interrupted: the renderer's picture again, no keyframe.
asks = 0; stopped = true; check(queue.sync { view.checkLayer("in the check") }, "the covered layer interrupted: seen"); pump(0.2)
check(!stopped, "flushed"); check(asks == 0 && fed().decoded == 1 && isGrey(120), "given the renderer's picture again, no keyframe asked for")
// Picture in Picture started, its keyframe taken, left, back with a keyframe, and started again, all within the first one's clean-up.
route(.stream, nil, from: pip); play(120, 121); route(.decoded, r, from: .systemOnly); play(0, 2); route(.stream, nil, from: pip); _ = fed()
play(2, 40); f = fed(); check(f.own == 38 && f.decoded >= 5, "started twice within a tenth of a second: the first clean-up leaves the second its decoder (\(f.line))")
// Left before its keyframe.
route(.decoded, r, from: .systemOnly); backs = 0; _ = waited(); _ = fed(); play(40, 50); check(fed().own == 0 && waited() == 10 && backs == 0, "left before its keyframe: the renderer waits for one")
play(120, 130); check(fed().own == 10 && backs == 1, "and is back with it"); pump(0.2); check(isGrey(129), "as is the covered layer")
// Started without having been offered, so the renderer is cleaned up a moment after the keyframe; back in Sill and started again before that.
route(.nothing, r, from: pip); route(.stream, nil, from: only); play(120, 121); route(.decoded, r, from: .systemOnly); play(0, 2); route(.stream, nil, from: pip); _ = fed()
play(2, 40); f = fed(); check(f.own == 38 && f.decoded >= 5, "a late clean-up leaves the renderer that decodes for Picture in Picture by now (\(f.line))")
route(.decoded, r, from: .systemOnly); play(120, 130)
// The Mac locks while the renderer's last picture still covers the layer's first.
route(.nothing, r, from: pip); route(.stream, nil, from: only); play(120, 121); check(r.newestDecoded.image != nil, "the renderer keeps its picture for a moment"); queue.sync { view.blank() }
check(r.newestDecoded.image == nil && shown() == nil, "locked in that moment: gone too")
// A decoder's last word after the system's layer took over asks for nothing.
play(0, 2); pump(0.3); check(r.layer.superlayer == nil, "and its layer goes once the system's shows"); asks = 0; r.onNeedsKeyframe?(); queue.sync {}; check(asks == 0, "a renderer that no longer decodes asks for no keyframe")
// No decoder can be made at the keyframe that ends the wait: not back until one can.
route(.decoded, r, from: .systemOnly); queue.sync { r.clear(); r.setFormat(HEVCDisplayView.format(sets)!) }
failing = true; queue.sync { r.setFormat(HEVCDisplayView.format(sets)!) }; asks = 0; backs = 0; _ = fed(); _ = waited()
play(0, 5); check(backs == 0 && asks == 1 && fed().own == 0 && waited() == 5, "no decoder at the keyframe: not said to be back, and one keyframe asked for (\(backs), \(asks))")
failing = false; play(5, 10); check(backs == 0 && fed().own == 0, "nor at another frame"); play(120, 130); check(backs == 1 && fed().own == 10, "back at the next keyframe")
// The same with the next keyframe on the queue already, before the ask is heard.
queue.sync { failing = true; r.setFormat(HEVCDisplayView.format(sets)!) }; asks = 0; backs = 0
queue.async { view.enqueue(frames[0].0, isKeyframe: true) }
queue.async { failing = false; view.enqueue(frames[120].0, isKeyframe: true) }
queue.sync {}; queue.sync {}; check(asks == 0 && backs == 1, "back at a keyframe already on its way: the ask that comes after it is dropped (\(asks), \(backs))")
// A keyframe the decoder refuses at once.
_ = fed(); asks = 0; backs = 0; rejecting = true; play(0, 1); rejecting = false; queue.sync {}
check(asks == 1 && backs == 0 && fed().own == 0 && !r.newestDecoded.decoding, "a keyframe refused at once: another asked for, not said to be back, none counted as decoding")
play(1, 3); check(fed().own == 0, "nothing builds on it"); play(120, 130); check(backs == 1 && fed().own == 10, "back at the next one")
// A keyframe the decoder takes, and only then finds bad: said to be back, so the ask must be opened again after it.
_ = fed(); asks = 0; backs = 0; spoiling = true; play(0, 1); pump(0.2); queue.sync {}; spoiling = false
check(asks == 1 && r.isBroken && !r.newestDecoded.decoding, "a keyframe found bad while decoding: another asked for (\(asks))"); _ = fed()
play(1, 3); check(fed().own == 0, "nothing builds on it either"); play(120, 130); check(backs == 1 && fed().own == 10, "back at the next one (\(backs))")
// The session ends with a picture owed to the layer.
play(130, 140); queue.sync { view.clear() }; _ = fed(); pump(0.3); check(fed() == .init() && shown() == nil, "the session over: nothing follows onto the layer")
let hdr = stored["hf"] as! [Data]
// HDR turns on: its first keyframe comes before the route that main then tells.
for (feed, from) in [(PictureSmoothing.SystemFeed.decoded, pip), (.nothing, only)] {
route(feed, r, from: .systemOnly); queue.sync { view.apply(sets) }; play(0, 20); pump(0.2); asks = 0; backs = 0; _ = fed()
queue.sync { view.apply(ParameterSets(nalUnitHeaderLength: 4, sets: stored["hs"] as! [Data])); view.enqueue(hdr[0], isKeyframe: true); view.enqueue(hdr[1], isKeyframe: false) }
f = fed(); check(f == .init(system: 2, own: 0, decoded: 0) && backs == 1, "HDR on: the layer decodes from its first keyframe (\(f.line))")
route(.stream, nil, from: from); queue.sync { view.enqueue(hdr[2], isKeyframe: false) }
check(asks == 0 && fed().system == 1, "and goes on when the route comes, no keyframe asked for"); pump(0.4)
check(r.layer.superlayer == nil && r.newestDecoded.image == nil, "the renderer and its layer gone from over it")
// Off and on again before main told either: the route for the SDR between them comes late.
queue.sync { view.apply(sets); view.apply(ParameterSets(nalUnitHeaderLength: 4, sets: stored["hs"] as! [Data])); view.enqueue(hdr[0], isKeyframe: true) }
asks = 0; _ = fed(); route(feed, r, from: .systemOnly); queue.sync { view.enqueue(hdr[1], isKeyframe: false) }
route(.stream, nil, from: from); queue.sync { view.enqueue(hdr[2], isKeyframe: false) }
check(asks == 0 && fed().system == 2 && shown() == -1, "HDR off and on: a late route for the SDR between stops nothing")
pump(0.4); queue.sync { view.clear() }
}
print("picture-feed: \(checks) checks, \(bad) failed"); exit(bad == 0 ? 0 : 1)
