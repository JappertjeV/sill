// Stand-ins for what the display view knows of the app beside the picture: the screen's clock, which here times nothing, and the client.
import UIKit
import CoreMedia
import StreamProtocol
final class FrameClock {
    var paces = false
    func register(in w: UIWindow?) {}
    func follow(_ s: UIWindowScene?, stream: Int?, counting: Bool) {}
    func sized() {}
    func turn(at: Double) -> FramePace.Cushion.Turn? { nil }
    func counts(at: Double) -> Bool { false }
    func timesDecoding(at: Double) -> Bool { false }
    func decodes(in: Double) {}
    func came(at: Double, own: Bool, stamp: Double = .nan, turn: FramePace.Cushion.Turn? = nil) {}
    func decoded(arrived: Double, at: Double) {}
    func replaced() {}
    func presented(arrived: Double, at: Double) {}
    func layer(_ m: (Int, Int)?, at: Double) {}
}
enum Moves { static func moved() {} }
final class StreamClient { struct CursorShape { var image: UIImage; var size: CGSize; var hotspot: CGPoint } }

/// run.sh's faults: no decoder can be made (`failing`), it refuses every frame at once (`rejecting`) or takes it and then finds it bad (`spoiling`), each picture takes this much longer to decode (`slow`), and the
/// system's layer says that it takes nothing before a flush (`stopped`).
var failing = false
var rejecting = false
var spoiling = false
/// How often a renderer drew black (run.sh's probe): GPU work, which iOS refuses in the background.
var blacks = 0
var slow = 0.0
var stopped = false
/// What the system's layer was given last (run.sh's probe): a decoded picture's grey, -1 for a frame of the stream, nil once emptied.
var given: Int?
/// A flat picture's grey, in video range as main.swift made it.
func luma(_ b: CVPixelBuffer?) -> Int? {
    guard let b else { return nil }
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    if CVPixelBufferIsPlanar(b) {
        let v = Double(CVPixelBufferGetBaseAddressOfPlane(b, 0)!.load(fromByteOffset: 4000, as: UInt8.self))
        // The stream's own video range, which the renderer's decoder gives since #13 (Picture Smoothing from 4:2:0), is the
        // grey as it was made; the full range of `run.sh`'s second build is brought back to it.
        if CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange { return Int(v) }
        return Int((v / 255 * 219 + 16).rounded())
    }
    let v = Double(CVPixelBufferGetBaseAddress(b)!.load(fromByteOffset: 4001, as: UInt8.self))    // BGRA: back to video range
    return Int((v / 255 * 219 + 16).rounded())
}
