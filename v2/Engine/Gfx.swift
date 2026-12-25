// Small Metal helper layer shared by every 2.0 saver.
import Foundation
import Metal
import simd

typealias F2 = SIMD2<Float>; typealias F3 = SIMD3<Float>; typealias F4 = SIMD4<Float>; typealias M44 = simd_float4x4

enum SaverError: Error, CustomStringConvertible {
    case msg(String)
    var description: String { if case .msg(let s) = self { return s }; return "" }
}

/// Per-frame constants. Must match `struct Frame` in common.metal.
struct FrameU {
    var vp = matrix_identity_float4x4, ivp = matrix_identity_float4x4
    var eye = F4(0, 0, 0, 1), right = F4(1, 0, 0, 0), up = F4(0, 1, 0, 0), fwd = F4(0, 0, -1, 0)   // right/up scaled by tan(fov/2)
    var res = F2(1, 1); var t: Float = 0, dt: Float = 0
    var aspect: Float = 1, seed: Float = 0, frame: Float = 0, pad: Float = 0
    var p0 = F4(), p1 = F4(), p2 = F4(), p3 = F4(), p4 = F4(), p5 = F4(), p6 = F4(), p7 = F4()

    mutating func camera(eye e: F3, look: F3, up u: F3 = F3(0, 1, 0), fovY: Float, aspect a: Float, near: Float = 0.05) {
        let f = simd_normalize(look - e), r = simd_normalize(simd_cross(f, u)), v = simd_cross(r, f)
        let k = tan(fovY / 2)
        let view = M44(rows: [F4(r, -dot(r, e)), F4(v, -dot(v, e)), F4(-f, dot(f, e)), F4(0, 0, 0, 1)])
        // infinite far plane, reversed depth: near = 1, far = 0
        let proj = M44(rows: [F4(1 / (k * a), 0, 0, 0), F4(0, 1 / k, 0, 0), F4(0, 0, 0, near), F4(0, 0, -1, 0)])
        vp = proj * view; ivp = vp.inverse
        eye = F4(e, 1); right = F4(r * k * a, 0); up = F4(v * k, 0); fwd = F4(f, 0); aspect = a
    }
}

@inline(__always) func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let k = min(max((x - a) / (b - a), 0), 1); return k * k * (3 - 2 * k) }
@inline(__always) func mix(_ a: Float, _ b: Float, _ k: Float) -> Float { a + (b - a) * k }
@inline(__always) func mix(_ a: F3, _ b: F3, _ k: Float) -> F3 { a + (b - a) * k }
@inline(__always) func hash1(_ n: Float) -> Float { let s = sin(n * 127.1 + 11.7) * 43758.5453; return s - floor(s) }

final class Gfx {
    let device: MTLDevice, queue: MTLCommandQueue, lib: MTLLibrary, resources: URL
    let weak: Bool   // integrated / older GPUs get smaller simulations

    init(device: MTLDevice, resources: URL) throws {
        self.device = device; self.resources = resources
        guard let q = device.makeCommandQueue() else { throw SaverError.msg("no Metal command queue") }
        queue = q
        weak = !device.supportsFamily(.apple7)
        let names = SceneType.usesWorld ? ["common.metal", "world.metal", "scene.metal"] : SceneType.usesKit ? ["common.metal", "stage.metal", "kit.metal", "scene.metal"] : SceneType.usesStage ? ["common.metal", "stage.metal", "scene.metal"] : ["common.metal", "scene.metal"]
        let src = (SceneType.usesKit ? "#define KIT 1\n" : "") + (try names.map { try String(contentsOf: resources.appendingPathComponent($0), encoding: .utf8) }.joined(separator: "\n"))
        lib = try device.makeLibrary(source: src, options: nil)
    }

    func function(_ n: String) throws -> MTLFunction {
        guard let f = lib.makeFunction(name: n) else { throw SaverError.msg("missing shader " + n) }
        return f
    }
    func compute(_ n: String) throws -> MTLComputePipelineState { try device.makeComputePipelineState(function: function(n)) }

    enum Blend { case none, add }
    func render(_ vs: String, _ fs: String, _ f: MTLPixelFormat = .rgba16Float, depth: Bool = false, samples: Int = 1, blend: Blend = .none) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = try function(vs); d.fragmentFunction = try function(fs)
        let c = d.colorAttachments[0]!
        c.pixelFormat = f
        if blend == .add { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one }
        if depth { d.depthAttachmentPixelFormat = .depth32Float }
        d.rasterSampleCount = samples
        return try device.makeRenderPipelineState(descriptor: d)
    }

    func tex(_ w: Int, _ h: Int, _ f: MTLPixelFormat = .rgba16Float, _ usage: MTLTextureUsage = [.renderTarget, .shaderRead, .shaderWrite], samples: Int = 1, mips: Bool = false) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: mips)
        d.usage = usage; d.storageMode = .private
        if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples; if device.supportsFamily(.apple4) { d.storageMode = .memoryless } }
        return device.makeTexture(descriptor: d)!
    }
    func depth(_ w: Int, _ h: Int, samples: Int = 1) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = device.supportsFamily(.apple4) ? .memoryless : .private
        if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
        return device.makeTexture(descriptor: d)!
    }

    /// One compute dispatch over `size` threads.
    func run(_ cmd: MTLCommandBuffer, _ p: MTLComputePipelineState, _ size: MTLSize, _ bind: (MTLComputeCommandEncoder) -> Void) {
        guard let e = cmd.makeComputeCommandEncoder() else { return }
        e.setComputePipelineState(p); bind(e)
        let w = p.threadExecutionWidth, h = size.height == 1 ? 1 : p.maxTotalThreadsPerThreadgroup / w
        // whole threadgroups: non-uniform dispatch isn't available on every Intel GPU, kernels bounds-check instead
        e.dispatchThreadgroups(MTLSize(width: (size.width + w - 1) / w, height: (size.height + h - 1) / h, depth: size.depth), threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        e.endEncoding()
    }
    func pass(_ cmd: MTLCommandBuffer, _ target: MTLTexture, load: MTLLoadAction = .dontCare, _ body: (MTLRenderCommandEncoder) -> Void) {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = target; d.colorAttachments[0].loadAction = load; d.colorAttachments[0].storeAction = .store
        d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
        body(e); e.endEncoding()
    }
    /// Full-screen triangle with `ps`.
    func full(_ cmd: MTLCommandBuffer, _ ps: MTLRenderPipelineState, _ target: MTLTexture, load: MTLLoadAction = .dontCare, _ bind: (MTLRenderCommandEncoder) -> Void) {
        pass(cmd, target, load: load) { e in e.setRenderPipelineState(ps); bind(e); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
    }
}

extension MTLRenderCommandEncoder {
    func uni<T>(_ v: T, _ i: Int = 0) { var x = v; setVertexBytes(&x, length: MemoryLayout<T>.stride, index: i); setFragmentBytes(&x, length: MemoryLayout<T>.stride, index: i) }
}
extension MTLComputeCommandEncoder {
    func uni<T>(_ v: T, _ i: Int = 0) { var x = v; setBytes(&x, length: MemoryLayout<T>.stride, index: i) }
}

/// Grading knobs a scene can animate.
struct Look { var exposure: Float = 1, bloom: Float = 0.12, saturation: Float = 1.05, vignette: Float = 0.35, aberration: Float = 0.0015, grain: Float = 0.012, comic: Float = 0 }

/// A saver scene. `step` advances simulations, `draw` renders linear HDR (1.0 = diffuse white) into `out`.
protocol Scene: AnyObject {
    init(_ g: Gfx) throws
    static var usesStage: Bool { get }   // also compile stage.metal (meshes, shadows, reflections)
    static var usesWorld: Bool { get }   // world.metal instead: rigged models, physically based light (World.swift)
    static var usesKit: Bool { get }     // ...and kit.metal (shared materials, creatures, people)
    var look: Look { get }
    var maxPixels: Int { get }        // render budget; anything above is upscaled
    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float)
    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float)
}
extension Scene {
    static var usesStage: Bool { false }
    static var usesWorld: Bool { false }
    static var usesKit: Bool { false }
    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float) {}
}
