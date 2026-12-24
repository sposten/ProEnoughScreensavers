// Event Horizon: every pixel is a light ray bent by gravity. The hole feeds: a blue star falls in, is pulled into
// a stream, winds into the disk and lights the jets.
import Foundation
import Metal
import simd

typealias SceneType = HorizonScene

final class HorizonScene: Scene {
    static let cycle: Float = 80
    let g: Gfx
    private let ps: MTLRenderPipelineState
    private let noise: MTLTexture, sky: MTLTexture
    private var f = FrameU(), stream = [F4](repeating: F4(), count: 20), flare: Float = 0
    var look: Look { Look(exposure: 1.0, bloom: 0.11 + 0.04 * flare, saturation: 1.22, vignette: 0.45, aberration: 0.0016, grain: 0.012) }
    var maxPixels: Int { g.weak ? 500_000 : 1_350_000 }

    init(_ g: Gfx) throws {
        self.g = g
        ps = try g.render("fsq_vs", "hole_fs")
        let d = MTLTextureDescriptor(); d.textureType = .type3D; d.pixelFormat = .rg16Float; d.width = 96; d.height = 96; d.depth = 96
        d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
        noise = g.device.makeTexture(descriptor: d)!
        sky = g.tex(g.weak ? 2048 : 4096, g.weak ? 1024 : 2048, .rgba16Float, [.shaderRead, .shaderWrite])
        let c = g.queue.makeCommandBuffer()!
        g.run(c, try g.compute("bake_noise"), MTLSize(width: 96, height: 96, depth: 96)) { $0.setTexture(noise, index: 0) }
        g.run(c, try g.compute("bake_sky"), MTLSize(width: sky.width, height: sky.height, depth: 1)) { $0.setTexture(sky, index: 0) }
        c.commit()
    }

    /// Parabolic fall: time from closest approach -> point in the orbit plane (Barker's equation).
    private func orbit(_ tau: Float) -> F3 {
        let q: Float = 4.6, w = tau * 0.155, b = 1.5 * w, a = cbrt(b + sqrt(b * b + 1)), D = a - 1 / a
        let nu = 2 * atan(D), r = q * (1 + D * D)
        return F3(cos(nu + 2.4) * r, 0.10 * r * sin(nu + 0.6), sin(nu + 2.4) * r)
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let c = Self.cycle, s = t.truncatingRemainder(dividingBy: c), n = floor(t / c)
        let tau = s - 30                                   // closest approach 30 s into each cycle
        let shred = smooth(-7, 9, tau), gone = smooth(17, 31, tau), here = smooth(-29, -24, tau)
        flare = smooth(0, 9, tau) * (1 - smooth(24, 44, tau))
        for i in 0..<stream.count {
            let u = Float(i) / Float(stream.count - 1) * 2 - 1                // -1 leading, +1 trailing
            let spread = shred * (1.0 + max(0, tau) * 0.42)
            var p = orbit(tau - u * spread * 4.2)
            // bound half of the debris loses energy and sinks into the disk
            let sink = max(0, tau - 3) * 0.05 * (0.5 + 0.5 * u); p *= max(0.35, 1 - sink); p.y *= 1 - smooth(4, 16, tau)
            stream[i] = F4(p, mix(0.62, 0.34, shred) * (1 - 0.45 * abs(u) * shred))
        }
        // camera: long slow orbit that skims the disk, then climbs
        let a = t * 0.045 + n * 1.3 + 0.35 * sin(t * 0.07), d: Float = 21.5 + 5.0 * sin(t * 0.052 + 0.6) - 3.5 * flare
        let el = 0.17 + 0.15 * sin(t * 0.083 + 0.4) + 0.12 * sin(t * 0.031)
        let eye = F3(sin(a) * cos(el), sin(el), cos(a) * cos(el)) * d, roll = 0.28 * sin(t * 0.041 + 0.5)
        let side = F3(cos(a), 0, -sin(a))
        f.t = t; f.dt = dt; f.res = F2(Float(out.width), Float(out.height))
        f.camera(eye: eye, look: side * 1.6 * sin(t * 0.06) + F3(0, 0.3, 0), up: simd_normalize(F3(0, 1, 0) + side * roll), fovY: 0.80, aspect: f.res.x / f.res.y)
        f.p0 = F4(flare, here * (1 - gone), shred, max(0, tau)); f.p1 = F4(g.weak ? 110 : 135, 0, 0, 0)
        g.full(cmd, ps, out) { e in
            e.uni(f); e.setFragmentBytes(stream, length: MemoryLayout<F4>.stride * stream.count, index: 1)
            e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1)
        }
    }
}
