// Fold City: one endless metropolis printed on a sheet that bends. The street you are flying down curls up over
// your head, rolls into a tube with skyline on every side, corkscrews, and lies flat again.
import Foundation
import Metal
import simd

typealias SceneType = CityScene

final class CityScene: Scene {
    static let NX = 80, NZ = 190, act: Float = 20
    let g: Gfx
    private let bld: MTLRenderPipelineState, ground: MTLRenderPipelineState, cars: MTLRenderPipelineState, hero: MTLRenderPipelineState, rain: MTLRenderPipelineState, beam: MTLRenderPipelineState, sky: MTLRenderPipelineState
    private let ds: MTLDepthStencilState, dsOff: MTLDepthStencilState, dsRead: MTLDepthStencilState
    private var ms: MTLTexture!, dp: MTLTexture!, size = (0, 0), f = FrameU(), z: Float = 0
    private var cur: [Float] = []
    var look = Look(exposure: 1.0, bloom: 0.20, saturation: 1.14, vignette: 0.45, aberration: 0.0018, grain: 0.012)
    var maxPixels: Int { g.weak ? 1_500_000 : 5_000_000 }

    init(_ g: Gfx) throws {
        self.g = g
        bld = try g.render("bld_vs", "bld_fs", depth: true, samples: 4); ground = try g.render("gnd_vs", "gnd_fs", depth: true, samples: 4)
        cars = try g.render("car_vs", "car_fs", depth: true, samples: 4, blend: .add); sky = try g.render("fsq_vs", "csky_fs", depth: true, samples: 4)
        hero = try g.render("hero_vs", "hero_fs", depth: true, samples: 4); rain = try g.render("rain_vs", "car_fs", depth: true, samples: 4, blend: .add); beam = try g.render("beam_vs", "car_fs", depth: true, samples: 4, blend: .add)
        func d(_ c: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let x = MTLDepthStencilDescriptor(); x.depthCompareFunction = c; x.isDepthWriteEnabled = w; return g.device.makeDepthStencilState(descriptor: x)! }
        ds = d(.greater, true); dsOff = d(.always, false); dsRead = d(.greater, false)
    }

    //   kz     kx    twist  camH  pitch speed wave bendAt hinge mirror rain dawn
    private let acts: [[Float]] = [
        [0.000, 0.00, 0.000, 0.85, 0.07, 2.2, 0.0, 6, 0.00, 0, 1, 0],      // rain at street level
        [0.000, 0.00, 0.000, 3.20, 0.30, 3.2, 0.0, 10, 0.62, 0, 0, 0],     // slabs of city hinge up and over
        [0.000, 0.00, 0.000, 6.60, 0.04, 4.2, 0.0, 6, 0.00, 1, 0, 0],      // a second city comes down from the sky
        [0.000, 1.00, 0.000, 11.0, -0.10, 6.0, 0.0, 6, 0.00, 0, 0, 0],     // closed tube
        [0.012, 1.00, 0.050, 11.6, 0.10, 7.0, 0.35, 4, 0.00, 0, 0, 0],     // corkscrew
        [0.000, 0.00, 0.000, 5.80, -0.10, 3.4, 0.0, 6, 0.00, 0, 0, 1],     // first light
        [0.000, 0.00, 0.000, 3.40, 0.26, 3.2, 0.0, 9, 0.60, 0, 0, 1],      // the morning city folds
        [0.040, 0.42, 0.010, 4.60, 0.16, 4.0, 0.0, 8, 0.00, 0, 0, 1],      // and curls
        [0.000, 0.55, 0.000, 6.20, -0.06, 4.2, 0.9, 6, 0.00, 0, 0, 0],     // night valley, towers pumping like a piano
        [0.034, 0.30, 0.018, 2.30, 0.24, 3.0, 0.0, 7, 0.00, 0, 1, 0],      // a leaning canyon in the rain
    ]

    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float) {
        let i = Int(t / Self.act), k = smooth(0, 7.5, t - Float(i) * Self.act), a = acts[i % acts.count], p = i == 0 ? a : acts[(i - 1) % acts.count]
        cur = zip(p, a).map { mix($0, $1, k) }
        z += cur[5] * dt; if z > 7000 { z -= 7000 }          // 7000 = whole number of blocks and traffic periods
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        if cur.isEmpty { return }
        if size != (out.width, out.height) { size = (out.width, out.height); ms = g.tex(size.0, size.1, .rgba16Float, .renderTarget, samples: 4); dp = g.depth(size.0, size.1, samples: 4) }
        f.t = t; f.dt = dt; f.res = F2(Float(size.0), Float(size.1))
        let sway = F3(0.10 * sin(t * 0.31), 0.10 * sin(t * 0.43), 0), eye = F3(0, cur[3], 0) + sway
        let yaw = 0.16 * sin(t * 0.17) + (cur[3] > 2 ? 0.14 * smooth(2, 4, cur[3]) * sin(t * 0.09 + 1) : 0), roll = 0.10 * sin(t * 0.13) + 0.5 * smooth(0.6, 1, cur[1]) * sin(t * 0.11), pitch = cur[4] + 0.05 * sin(t * 0.21)
        let dir = F3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
        f.camera(eye: eye, look: eye + dir, up: F3(sin(roll), cos(roll), 0), fovY: 1.12, aspect: f.res.x / f.res.y, near: 0.03)
        f.p0 = F4(cur[0], cur[1] * 2 * .pi / Float(Self.NX), cur[2], cur[7]); f.p1 = F4(z, cur[6], Float(Self.NX), Float(Self.NZ))
        f.p2 = F4(mix(cur[3], Float(Self.NX) / (2 * .pi), smooth(0.4, 1, cur[1])), 0.021, smooth(0.3, 0.9, cur[1]), 0)
        f.p3 = F4(cur[8], cur[9], cur[10], cur[11]); f.p4 = F4(mix(62, 14.5, smooth(0, 1, cur[9])), 0, 0, 0)
        let d = MTLRenderPassDescriptor(), c = d.colorAttachments[0]!
        c.texture = ms; c.resolveTexture = out; c.loadAction = .dontCare; c.storeAction = .multisampleResolve
        d.depthAttachment.texture = dp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
        e.uni(f)
        e.setRenderPipelineState(sky); e.setDepthStencilState(dsOff); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        let cells = Self.NX * Self.NZ
        e.setDepthStencilState(ds)
        for m in 0..<(cur[9] > 0.01 ? 2 : 1) {
            e.uni(Float(m), 1)
            e.setRenderPipelineState(bld); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 30, instanceCount: cells * 3)
            e.setRenderPipelineState(hero); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 28 * 18 * 6, instanceCount: 17 * 29)
            e.setRenderPipelineState(ground); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: cells)
        }
        e.setRenderPipelineState(cars); e.setDepthStencilState(dsRead); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: g.weak ? 2500 : 6000)
        e.setRenderPipelineState(beam); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 24)
        if cur[10] > 0.01 { e.setRenderPipelineState(rain); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 5000) }
        e.endEncoding()
    }
}
