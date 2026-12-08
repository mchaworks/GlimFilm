import MetalKit
import CoreVideo
import QuartzCore

struct FilmParams {
    var exposure: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    var warmth: Float = 0
    var tint: Float = 0
    var fade: Float = 0
    var grain: Float = 0
    var vignette: Float = 0
    var halation: Float = 0
    var chroma: Float = 0
    var mono: Float = 0
    var time: Float = 0
    var curve: Float = 0
    var soft: Float = 0
    var leak: Float = 0
    var dust: Float = 0
    var digi: Float = 0
    var flash: Float = 0
    var crop: Float = 1
    var orient: Float = 0
    var seed: Float = 0.3
    var vibrance: Float = 0
    var highlights: Float = 0
    var shadows: Float = 0
    var blacks: Float = 0
    var bloom: Float = 0
    var grainSize: Float = 1
    var grainColor: Float = 0
    var outSize = SIMD2<Float>(0, 0)
    var inSize = SIMD2<Float>(0, 0)
    var shadowTone = SIMD4<Float>(0, 0, 0, 0)
    var lightTone = SIMD4<Float>(0, 0, 0, 0)
    var hueSat0 = SIMD4<Float>(0, 0, 0, 0)
    var hueSat1 = SIMD4<Float>(0, 0, 0, 0)
    var hueShift0 = SIMD4<Float>(0, 0, 0, 0)
    var hueShift1 = SIMD4<Float>(0, 0, 0, 0)
}

final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private var cache: CVMetalTextureCache?
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    var params = FilmParams()
    var flashOn = false   // efek flash di preview cuma kalau tombol flash nyala

    init?(device dev: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let d = dev,
              let q = d.makeCommandQueue(),
              let lib = d.makeDefaultLibrary(),
              let fn = lib.makeFunction(name: "film"),
              let p = try? d.makeComputePipelineState(function: fn)
        else { return nil }
        device = d
        queue = q
        pipeline = p
        super.init()
        CVMetalTextureCacheCreate(nil, nil, d, nil, &cache)
    }

    func push(_ pb: CVPixelBuffer) {
        lock.lock(); latest = pb; lock.unlock()
    }

    private func texture(from pb: CVPixelBuffer) -> (MTLTexture, CVMetalTexture)? {
        guard let cache = cache else { return nil }
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        var cvTex: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, w, h, 0, &cvTex)
        guard let ct = cvTex, let t = CVMetalTextureGetTexture(ct) else { return nil }
        return (t, ct)
    }

    private func encode(_ cb: MTLCommandBuffer, input: MTLTexture, output: MTLTexture, params: FilmParams) {
        var p = params
        p.inSize = SIMD2(Float(input.width), Float(input.height))
        p.outSize = SIMD2(Float(output.width), Float(output.height))
        guard let enc = cb.makeComputeCommandEncoder() else { return }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(input, index: 0)
        enc.setTexture(output, index: 1)
        enc.setBytes(&p, length: MemoryLayout<FilmParams>.stride, index: 0)
        let tw = pipeline.threadExecutionWidth
        let th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let groups = MTLSize(width: (output.width + tw - 1) / tw,
                             height: (output.height + th - 1) / th,
                             depth: 1)
        enc.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        enc.endEncoding()
    }

    // preview real-time
    func draw(in view: MTKView) {
        lock.lock(); let pb = latest; lock.unlock()
        guard let buf = pb,
              let r = texture(from: buf),
              let drawable = view.currentDrawable,
              let cb = queue.makeCommandBuffer()
        else { return }
        var p = params          // preview live: efek preset yang sama
        p.orient = 0
        p.crop = 1
        if !flashOn { p.flash = 0 }
        // grain "berkedip" ~10 fps biar kerasa film, nggak noisy
        p.time = Float(((CACurrentMediaTime() * 10).rounded(.down) / 10).truncatingRemainder(dividingBy: 100))
        encode(cb, input: r.0, output: drawable.texture, params: p)
        let keep = r.1
        cb.addCompletedHandler { _ in _ = keep }
        cb.present(drawable)
        cb.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    // foto full-res
    func renderStill(_ pb: CVPixelBuffer, params: FilmParams, square: Bool) -> CGImage? {
        guard let r = texture(from: pb), let cb = queue.makeCommandBuffer() else { return nil }
        // buffer foto landscape: lebar = sisi panjang
        let full = square ? r.0.height : min(r.0.height, r.0.width * 2 / 3)
        let h = Int(Float(full) * params.crop)
        let w = square ? h : Int(Float(r.0.width) * params.crop)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .shared
        guard let out = device.makeTexture(descriptor: desc) else { return nil }
        var p = params
        p.time = Float.random(in: 0...100)
        p.seed = Float.random(in: 0...1)
        encode(cb, input: r.0, output: out, params: p)
        cb.commit()
        cb.waitUntilCompleted()
        _ = r.1

        let bpr = w * 4
        var bytes = [UInt8](repeating: 0, count: bpr * h)
        out.getBytes(&bytes, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr,
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
