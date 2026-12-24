// Event Horizon V2, a journey in one loop: a ring ship and an ocean world by the hole, a star torn apart, a skim across
// the disk, the plunge, the lattice inside, and out through a wormhole. Every pixel is a light ray bent by gravity. The hole feeds: a blue star falls in, is pulled into
// a stream, winds into the disk and lights the jets.
import Foundation
import Metal
import simd

typealias SceneType = HorizonScene

final class HorizonScene: Scene {
    static let cycle: Float = 156
    let g: Gfx
    private let ps: MTLRenderPipelineState, taa: MTLRenderPipelineState
    private var hist: [MTLTexture] = [], flip = 0, cut = true, lastS: Float = 0
    private let noise: MTLTexture, sky: MTLTexture
    private var f = FrameU(), stream = [F4](repeating: F4(), count: 20), flare: Float = 0
    var look: Look { Look(exposure: 1.0, bloom: 0.11 + 0.04 * flare, saturation: 1.22, vignette: 0.45, aberration: 0.0016, grain: 0.012) }
    var maxPixels: Int { g.weak ? 500_000 : 1_350_000 }

    init(_ g: Gfx) throws {
        self.g = g
        ps = try g.render("fsq_vs", "v2_fs"); taa = try g.render("fsq_vs", "taa_fs")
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

    func draw(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, t: Float, dt: Float) {
        let c = Self.cycle, s = t.truncatingRemainder(dividingBy: c), n = floor(t / c)
        let tau = s - 58                                   // closest approach 30 s into each cycle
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
        // ---- camera: one continuous flight. a = angle, d = distance from the hole, el = elevation
        // after the wormhole (s > 140) the clock is already the next loop's, so arrival flows straight into the opening
        let late = s > 140, u = late ? s - 156 : s, m = late ? n + 1 : n
        let skim = late ? 0 : smooth(88, 101, s), fall = late ? 0 : smooth(103, 121.5, s), turn = late ? 0 : smooth(106, 115, s)
        let wide = 21.5 + 4.0 * sin(u * 0.052 + 0.6) - 3.5 * flare * (late ? 0 : 1)
        let d = 1.004 + (mix(wide, 7.4, skim) - 1.004) * pow(1 - fall, 1.5), el = mix(0.16 + 0.12 * sin(u * 0.083 + 0.4), 0.105, skim) + 0.50 * smooth(0, 0.6, fall)
        let a = u * 0.045 + m * 1.3 + 0.35 * sin(u * 0.07) + 2.4 * skim * smooth(88, 122, u)
        let eye = F3(sin(a) * cos(el), sin(el), cos(a) * cos(el)) * d, side = F3(cos(a), 0, -sin(a)), inward = -simd_normalize(eye)
        let roll = 0.28 * sin(u * 0.041 + 0.5) * (1 - fall) + 0.35 * skim * (1 - fall)
        // skim: look along the orbit with the hole off the wing; plunge: swing round and watch the universe close to a coin
        let ahead = simd_normalize(side + inward * 0.95), aimWide = simd_normalize(side * 1.6 * sin(u * 0.06) + F3(0, 0.3, 0) - eye)
        var aim = simd_normalize(mix(aimWide, ahead, skim)); let w0 = turn * Float.pi * 0.72
        if turn > 0 { aim = simd_normalize(side * cos(w0 - 0.72) - inward * sin(w0 - 0.72) + F3(0, 0.12 * turn * (1 - fall), 0)) ; aim = simd_normalize(mix(aim, -inward + side * 0.10, smooth(0.6, 1, turn))) }
        f.t = t; f.dt = dt; f.res = F2(Float(out_.width), Float(out_.height))
        f.camera(eye: eye, look: eye + aim, up: simd_normalize(F3(0, 1, 0) + side * roll), fovY: mix(0.80, 1.15, max(skim, turn)), aspect: f.res.x / f.res.y)
        f.p0 = F4(flare, here * (1 - gone), shred, max(0, tau)); f.p1 = F4(g.weak ? 110 : 150, 0, 0, 0)
        let pa = u * 0.034 + m * 1.3 + 2.62                                                      // the ocean world, on its own slow orbit
        f.p3 = F4(sin(pa) * 14.5, 1.2, cos(pa) * 14.5, s < 90 || late ? 1.75 : 0)
        let sk = u                                                                               // the ship crosses the foreground as the loop opens
        let rel = f.fwd.xyz * (2.1 + 0.07 * max(sk, 0)) + simd_normalize(f.right.xyz) * (-1.25 + 0.062 * sk) + simd_normalize(f.up.xyz) * (-0.42 + 0.012 * sk)
        f.p4 = F4(eye + rel, sk < 42 ? 0.34 * (1 - smooth(36, 42, sk)) : 0)
        let inside: Float = s > 121.5 && s < 147.5 ? 1 : 0, flash = 0.14 * exp(-abs(s - 121.5) * 3.2)
        f.p5 = F4(inside, smooth(122, 140, s), s > 139.5 ? 0.02 + 3.2 * pow(smooth(139.5, 147.5, s), 2.2) : 0, flash)
        f.p6 = F4(side * (0.50 * skim * (1 - turn)), 0)
        if hist.first?.width != out_.width || hist.first?.height != out_.height { hist = [g.tex(out_.width, out_.height), g.tex(out_.width, out_.height), g.tex(out_.width, out_.height)]; cut = true }
        if s < lastS || (lastS < 121.5) != (s < 121.5) || (lastS < 147.5) != (s < 147.5) { cut = true }; lastS = s
        g.full(cmd, ps, hist[2]) { e in
            e.uni(f); e.setFragmentBytes(stream, length: MemoryLayout<F4>.stride * stream.count, index: 1)
            e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1)
        }
        let w = 1 - flip; g.full(cmd, taa, hist[w]) { e in e.uni(Float(cut ? 0 : 0.72)); e.setFragmentTexture(hist[2], index: 0); e.setFragmentTexture(hist[flip], index: 1) }; flip = w; cut = false
        if let b = cmd.makeBlitCommandEncoder() { b.copy(from: hist[w], to: out_); b.endEncoding() }
    }
}

private extension SIMD4 where Scalar == Float { var xyz: F3 { F3(x, y, z) } }
