// The stream shader (iOSClient/StreamShader.swift) on this Mac's GPU against PictureSmoothing's CPU
// reference: one pass of every filter, across and down, growing, shrinking and at the same size,
// pixel for pixel; then both passes where a zoomed plan (PictureSmoothing.plan) puts them, as
// MetalStreamRenderer draws. Compiled with StreamShader.swift and PictureSmoothing.swift (run.sh).
// Without a Metal device (some CI machines) it says so and passes.
import Foundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Metal
import VideoToolbox

var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
}

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
    print("gpu: no Metal device here: skipped")
    exit(0)
}
let library: MTLLibrary
do { library = try device.makeLibrary(source: StreamShader.source, options: nil) } catch {
    print("FAIL the shader compiles: \(error)"); exit(1)
}
let descriptor = MTLRenderPipelineDescriptor()
descriptor.vertexFunction = library.makeFunction(name: StreamShader.vertex)
descriptor.fragmentFunction = try! StreamShader.function(StreamShader.fragment, in: library)
descriptor.colorAttachments[0].pixelFormat = .rgba32Float
let pipeline = try! device.makeRenderPipelineState(descriptor: descriptor)

func texture(_ w: Int, _ h: Int, _ values: [Float]?) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: w, height: h, mipmapped: false)
    d.usage = [.shaderRead, .renderTarget]
    d.storageMode = .shared
    let t = device.makeTexture(descriptor: d)!
    if let values {
        let px: [Float] = values.flatMap { v -> [Float] in [v, v, v, 1] }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 16)
    }
    return t
}

/// One pass of the shader over `row` (m pixels) to `n`, across (axis 0) or down (axis 1).
func gpuPass(_ row: [Double], to n: Int, filter: PictureSmoothing.Filter, axis: Int32, clampOut: Bool) -> [Double] {
    let m = row.count
    let values = row.map(Float.init)
    // Two lines of the row, so the other axis has more than one pixel to keep apart.
    let src = axis == 0 ? texture(m, 2, values + values) : texture(2, m, values.flatMap { [$0, $0] })
    let dst = axis == 0 ? texture(n, 2, nil) : texture(2, n, nil)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = dst
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    let buffer = queue.makeCommandBuffer()!
    let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)!
    encoder.setRenderPipelineState(pipeline)
    var p = StreamShader.Params(origin: SIMD2(0, 0), size: SIMD2(Float(dst.width), Float(dst.height)), filter: filter.shaderMode, axis: axis,
                                clampOut: clampOut ? 1 : 0)
    encoder.setFragmentBytes(&p, length: MemoryLayout<StreamShader.Params>.stride, index: 0)
    encoder.setFragmentTexture(src, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    buffer.commit()
    buffer.waitUntilCompleted()
    var out = [Float](repeating: 0, count: dst.width * dst.height * 4)
    dst.getBytes(&out, bytesPerRow: dst.width * 16, from: MTLRegionMake2D(0, 0, dst.width, dst.height), mipmapLevel: 0)
    return (0..<n).map { i in Double(axis == 0 ? out[i * 4] : out[i * 2 * 4]) }
}

let stripes = (0..<64).map { ($0 / 4) % 2 == 0 ? 0.0 : 1.0 }
let ramp = (0..<64).map { Double($0) / 63 }
for filter in [PictureSmoothing.Filter.nearest, .bilinear, .bicubic, .lanczos] {
    for (name, row) in [("stripes", stripes), ("a ramp", ramp)] {
        for n in [68, 30, 64, 160] {
            let want = PictureSmoothing.resample(row, to: n, filter: filter)
            for axis: Int32 in [0, 1] {
                let got = gpuPass(row, to: n, filter: filter, axis: axis, clampOut: false)
                let worst = zip(got, want).map { abs($0 - $1) }.max() ?? 1
                check(got.count == want.count && worst < 1e-3,
                      "\(filter), \(name) 64 → \(n) \(axis == 0 ? "across" : "down"): the reference within \(String(format: "%.1e", worst))")
            }
        }
    }
}
let rung = gpuPass(stripes, to: 68, filter: .lanczos, axis: 0, clampOut: true)
check(rung.allSatisfy { $0 >= 0 && $0 <= 1 }, "the last pass clamps Lanczos's ringing to black and white")


/// One pass of the shader from `src` into `dst`, with a viewport and the shader's origin and size, as
/// MetalStreamRenderer's `pass` runs it.
func gpuStep(_ src: MTLTexture, into dst: MTLTexture, _ step: (viewport: CGRect, origin: CGPoint, size: CGSize),
             filter: PictureSmoothing.Filter, axis: Int32, clampOut: Bool) {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = dst
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    let buffer = queue.makeCommandBuffer()!
    let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)!
    encoder.setRenderPipelineState(pipeline)
    let v = step.viewport
    encoder.setViewport(MTLViewport(originX: v.minX, originY: v.minY, width: v.width, height: v.height, znear: 0, zfar: 1))
    var p = StreamShader.Params(origin: SIMD2(Float(step.origin.x), Float(step.origin.y)),
                                size: SIMD2(Float(step.size.width), Float(step.size.height)),
                                filter: filter.shaderMode, axis: axis, clampOut: clampOut ? 1 : 0)
    encoder.setFragmentBytes(&p, length: MemoryLayout<StreamShader.Params>.stride, index: 0)
    encoder.setFragmentTexture(src, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    buffer.commit()
    buffer.waitUntilCompleted()
}

// A 48 × 30 picture filling a 96 × 60 pt view at 1×, zoomed 2× on its middle: the drawable is 96 × 60, the
// picture 192 × 120 at (-48, -30). Both passes against the reference resampled to 192 × 120, cropped.
let (sw, sh) = (48, 30)
let image: [[Double]] = (0..<sh).map { y in (0..<sw).map { x in Double((x * 7 + y * 13) % 17) / 16 } }
if let plan = PictureSmoothing.plan(bounds: CGSize(width: 96, height: 60), screenScale: 1,
                                    videoRect: CGRect(x: 0, y: 0, width: 96, height: 60), zoomScale: 2,
                                    visible: CGRect(x: 24, y: 15, width: 48, height: 30)) {
    check(plan.picture == CGRect(x: -48, y: -30, width: 192, height: 120) && plan.drawable == CGSize(width: 96, height: 60),
          "the zoomed plan the passes are drawn with")
    for filter in [PictureSmoothing.Filter.nearest, .bilinear, .bicubic, .lanczos] {
        let src = texture(sw, sh, image.flatMap { $0.map(Float.init) })
        let mid = texture(plan.x1 - plan.x0, sh, nil)
        let dst = texture(Int(plan.drawable.width), Int(plan.drawable.height), nil)
        gpuStep(src, into: mid, plan.across(sourceRows: sh), filter: filter, axis: 0, clampOut: false)
        gpuStep(mid, into: dst, plan.down(), filter: filter, axis: 1, clampOut: true)
        var out = [Float](repeating: 0, count: dst.width * dst.height * 4)
        dst.getBytes(&out, bytesPerRow: dst.width * 16, from: MTLRegionMake2D(0, 0, dst.width, dst.height), mipmapLevel: 0)
        // The reference: each row to 192 wide, columns 48..<144; then each column to 120 tall, rows 30..<90.
        let rows = image.map { Array(PictureSmoothing.resample($0, to: 192, filter: filter)[48..<144]) }
        var worst = 0.0
        for x in 0..<96 {
            let column = PictureSmoothing.resample(rows.map { $0[x] }, to: 120, filter: filter)
            for y in 0..<60 {
                let want = min(1, max(0, column[30 + y]))
                worst = max(worst, abs(Double(out[(y * dst.width + x) * 4]) - want))
            }
        }
        check(worst < 2e-3, "\(filter), zoomed 2×: both passes where the plan puts them, the reference within \(String(format: "%.1e", worst))")
    }
} else { check(false, "the zoomed plan the passes are drawn with") }

// One pass against the two it stands in for, wherever PictureSmoothing.passes picks it, in the drawable's own 8 bits a
// channel and through the renderer's .rgba16Float: every channel of every pixel, the black around the picture included.
// A picture of noise in colour, so no pixel is like its neighbour. Where `passes` says two, one pass must not draw the
// same: the case is there to show why.
func state(_ fragment: String, _ format: MTLPixelFormat, planar: Bool = false) -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = library.makeFunction(name: StreamShader.vertex)
    d.fragmentFunction = try! StreamShader.function(fragment, in: library, planar: planar)
    d.colorAttachments[0].pixelFormat = format
    return try! device.makeRenderPipelineState(descriptor: d)
}
let across16 = state(StreamShader.fragment, .rgba16Float), down8 = state(StreamShader.fragment, .bgra8Unorm)
let only8 = state(StreamShader.only, .bgra8Unorm)

func target(_ w: Int, _ h: Int, _ format: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = [.shaderRead, .renderTarget]; d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
}
func run(_ pipeline: MTLRenderPipelineState, _ src: MTLTexture, into dst: MTLTexture, _ step: (viewport: CGRect, origin: CGPoint, size: CGSize),
         mode: Int32, axis: Int32 = 0, clampOut: Int32 = 0,
         chroma: MTLTexture? = nil, colour: StreamShader.Colour? = nil) {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = dst
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    pass.colorAttachments[0].storeAction = .store
    let buffer = queue.makeCommandBuffer()!, encoder = buffer.makeRenderCommandEncoder(descriptor: pass)!
    let v = step.viewport
    encoder.setRenderPipelineState(pipeline)
    encoder.setViewport(MTLViewport(originX: v.minX, originY: v.minY, width: v.width, height: v.height, znear: 0, zfar: 1))
    var p = StreamShader.Params(origin: SIMD2(Float(step.origin.x), Float(step.origin.y)), size: SIMD2(Float(step.size.width), Float(step.size.height)),
                                filter: mode, axis: axis, clampOut: clampOut)
    encoder.setFragmentBytes(&p, length: MemoryLayout<StreamShader.Params>.stride, index: 0)
    encoder.setFragmentTexture(src, index: 0)
    encoder.setFragmentTexture(chroma, index: 1)
    if var colour { encoder.setFragmentBytes(&colour, length: MemoryLayout<StreamShader.Colour>.stride, index: 1) }
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding(); buffer.commit(); buffer.waitUntilCompleted()
}
func bytes(_ t: MTLTexture) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: t.width * t.height * 4)
    t.getBytes(&out, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    return out
}
/// The most two pictures differ in any channel, in steps of 255, and how many channels differ at all.
func differ(_ a: [UInt8], _ b: [UInt8]) -> (worst: Int, share: Double) {
    let d = zip(a, b).map { abs(Int($0) - Int($1)) }
    return (d.max() ?? 255, Double(d.count { $0 > 0 }) / Double(max(1, d.count)))
}

let (nw, nh) = (302, 190)
var seed: UInt32 = 7
let noisy = target(nw, nh, .bgra8Unorm)
noisy.replace(region: MTLRegionMake2D(0, 0, nw, nh), mipmapLevel: 0, withBytes: (0..<(nw * nh * 4)).map { i -> UInt8 in
    seed = seed &* 1664525 &+ 1013904223
    return i % 4 == 3 ? 255 : UInt8(truncatingIfNeeded: seed >> 24)
}, bytesPerRow: nw * 4)

func layout(_ pane: CGSize, _ video: CGRect, zoom: CGFloat = 1, visible: CGRect? = nil) -> PictureSmoothing.Plan {
    PictureSmoothing.plan(bounds: pane, screenScale: 1, videoRect: video, zoomScale: zoom, visible: visible ?? CGRect(origin: .zero, size: pane))!
}
let wide = CGSize(width: 400, height: 300)
let layouts: [(String, PictureSmoothing.Plan)] = [
    ("one for one, letterboxed", layout(wide, CGRect(x: 49, y: 55, width: 302, height: 190))),
    ("grown", layout(wide, CGRect(x: 0, y: 24, width: 400, height: 252))),
    ("grown across alone", layout(wide, CGRect(x: 0, y: 55, width: 400, height: 190))),
    ("shrunk", layout(wide, CGRect(x: 60, y: 62, width: 280, height: 176))),
    ("shrunk down alone", layout(wide, CGRect(x: 0, y: 62, width: 400, height: 150))),
    ("zoomed 2.37×", layout(wide, CGRect(x: 0, y: 24, width: 400, height: 252), zoom: 2.37, visible: CGRect(x: 91.3, y: 3.7, width: 168.8, height: 126.6))),
]
for (name, plan) in layouts {
    for filter in [PictureSmoothing.Filter.nearest, .bilinear, .bicubic, .lanczos] {
        let size = (Int(plan.drawable.width), Int(plan.drawable.height))
        let mid = target(plan.x1 - plan.x0, nh, .rgba16Float), two = target(size.0, size.1, .bgra8Unorm), one = target(size.0, size.1, .bgra8Unorm)
        run(across16, noisy, into: mid, plan.across(sourceRows: nh), mode: filter.shaderMode)
        run(down8, mid, into: two, plan.down(), mode: filter.shaderMode, axis: 1, clampOut: 1)
        switch PictureSmoothing.passes(filter, plan: plan, sourceWidth: nw, sourceHeight: nh) {
        case .one(let f):
            run(only8, noisy, into: one, plan.only(), mode: f.shaderMode)
            let d = differ(bytes(one), bytes(two))
            // A copy is exact; a blend may round the other way where the half floats between the passes did.
            check(d.worst <= (f == .nearest ? 0 : 1), "\(filter), \(name): one pass as the two, \(d.worst)/255 at most, \(String(format: "%.2f", d.share * 100))% of the channels")
        case .two where filter == .bilinear:
            run(only8, noisy, into: one, plan.only(), mode: filter.shaderMode)
            let d = differ(bytes(one), bytes(two))
            check(d.worst > 8, "\(filter), \(name): two passes, which one would not draw (\(d.worst)/255 apart)")
        case .two: break
        }
    }
}

// The decoder's own two planes (4:2:0) read by the shader, against the BGRA VideoToolbox makes of the same buffer, which is
// what the renderer drew until 2026-12-27: three matrices and both ranges, blocks of colour with edges in both directions.
// Then every level where every layout puts it, from the planes and from that same picture in RGB.
typealias Planes = (y: MTLTexture, c: MTLTexture, colour: StreamShader.Colour, bgra: [UInt8])
func planes(_ w: Int, _ h: Int, matrix: CFString, full: Bool) -> Planes? {
    func buffer(_ format: OSType) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, format, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &b)
        return b
    }
    guard let from = buffer(full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
          let to = buffer(kCVPixelFormatType_32BGRA) else { return nil }
    CVBufferSetAttachment(from, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate)
    let y = target(w, h, .r8Unorm), c = target(w / 2, h / 2, .rg8Unorm)
    CVPixelBufferLockBaseAddress(from, [])
    let yp = CVPixelBufferGetBaseAddressOfPlane(from, 0)!.assumingMemoryBound(to: UInt8.self), yr = CVPixelBufferGetBytesPerRowOfPlane(from, 0)
    let cp = CVPixelBufferGetBaseAddressOfPlane(from, 1)!.assumingMemoryBound(to: UInt8.self), cr = CVPixelBufferGetBytesPerRowOfPlane(from, 1)
    for j in 0..<h { for i in 0..<w { yp[j * yr + i] = UInt8(16 + (i * 7 + j * 13) % 220) } }
    for j in 0..<(h / 2) { for i in 0..<(w / 2) {
        cp[j * cr + 2 * i] = UInt8(40 + (i / 5 * 37 + j / 3 * 23) % 180); cp[j * cr + 2 * i + 1] = UInt8(40 + (i / 5 * 19 + j / 3 * 41) % 180)
    } }
    y.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: yp, bytesPerRow: yr)
    c.replace(region: MTLRegionMake2D(0, 0, w / 2, h / 2), mipmapLevel: 0, withBytes: cp, bytesPerRow: cr)
    CVPixelBufferUnlockBaseAddress(from, [])
    var session: VTPixelTransferSession?
    VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
    guard let session, VTPixelTransferSessionTransferImage(session, from: from, to: to) == noErr else { return nil }
    CVPixelBufferLockBaseAddress(to, .readOnly); defer { CVPixelBufferUnlockBaseAddress(to, .readOnly) }
    let bp = CVPixelBufferGetBaseAddress(to)!.assumingMemoryBound(to: UInt8.self), br = CVPixelBufferGetBytesPerRow(to)
    return (y, c, StreamShader.Colour(of: from), (0..<h).flatMap { j in Array(UnsafeBufferPointer(start: bp + j * br, count: w * 4)) })
}
let planarOnly = state(StreamShader.only, .bgra8Unorm, planar: true), planarAcross = state(StreamShader.fragment, .rgba16Float, planar: true)
let copy = (viewport: CGRect(x: 0, y: 0, width: nw, height: nh), origin: CGPoint.zero, size: CGSize(width: nw, height: nh))
for (name, matrix) in [("BT.709", kCVImageBufferYCbCrMatrix_ITU_R_709_2), ("BT.601", kCVImageBufferYCbCrMatrix_ITU_R_601_4),
                       ("BT.2020", kCVImageBufferYCbCrMatrix_ITU_R_2020)] {
    for full in [true, false] {
        guard let p = planes(nw, nh, matrix: matrix, full: full) else { check(false, "\(name): VideoToolbox makes BGRA of it"); continue }
        let rgb = target(nw, nh, .bgra8Unorm)
        run(planarOnly, p.y, into: rgb, copy, mode: 0, chroma: p.c, colour: p.colour)
        let d = differ(bytes(rgb), p.bgra)
        check(d.worst <= 2, "\(name), \(full ? "full" : "video") range: the planes in RGB as VideoToolbox makes them, \(d.worst)/255 at most")
        guard name == "BT.709", full else { continue }
        for (where_, plan) in layouts {
            for filter in [PictureSmoothing.Filter.nearest, .bilinear, .bicubic, .lanczos] {
                func drawn(_ src: MTLTexture, _ one: MTLRenderPipelineState, _ first: MTLRenderPipelineState, _ chroma: MTLTexture?) -> [UInt8] {
                    let dst = target(Int(plan.drawable.width), Int(plan.drawable.height), .bgra8Unorm)
                    if case .one(let f) = PictureSmoothing.passes(filter, plan: plan, sourceWidth: nw, sourceHeight: nh) {
                        run(one, src, into: dst, plan.only(), mode: f.shaderMode, chroma: chroma, colour: p.colour)
                    } else {
                        let mid = target(plan.x1 - plan.x0, nh, .rgba16Float)
                        run(first, src, into: mid, plan.across(sourceRows: nh), mode: filter.shaderMode, chroma: chroma, colour: p.colour)
                        run(down8, mid, into: dst, plan.down(), mode: filter.shaderMode, axis: 1, clampOut: 1)
                    }
                    return bytes(dst)
                }
                let d = differ(drawn(p.y, planarOnly, planarAcross, p.c), drawn(rgb, only8, across16, nil))
                check(d.worst <= 2, "\(filter), \(where_): from the planes as from RGB, \(d.worst)/255 at most")
            }
        }
    }
}

// The same with a real stream (HEVC, encoded here in software, never the Mac's one hardware encoder), decoded as the renderer
// asks and as it asked before: the range the decoder picks, the matrix it writes on the frames (none named: it says one
// itself), the colour space, and the picture, which carries the decoder's own word for where the colour lies.
func decoded(_ sample: CMSampleBuffer, _ formats: Any) -> CVPixelBuffer? {
    var made: VTDecompressionSession?, image: CVPixelBuffer?
    guard let format = CMSampleBufferGetFormatDescription(sample) else { return nil }
    VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil,
                                 imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: formats, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary,
                                 outputCallback: nil, decompressionSessionOut: &made)
    guard let session = made else { return nil }
    VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { _, _, i, _, _ in image = i }
    VTDecompressionSessionWaitForAsynchronousFrames(session)
    VTDecompressionSessionInvalidate(session)
    return image
}
func encoded(_ image: CVPixelBuffer, matrix: CFString?) -> CMSampleBuffer? {
    var made: VTCompressionSession?, out: CMSampleBuffer?
    VTCompressionSessionCreate(allocator: nil, width: Int32(CVPixelBufferGetWidth(image)), height: Int32(CVPixelBufferGetHeight(image)),
                               codecType: kCMVideoCodecType_HEVC, encoderSpecification: [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: false] as CFDictionary,
                               imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made)
    guard let session = made else { return nil }
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_Quality, value: 1.0 as CFNumber)
    if let matrix { VTSessionSetProperty(session, key: kVTCompressionPropertyKey_YCbCrMatrix, value: matrix) }
    VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil,
                                    infoFlagsOut: nil) { _, _, sample in out = sample }
    VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
    return out
}
func plane(_ image: CVPixelBuffer, _ i: Int, _ format: MTLPixelFormat) -> MTLTexture {
    let flat = CVPixelBufferGetPlaneCount(image) == 0
    let w = flat ? CVPixelBufferGetWidth(image) : CVPixelBufferGetWidthOfPlane(image, i), h = flat ? CVPixelBufferGetHeight(image) : CVPixelBufferGetHeightOfPlane(image, i)
    let t = target(w, h, format)
    CVPixelBufferLockBaseAddress(image, .readOnly); defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: (flat ? CVPixelBufferGetBaseAddress(image) : CVPixelBufferGetBaseAddressOfPlane(image, i))!,
              bytesPerRow: flat ? CVPixelBufferGetBytesPerRow(image) : CVPixelBufferGetBytesPerRowOfPlane(image, i))
    return t
}
let (hw, hh) = (640, 400)
streams: for (name, matrix) in [("BT.709", kCVImageBufferYCbCrMatrix_ITU_R_709_2 as CFString?), ("BT.601", kCVImageBufferYCbCrMatrix_ITU_R_601_4), ("no matrix", nil)] {
    for full in [true, false] {
        let format = full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let what = "a stream, \(name), \(full ? "full" : "video") range"
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, hw, hh, format, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        guard let image = made else { check(false, what); continue }
        if let matrix { CVBufferSetAttachment(image, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate) }
        CVPixelBufferLockBaseAddress(image, [])
        for p in 0..<2 {        // strong colours in blocks, their edges in both directions
            let base = CVPixelBufferGetBaseAddressOfPlane(image, p)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRowOfPlane(image, p)
            for j in 0..<CVPixelBufferGetHeightOfPlane(image, p) { for i in 0..<hw {
                base[j * row + i] = p == 0 ? UInt8(60 + (i / 40 * 31 + j / 40 * 47) % 130) : UInt8(50 + (i / 2 / 11 * (i % 2 == 0 ? 37 : 59) + j / 7 * 23) % 160)
            } }
        }
        CVPixelBufferUnlockBaseAddress(image, [])
        guard let sample = encoded(image, matrix: matrix) else { print("gpu: no software HEVC encoder here: the streams skipped"); break streams }
        guard let before = decoded(sample, kCVPixelFormatType_32BGRA),
              let now = decoded(sample, [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]) else { check(false, "\(what): it decodes"); continue }
        func space(_ b: CVPixelBuffer) -> CGColorSpace? { CVBufferCopyAttachments(b, .shouldPropagate).flatMap { CVImageBufferCreateColorSpaceFromAttachments($0)?.takeRetainedValue() } }
        check(CVPixelBufferGetPixelFormatType(now) == format && CVBufferHasAttachment(now, kCVImageBufferYCbCrMatrixKey) && space(now) == space(before),
              "\(what): decoded in its own range, a matrix on it, the colour space of before")
        let rgb = target(hw, hh, .bgra8Unorm)
        run(planarOnly, plane(now, 0, .r8Unorm), into: rgb, (CGRect(x: 0, y: 0, width: hw, height: hh), .zero, CGSize(width: hw, height: hh)), mode: 0,
            chroma: plane(now, 1, .rg8Unorm), colour: StreamShader.Colour(of: now))
        let d = differ(bytes(rgb), bytes(plane(before, 0, .bgra8Unorm)))
        check(d.worst <= 3, "\(what): in RGB as the decoder's own BGRA, \(d.worst)/255 at most")
    }
}
check(StreamShader.Colour(matrix: nil, fullRange: true) == StreamShader.Colour(matrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String, fullRange: true),
      "a frame that names no matrix: BT.709")

print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
