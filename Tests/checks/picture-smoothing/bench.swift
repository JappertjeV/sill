// What Picture Smoothing's drawing costs this Mac's GPU, before and after the only pass (`run.sh --bench`; no check, CI
// does not run it): the two passes against what PictureSmoothing.passes picks, at the sizes of an iPhone Duo's inner
// screen (2804 × 1700). The ways take turns, frame by frame, so a clock that moves moves both. A Mac's GPU, not a
// phone's: the bytes are the same there, the times are not.
import Foundation
import CoreGraphics
import Metal

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { print("no Metal device here"); exit(0) }
let library = try! device.makeLibrary(source: StreamShader.source, options: nil)
func state(_ fragment: String, _ format: MTLPixelFormat) -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = library.makeFunction(name: StreamShader.vertex)
    d.fragmentFunction = library.makeFunction(name: fragment)
    d.colorAttachments[0].pixelFormat = format
    return try! device.makeRenderPipelineState(descriptor: d)
}
func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = [.shaderRead, .renderTarget]; d.storageMode = .private
    return device.makeTexture(descriptor: d)!
}
let across = state(StreamShader.fragment, .rgba16Float), down = state(StreamShader.fragment, .bgra8Unorm), only = state(StreamShader.only, .bgra8Unorm)

func pass(_ buffer: MTLCommandBuffer, _ pipeline: MTLRenderPipelineState, _ src: MTLTexture, into dst: MTLTexture,
          _ step: (viewport: CGRect, origin: CGPoint, size: CGSize), _ filter: PictureSmoothing.Filter, axis: Int32, last: Bool) {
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
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
}
func timed(_ draw: (MTLCommandBuffer) -> Void) -> Double {
    let buffer = queue.makeCommandBuffer()!
    draw(buffer); buffer.commit(); buffer.waitUntilCompleted()
    return (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
}
func typical(_ t: [Double]) -> String { let s = t.sorted(); return String(format: "%.2f ms (p90 %.2f)", s[s.count / 2], s[s.count * 9 / 10]) }

print("GPU: \(device.name); the median of 300 frames")
let (w, h) = (2804, 1700)
for (name, filter, sw, sh) in [("None, shrunk", PictureSmoothing.Filter.nearest, 3024, 1898), ("High, one for one", .lanczos, w, h), ("Medium, one for one", .bicubic, w, h),
                               ("Low, grown", .bilinear, 1920, 1200), ("Low, shrunk", .bilinear, 3024, 1898), ("High, shrunk", .lanczos, 3024, 1898)] {
    let size = CGSize(width: w, height: h), whole = CGRect(origin: .zero, size: size)
    let plan = PictureSmoothing.plan(bounds: size, screenScale: 1, videoRect: whole, zoomScale: 1, visible: whole)!
    let src = texture(sw, sh, .bgra8Unorm), mid = texture(w, sh, .rgba16Float), dst = texture(w, h, .bgra8Unorm)
    _ = timed { pass($0, down, dst, into: src, (CGRect(x: 0, y: 0, width: sw, height: sh), .zero, CGSize(width: sw, height: sh)), .nearest, axis: 0, last: true) }
    func two(_ b: MTLCommandBuffer) {
        pass(b, across, src, into: mid, plan.across(sourceRows: sh), filter, axis: 0, last: false)
        pass(b, down, mid, into: dst, plan.down(), filter, axis: 1, last: true)
    }
    var before: [Double] = [], after: [Double] = []
    guard case .one(let f) = PictureSmoothing.passes(filter, plan: plan, sourceWidth: sw, sourceHeight: sh) else {
        for i in 0..<320 { let t = timed(two); if i >= 20 { before.append(t) } }
        print("\(name), \(sw)×\(sh): two passes \(typical(before)), \(mid.allocatedSize / 1_000_000) MB between them; still two")
        continue
    }
    for i in 0..<320 {
        let a = timed(two), b = timed { pass($0, only, src, into: dst, plan.only(), f, axis: 0, last: true) }
        if i >= 20 { before.append(a); after.append(b) }
    }
    print("\(name), \(sw)×\(sh): two passes \(typical(before)), \(mid.allocatedSize / 1_000_000) MB between them; one pass \(typical(after)), 0 MB")
}
