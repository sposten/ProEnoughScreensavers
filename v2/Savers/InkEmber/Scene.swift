// Ink & Ember: a live fluid simulation (Navier-Stokes on a seamless sheet) carrying ink, molten gold and heat,
// then ray-marched as a glossy 3D landscape under moving studio lights.
import Foundation
import Metal
import simd

typealias SceneType = InkScene

struct Jet { var pos: F2; var vel: F2; var radius: Float; var push: Float; var pad = F2(); var dye: F4 }   // dye: ink, gold, heat, pearl

final class InkScene: Scene {
    static let act: Float = 17
    let g: Gfx
    private let W: Int, H: Int, DW: Int, DH: Int
    private var vel: [MTLTexture] = [], prs: [MTLTexture] = [], dye: [MTLTexture] = [], div: MTLTexture, crl: MTLTexture, tmp: MTLTexture, hgt: MTLTexture
    private var k: [String: MTLComputePipelineState] = [:]
    private let ps: MTLRenderPipelineState
    private var f = FrameU(), jets: [Jet] = [], first = true
    var look = Look(exposure: 1.0, bloom: 0.13, saturation: 1.08, vignette: 0.55, aberration: 0.0014, grain: 0.012)
    var maxPixels: Int { g.weak ? 900_000 : 3_600_000 }

    init(_ g: Gfx) throws {
        self.g = g
        (W, H, DW, DH) = g.weak ? (320, 192, 1280, 768) : (640, 384, 2560, 1536)
        vel = (0..<2).map { _ in g.tex(g.weak ? 320 : 640, g.weak ? 192 : 384, .rg16Float) }
        prs = (0..<2).map { _ in g.tex(g.weak ? 320 : 640, g.weak ? 192 : 384, .r32Float) }
        dye = (0..<2).map { _ in g.tex(g.weak ? 1280 : 2560, g.weak ? 768 : 1536, .rgba16Float) }
        div = g.tex(W, H, .rg16Float); crl = g.tex(W, H, .r16Float); tmp = g.tex(DW, DH, .rgba16Float)
        hgt = g.tex(DW, DH, .r16Float, [.shaderRead, .shaderWrite, .renderTarget], mips: true)
        for n in ["ink_init", "ink_advect_v", "ink_curl", "ink_force", "ink_div", "ink_jacobi", "ink_project", "ink_advect_d", "ink_correct_d", "ink_height"] { k[n] = try g.compute(n) }
        ps = try g.render("fsq_vs", "ink_fs")
    }

    private static let ink = F4(1, 0, 0, 0), gold = F4(0, 1, 0, 0), heat = F4(0, 0, 0.8, 0), pearl = F4(0, 0, 0, 1)
    /// The choreography: five acts, each a different way of stirring. Domain is 5:3, coordinates in units of its height.
    private func choreograph(_ t: Float) {
        jets.removeAll(keepingCapacity: true)
        let A = Float(5) / 3, act = Int(t / Self.act), s = t - Float(act) * Self.act, on = smooth(0, 1.5, s) * (1 - smooth(Self.act - 1.5, Self.act, s))
        let c = F2(A / 2, 0.5), seed = Float(act)
        func pol(_ a: Float, _ r: Float) -> F2 { F2(cos(a), sin(a)) * r }
        func jet(_ p: F2, _ v: F2, _ r: Float, _ d: F4, _ amt: Float, push: Float = 0) { jets.append(Jet(pos: p, vel: v * on, radius: r, push: push * on, dye: d * amt * on)) }
        let cols = [Self.gold, Self.ink, Self.heat, Self.pearl]
        switch act % 5 {
        case 0: // two comets chasing each other round a lemniscate
            for i in 0..<2 {
                let a = s * 0.85 + Float(i) * .pi, p = c + F2(sin(a) * 0.62, sin(2 * a) * 0.27), v = F2(cos(a) * 0.62, cos(2 * a) * 0.54) * 0.85
                jet(p, v * 2.6, 0.030, i == 0 ? Self.gold : Self.ink, 9); jet(p - v * 0.06, v * 1.2, 0.017, i == 0 ? Self.heat : Self.pearl, 8)
            }
        case 1: // a flower: six jets from the centre, slowly turning, breathing
            for i in 0..<6 {
                let a = Float(i) / 6 * 2 * .pi + s * 0.24, b = 0.55 + 0.45 * sin(s * 2.1)
                jet(c + pol(a, 0.09), pol(a + 0.5 * sin(s * 0.7), 1.5 * b), 0.022, cols[i % 3 == 2 ? 2 : i % 2], 7 * b)
            }
        case 2: // detonations
            let beat: Float = 1.7, n = floor(s / beat), u = s - n * beat
            let p = F2(A * (0.2 + 0.6 * hash1(n * 3.1 + seed)), 0.22 + 0.56 * hash1(n * 5.7 + seed)), e = exp(-u * 7)
            jet(p, F2(0, 0), 0.055, cols[Int(n) % 2 == 0 ? 2 : 1], 16 * e, push: 34 * e); jet(p, F2(0, 0), 0.10, cols[(Int(n) + 1) % 4], 5 * e, push: 8 * e)
            let q = c + pol(-s * 0.5, 0.36); jet(q, pol(-s * 0.5 - .pi / 2, 0.8), 0.03, Self.ink, 4)
        case 3: // curtains: opposing rivers shearing into vortex streets
            for i in 0..<4 {
                let y = (Float(i) + 0.5) / 4 + 0.025 * sin(s * 1.3 + Float(i) * 2), d: Float = i % 2 == 0 ? 1 : -1
                for j in 0..<2 { let x = (s * 0.11 * d + Float(j) * 0.5 + Float(i) * 0.13); jet(F2((x - floor(x)) * A, y), F2(d * 1.15, 0.45 * sin(s * 2.6 + Float(i * 3 + j))), 0.027, cols[(i + j) % 4], 5) }
            }
        default: // the great wheel: one vast vortex winding everything into a spiral, reversing halfway
            let dir: Float = s < Self.act * 0.55 ? 1 : -1
            for i in 0..<5 { let r = 0.10 + 0.075 * Float(i), a = dir * s * (1.3 - 0.17 * Float(i)) + Float(i) * 2.4; jet(c + pol(a, r), pol(a + dir * .pi / 2, 1.35), 0.026, cols[(i + act) % 4], 4.5) }
        }
    }

    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float) {
        choreograph(t)
        f.t = t; f.dt = dt; f.p0 = F4(Float(jets.count), Float(W), Float(H), 0); f.p1 = F4(Float(DW), Float(DH), 0, 0)
        let V = MTLSize(width: W, height: H, depth: 1), D = MTLSize(width: DW, height: DH, depth: 1)
        func go(_ n: String, _ s: MTLSize, _ tx: [MTLTexture]) { g.run(cmd, k[n]!, s) { e in e.uni(f, 0); e.setBytes(jets, length: MemoryLayout<Jet>.stride * jets.count, index: 1); for (i, x) in tx.enumerated() { e.setTexture(x, index: i) } } }
        if first { first = false; go("ink_init", D, [dye[0], vel[0], prs[0]]) }
        go("ink_advect_v", V, [vel[0], vel[1]]); vel.swapAt(0, 1)
        go("ink_curl", V, [vel[0], crl])
        go("ink_force", V, [vel[0], crl, vel[1]]); vel.swapAt(0, 1)
        go("ink_div", V, [vel[0], div])
        for _ in 0..<(g.weak ? 16 : 34) { go("ink_jacobi", V, [prs[0], div, prs[1]]); prs.swapAt(0, 1) }
        go("ink_project", V, [vel[0], prs[0], vel[1]]); vel.swapAt(0, 1)
        go("ink_advect_d", D, [dye[0], vel[0], tmp])
        go("ink_correct_d", D, [dye[0], tmp, vel[0], dye[1]]); dye.swapAt(0, 1)
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        g.run(cmd, k["ink_height"]!, MTLSize(width: DW, height: DH, depth: 1)) { e in e.uni(f); e.setTexture(dye[0], index: 0); e.setTexture(hgt, index: 1) }
        if let b = cmd.makeBlitCommandEncoder() { b.generateMipmaps(for: hgt); b.endEncoding() }
        // camera glides over the sheet (x, z plane, y up), leaning and circling
        let A = Float(5) / 3, a = t * 0.05, h = 0.62 + 0.20 * sin(t * 0.093 + 1.2)
        let look = F3(A / 2 + 0.16 * sin(t * 0.071), 0, 0.5 + 0.10 * sin(t * 0.053 + 2))
        let back = 0.42 + 0.20 * sin(t * 0.067)
        f.res = F2(Float(out.width), Float(out.height))
        f.camera(eye: look + F3(sin(a) * back, h, cos(a) * back), look: look, fovY: 0.80, aspect: f.res.x / f.res.y, near: 0.01)
        f.p2 = F4(cos(t * 0.21), sin(t * 0.21), 0, 0)
        g.full(cmd, ps, out) { e in e.uni(f); e.setFragmentTexture(dye[0], index: 0); e.setFragmentTexture(hgt, index: 1); e.setFragmentTexture(vel[0], index: 2) }
    }
}
