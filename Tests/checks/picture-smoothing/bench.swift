// What Picture Smoothing's drawing costs this Mac's GPU, and its decoder, before and after 2026-12-27 (`run.sh --bench`; no check,
// CI does not run it): two passes from BGRA against what PictureSmoothing.passes picks, from BGRA and from 4:2:0, at the sizes of an iPhone Duo's inner
// screen (2804 × 1700). The ways take turns, frame by frame, so a clock that moves moves both. A Mac's GPU, not a
// phone's: the bytes are the same there, the times are not.
import Foundation
import CoreGraphics
import CoreMedia
import Metal
import VideoToolbox

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { print("no Metal device here"); exit(0) }
let library = try! device.makeLibrary(source: StreamShader.source, options: nil)
func state(_ fragment: String, _ format: MTLPixelFormat, planar: Bool = false) -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = library.makeFunction(name: StreamShader.vertex)
    d.fragmentFunction = try! StreamShader.function(fragment, in: library, planar: planar)
    d.colorAttachments[0].pixelFormat = format
    return try! device.makeRenderPipelineState(descriptor: d)
}
func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = [.shaderRead, .renderTarget]; d.storageMode = .private
    return device.makeTexture(descriptor: d)!
}
/// Noise, in memory the GPU cannot compress: a plain colour, or a texture never written, would cost it less than a picture.
func noise(_ w: Int, _ h: Int, _ format: MTLPixelFormat, _ size: Int) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = .shaderRead; d.storageMode = .shared
    let t = device.makeTexture(descriptor: d)!
    var bytes = [UInt8](repeating: 0, count: w * h * size)
    bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * size)
    return t
}
let across = state(StreamShader.fragment, .rgba16Float), down = state(StreamShader.fragment, .bgra8Unorm), only = state(StreamShader.only, .bgra8Unorm)
let acrossPlanes = state(StreamShader.fragment, .rgba16Float, planar: true), onlyPlanes = state(StreamShader.only, .bgra8Unorm, planar: true)
var colour = StreamShader.Colour(matrix: nil, fullRange: true)

func pass(_ buffer: MTLCommandBuffer, _ pipeline: MTLRenderPipelineState, _ src: MTLTexture, into dst: MTLTexture,
          _ step: (viewport: CGRect, origin: CGPoint, size: CGSize), _ filter: PictureSmoothing.Filter, axis: Int32, last: Bool, chroma: MTLTexture? = nil) {
    let d = MTLRenderPassDescriptor()
    d.colorAttachments[0].texture = dst
    d.colorAttachments[0].loadAction = last ? .clear : .dontCare
    d.colorAttachments[0].storeAction = .store
    let e = buffer.makeRenderCommandEncoder(descriptor: d)!
    e.setRenderPipelineState(pipeline)
    e.setViewport(MTLViewport(originX: step.viewport.minX, originY: step.viewport.minY, width: step.viewport.width, height: step.viewport.height, znear: 0, zfar: 1))
    var p = StreamShader.Params(origin: SIMD2(Float(step.origin.x), Float(step.origin.y)), size: SIMD2(Float(step.size.width), Float(step.size.height)),
                                filter: filter.shaderMode, axis: axis, clampOut: last ? 1 : 0)
    e.setFragmentBytes(&p, length: MemoryLayout<StreamShader.Params>.stride, index: 0)
    e.setFragmentTexture(src, index: 0)
    e.setFragmentTexture(chroma, index: 1)
    if chroma != nil { e.setFragmentBytes(&colour, length: MemoryLayout<StreamShader.Colour>.stride, index: 1) }
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
}
func timed(_ draw: (MTLCommandBuffer) -> Void) -> Double {
    let buffer = queue.makeCommandBuffer()!
    draw(buffer); buffer.commit(); buffer.waitUntilCompleted()
    precondition(buffer.status == .completed, "a frame did not draw: \(String(describing: buffer.error))")
    return (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
}
func typical(_ t: [Double]) -> String { let s = t.sorted(); return String(format: "%.2f ms (p90 %.2f)", s[s.count / 2], s[s.count * 9 / 10]) }

print("GPU: \(device.name); the median of 300 frames")
let (w, h) = (2804, 1700)
for (name, filter, sw, sh) in [("None, shrunk", PictureSmoothing.Filter.nearest, 3024, 1898), ("High, one for one", .lanczos, w, h), ("Medium, one for one", .bicubic, w, h),
                               ("Low, grown", .bilinear, 1920, 1200), ("Low, shrunk", .bilinear, 3024, 1898), ("High, shrunk", .lanczos, 3024, 1898)] {
    let size = CGSize(width: w, height: h), whole = CGRect(origin: .zero, size: size)
    let plan = PictureSmoothing.plan(bounds: size, screenScale: 1, videoRect: whole, zoomScale: 1, visible: whole)!
    let src = noise(sw, sh, .bgra8Unorm, 4), mid = texture(w, sh, .rgba16Float), dst = texture(w, h, .bgra8Unorm)
    let y = noise(sw, sh, .r8Unorm, 1), c = noise(sw / 2, sh / 2, .rg8Unorm, 2)
    func two(_ b: MTLCommandBuffer) {
        pass(b, across, src, into: mid, plan.across(sourceRows: sh), filter, axis: 0, last: false)
        pass(b, down, mid, into: dst, plan.down(), filter, axis: 1, last: true)
    }
    let passes = PictureSmoothing.passes(filter, plan: plan, sourceWidth: sw, sourceHeight: sh)
    func now(_ b: MTLCommandBuffer, planar: Bool) {
        if case .one(let f) = passes {
            pass(b, planar ? onlyPlanes : only, planar ? y : src, into: dst, plan.only(), f, axis: 0, last: true, chroma: planar ? c : nil)
        } else {
            pass(b, planar ? acrossPlanes : across, planar ? y : src, into: mid, plan.across(sourceRows: sh), filter, axis: 0, last: false, chroma: planar ? c : nil)
            pass(b, down, mid, into: dst, plan.down(), filter, axis: 1, last: true)
        }
    }
    var before: [Double] = [], bgra: [Double] = [], planar: [Double] = []
    for i in 0..<320 {
        let a = timed(two), b = timed { now($0, planar: false) }, c = timed { now($0, planar: true) }
        if i >= 20 { before.append(a); bgra.append(b); planar.append(c) }
    }
    print("\(name), \(sw)×\(sh): before \(typical(before)), \(mid.allocatedSize / 1_000_000) MB between; now in \(passes == .two ? "two passes" : "one pass, 0 MB between"), "
          + "from BGRA \(typical(bgra)), from 4:2:0 \(typical(planar))")
}

// The decoder: a stream encoded here in software (never the Mac's one hardware encoder), decoded to BGRA and to 4:2:0 in
// turns, one frame at a time: from handing a frame over to its picture, and this process's own CPU time for it.
func stream(_ w: Int, _ h: Int, frames: Int) -> [CMSampleBuffer] {
    var made: VTCompressionSession?
    VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_HEVC,
                               encoderSpecification: [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: false] as CFDictionary,
                               imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made)
    guard let session = made else { return [] }
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: 40_000_000 as CFNumber)
    var out: [CMSampleBuffer] = []
    for n in 0..<frames {
        var image: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &image)
        guard let image else { return [] }
        CVPixelBufferLockBaseAddress(image, [])
        for p in 0..<2 {        // text-like rows that scroll 8 rows a frame
            let base = CVPixelBufferGetBaseAddressOfPlane(image, p)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRowOfPlane(image, p)
            for j in 0..<CVPixelBufferGetHeightOfPlane(image, p) {
                let line = j + n * (p == 0 ? 8 : 4)
                for i in 0..<w { base[j * row + i] = p == 1 ? 128 : (line % 24 < 14 && (i / 3 &* 2654435761 ^ line / 3 &* 40503) % 5 < 2 ? 40 : 235) }
            }
        }
        CVPixelBufferUnlockBaseAddress(image, [])
        VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: CMTime(value: Int64(n), timescale: 120), duration: .invalid,
                                        frameProperties: nil, infoFlagsOut: nil) { _, _, sample in if let sample { out.append(sample) } }
    }
    VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
    return out
}
for (sw, sh) in [(w, h), (3024, 1898)] {
    let frames = stream(sw, sh, frames: 40)
    guard let format = frames.first.flatMap(CMSampleBufferGetFormatDescription) else { print("no stream to decode"); continue }
    var times: [[Double]] = [[], []], cpu: [[Double]] = [[], []], sizes = [0, 0]
    for round in 0..<8 {
        let way = round % 2
        let formats: Any = way == 0 ? kCVPixelFormatType_32BGRA : [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        var made: VTDecompressionSession?
        VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil,
                                     imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: formats, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary,
                                     outputCallback: nil, decompressionSessionOut: &made)
        guard let session = made else { continue }
        for (i, frame) in frames.enumerated() {
            var after = 0.0
            let from = CFAbsoluteTimeGetCurrent(), spent = clock()
            VTDecompressionSessionDecodeFrame(session, sampleBuffer: frame, flags: [._EnableAsynchronousDecompression, ._1xRealTimePlayback], infoFlagsOut: nil) { status, _, image, _, _ in
                guard status == noErr, image != nil else { return }
                after = CFAbsoluteTimeGetCurrent()
                if let s = image.flatMap(CVPixelBufferGetIOSurface)?.takeUnretainedValue() { sizes[way] = IOSurfaceGetAllocSize(s) }
            }
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            precondition(after > 0, "a frame did not decode")
            if i >= 5 { times[way].append((after - from) * 1000); cpu[way].append(Double(clock() - spent) / Double(CLOCKS_PER_SEC) * 1000) }
        }
        VTDecompressionSessionInvalidate(session)
    }
    for (way, name) in ["BGRA", "4:2:0"].enumerated() where !times[way].isEmpty {
        print("decoding \(sw)×\(sh) to \(name): \(typical(times[way])), CPU \(typical(cpu[way])), \(String(format: "%.1f", Double(sizes[way]) / 1e6)) MB a frame")
    }
}
