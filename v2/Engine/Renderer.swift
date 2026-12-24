// Runs a scene, then bloom pyramid -> grade -> output (PQ / BT.2020 for HDR10, sRGB otherwise).
import Foundation
import Metal

struct PostU { var outRes: F2; var srcRes: F2; var hdr: Int32; var peak, exposure, bloom, sat, vig, ca, grain, t, fade: Float; var p0: Float = 0, p1: Float = 0 }

final class Renderer {
    let g: Gfx, scene: Scene
    var peakNits: Float = 1600
    private let down: MTLRenderPipelineState, up: MTLRenderPipelineState
    private var grade: [MTLPixelFormat: MTLRenderPipelineState] = [:]
    private var hdrTex: MTLTexture!, pyr: [MTLTexture] = []
    private let inflight = DispatchSemaphore(value: 3)

    init(device: MTLDevice, resources: URL) throws {
        g = try Gfx(device: device, resources: resources)
        down = try g.render("fsq_vs", "bloom_down")
        up = try g.render("fsq_vs", "bloom_up", blend: .add)
        for f in [MTLPixelFormat.rgba16Float, .bgra8Unorm] { grade[f] = try g.render("fsq_vs", "grade_fs", f) }
        scene = try SceneType(g)
    }

    private func ensure(_ w: Int, _ h: Int) {
        if hdrTex?.width == w && hdrTex?.height == h { return }
        hdrTex = g.tex(w, h); pyr = []
        var bw = w / 2, bh = h / 2
        while pyr.count < 7 && min(bw, bh) >= 6 { pyr.append(g.tex(bw, bh)); bw /= 2; bh /= 2 }
    }

    func step(_ cmd: MTLCommandBuffer, t: Double, dt: Double) { scene.step(cmd, t: Float(t), dt: Float(dt)) }

    func draw(_ cmd: MTLCommandBuffer, target: MTLTexture, t: Double, dt: Double, scale: Float, hdr: Bool) {
        inflight.wait()
        cmd.addCompletedHandler { [inflight] _ in inflight.signal() }
        let px = Float(target.width * target.height)
        let s = min(1, (Float(scene.maxPixels) / px).squareRoot()) * scale
        ensure(max(16, Int(Float(target.width) * s)), max(16, Int(Float(target.height) * s)))
        scene.draw(cmd, hdrTex, t: Float(t), dt: Float(dt))
        var src: MTLTexture = hdrTex
        for (i, b) in pyr.enumerated() {
            g.full(cmd, down, b) { e in e.setFragmentTexture(src, index: 0); e.uni(Float(i == 0 ? 1 : 0)) }
            src = b
        }
        for i in stride(from: pyr.count - 1, to: 0, by: -1) {
            g.full(cmd, up, pyr[i - 1], load: .load) { e in e.setFragmentTexture(pyr[i], index: 0); e.uni(Float(0.85)) }
        }
        let k = scene.look
        guard let gp = grade[target.pixelFormat] else { return }
        g.full(cmd, gp, target) { e in
            e.uni(PostU(outRes: F2(Float(target.width), Float(target.height)), srcRes: F2(Float(hdrTex.width), Float(hdrTex.height)), hdr: hdr ? 1 : 0,
                        peak: peakNits, exposure: k.exposure, bloom: k.bloom, sat: k.saturation, vig: k.vignette, ca: k.aberration, grain: k.grain,
                        t: Float(t), fade: smooth(0, 1.5, Float(t)), p0: k.comic))
            e.setFragmentTexture(hdrTex, index: 0)
            e.setFragmentTexture(pyr.first ?? hdrTex, index: 1)
        }
    }
}
