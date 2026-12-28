import Foundation
import CoreVideo
import Metal

/// The Metal shader MetalStreamRenderer draws a picture with, compiled when it starts (no .metal file
/// to build). One pass resamples along one axis with one of PictureSmoothing's filters, exactly as
/// `PictureSmoothing.resample` does (a check holds it to that on the GPU): across into an
/// intermediate texture, then down into the drawable. Where one pass draws the same (`PictureSmoothing.passes`),
/// `only` does both directions at once, straight into the drawable. A pass reads RGB, or
/// the decoder's own two planes, brightness and colour (`planar`). Text, and the parameters' layout.
enum StreamShader {
    static let vertex = "streamVertex"
    static let fragment = "streamPass"
    /// Both directions in one pass: the nearest pixel, or bilinear where the picture does not shrink. `axis` and
    /// `clampOut` are not read: neither rings.
    static let only = "streamOnly"

    /// The fragment's parameters, laid out as the shader's `Params` (32 bytes on both sides).
    struct Params {
        /// Where the pass draws in its target, in pixels (the picture's rectangle in the drawable).
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
        /// PictureSmoothing.Filter.shaderMode.
        var filter: Int32
        /// 0 across, 1 down.
        var axis: Int32
        /// Non-zero on the last pass: Lanczos and bicubic ring past black and white.
        var clampOut: Int32
    }

    /// One of the functions above, for a source in RGB (texture 0) or in two planes (`planar`: brightness in texture 0,
    /// colour at half the size in texture 1, and `Colour` in buffer 1).
    static func function(_ name: String, in library: MTLLibrary, planar: Bool = false) throws -> MTLFunction {
        let values = MTLFunctionConstantValues()
        var planar = planar
        values.setConstantValue(&planar, type: .bool, index: 0)
        return try library.makeFunction(name: name, constantValues: values)
    }

    /// Y′CbCr to RGB, laid out as the shader's `Colour`: what red, green and blue take of Y′, Cb, Cr and 1, as the planes'
    /// textures give them (0 to 1).
    struct Colour: Equatable {
        var red: SIMD4<Float>, green: SIMD4<Float>, blue: SIMD4<Float>

        /// `matrix`: the frame's own (kCVImageBufferYCbCrMatrixKey; VideoToolbox puts one on every frame it decodes, for a
        /// stream that names none too), BT.709 for one not known here. `fullRange`: 0 to 255, else 16 to 235 and 240.
        init(matrix: String?, fullRange: Bool) {
            let kr: Double, kb: Double
            switch matrix as CFString? {
            case kCVImageBufferYCbCrMatrix_ITU_R_601_4: (kr, kb) = (0.299, 0.114)
            case kCVImageBufferYCbCrMatrix_ITU_R_2020: (kr, kb) = (0.2627, 0.0593)
            default: (kr, kb) = (0.2126, 0.0722)
            }
            let kg = 1 - kr - kb
            let y = fullRange ? 1 : 255.0 / 219, c = fullRange ? 1 : 255.0 / 224
            let black = fullRange ? 0 : 16.0 / 255, grey = 128.0 / 255
            func row(_ cb: Double, _ cr: Double) -> SIMD4<Float> {
                SIMD4(Float(y), Float(cb * c), Float(cr * c), Float(-y * black - (cb + cr) * c * grey))
            }
            red = row(0, 2 * (1 - kr))
            green = row(-2 * kb * (1 - kb) / kg, -2 * kr * (1 - kr) / kg)
            blue = row(2 * (1 - kb), 0)
        }

        init(of image: CVPixelBuffer) {
            self.init(matrix: CVBufferCopyAttachment(image, kCVImageBufferYCbCrMatrixKey, nil) as? String,
                      fullRange: CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        }
    }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Params { float2 origin; float2 size; int filter; int axis; int clampOut; };
    struct Colour { float4 red; float4 green; float4 blue; };
    struct VOut { float4 position [[position]]; };

    constant bool planar [[function_constant(0)]];

    // One source pixel in RGB. The colour plane has a pixel for every 2 x 2, lying on the top left of them: where
    // VideoToolbox puts it when it decodes to BGRA on a Mac, though it writes "Left" on the frames (2026-12-27), so the picture is the one it was. Clamped
    // here, before any filter, as BGRA was.
    static float4 texel(texture2d<float, access::read> src, texture2d<float> chroma, constant Colour& to, uint2 at) {
        if (!planar) { return src.read(at); }
        constexpr sampler between(coord::pixel, address::clamp_to_edge, filter::linear);
        float4 c = float4(src.read(at).r, chroma.sample(between, float2(at) * 0.5 + 0.5).rg, 1.0);
        return float4(saturate(float3(dot(to.red, c), dot(to.green, c), dot(to.blue, c))), 1.0);
    }

    // A triangle that covers the viewport: the picture's rectangle.
    vertex VOut streamVertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VOut o;
        o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        return o;
    }

    static float reach(int f) { return f == 1 ? 1.0 : (f == 2 ? 2.0 : 3.0); }

    // Tent (bilinear), Catmull-Rom (bicubic), Lanczos-3: PictureSmoothing.kernel.
    static float weight(int f, float x) {
        x = fabs(x);
        if (f == 1) { return max(0.0, 1.0 - x); }
        if (f == 2) {
            if (x < 1.0) { return 1.5 * x * x * x - 2.5 * x * x + 1.0; }
            if (x < 2.0) { return -0.5 * x * x * x + 2.5 * x * x - 4.0 * x + 2.0; }
            return 0.0;
        }
        if (x >= 3.0) { return 0.0; }
        if (x < 1e-6) { return 1.0; }
        float px = M_PI_F * x;
        return 3.0 * sin(px) * sin(px / 3.0) / (px * px);
    }

    fragment float4 streamPass(VOut in [[stage_in]], texture2d<float, access::read> src [[texture(0)]],
                               texture2d<float> chroma [[texture(1)]], constant Params& p [[buffer(0)]],
                               constant Colour& to [[buffer(1)]]) {
        float2 local = in.position.xy - p.origin;            // this output pixel's centre: i + 0.5
        bool across = p.axis == 0;
        int m = across ? int(src.get_width()) : int(src.get_height());
        int otherLast = across ? int(src.get_height()) - 1 : int(src.get_width()) - 1;
        float scale = (across ? p.size.x : p.size.y) / float(m);
        float along = across ? local.x : local.y;
        int other = clamp(int(across ? local.y : local.x), 0, otherLast);
        float4 out;
        if (p.filter == 0) {
            int k = min(m - 1, int(along / scale));
            out = texel(src, chroma, to, across ? uint2(k, other) : uint2(other, k));
        } else {
            float c = along / scale - 0.5;
            float s = min(scale, 1.0);
            float r = reach(p.filter) / s;
            float4 acc = float4(0.0);
            float sum = 0.0;
            for (int k = int(floor(c - r)) + 1; float(k) <= c + r; k++) {
                float w = weight(p.filter, (float(k) - c) * s);
                int kk = clamp(k, 0, m - 1);
                acc += texel(src, chroma, to, across ? uint2(kk, other) : uint2(other, kk)) * w;
                sum += w;
            }
            int near = clamp(int(round(c)), 0, m - 1);
            out = sum == 0.0 ? texel(src, chroma, to, across ? uint2(near, other) : uint2(other, near)) : acc / sum;
        }
        return p.clampOut != 0 ? clamp(out, 0.0, 1.0) : out;
    }

    // Read, not sampled: the sampler blends in steps of 1/256 of a pixel, the two passes do not.
    fragment float4 streamOnly(VOut in [[stage_in]], texture2d<float, access::read> src [[texture(0)]],
                               texture2d<float> chroma [[texture(1)]], constant Params& p [[buffer(0)]],
                               constant Colour& to [[buffer(1)]]) {
        int2 last = int2(src.get_width(), src.get_height()) - 1;
        float2 at = (in.position.xy - p.origin) / (p.size / float2(last + 1));
        if (p.filter == 0) { return texel(src, chroma, to, uint2(clamp(int2(at), int2(0), last))); }
        float2 c = at - 0.5;
        float2 f = fract(c);
        int2 k = int2(floor(c));
        uint2 a = uint2(clamp(k, int2(0), last)), b = uint2(clamp(k + 1, int2(0), last));
        return mix(mix(texel(src, chroma, to, a), texel(src, chroma, to, uint2(b.x, a.y)), f.x),
                   mix(texel(src, chroma, to, uint2(a.x, b.y)), texel(src, chroma, to, b), f.x), f.y);
    }
    """
}
