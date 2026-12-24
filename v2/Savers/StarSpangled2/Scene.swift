// Star Spangled V2: the Fourth of July on the harbour. Old Glory at sunset, Liberty's torch, then the biggest fireworks show on the water.
import Foundation
import Metal
import simd

typealias SceneType = FourthScene

final class FourthScene: Scene {
    static let usesStage = true
    struct Shell { var p: F4, c1: F4, c2: F4 }                       // centre + burst time, colour + type, second colour + seed
    let g: Gfx, st: Stage; static let cycle: Float = 150, perShell = 800, maxShells = 46
    private var eagle: Group!, ships: Group!, boats: Group!, sparkP: MTLRenderPipelineState, sparkM: MTLRenderPipelineState, sb: [MTLBuffer] = [], turn = 0, boatAt: [(Float, Float, Float)] = [], winLamps: [F3] = []
    var look: Look { Look(exposure: 1.12, bloom: 0.14, saturation: 1.14, vignette: 0.42, aberration: 0.0010, grain: 0.012) }
    var maxPixels: Int { g.weak ? 1_000_000 : 3_000_000 }
    static let libertyScale: Float = 19, torch = F3(5.2, 64.0, -3.85), flagAt = F3(-26, 40, -40), flagDir = simd_normalize(F3(-0.95, 0, 0.30))

    /// seconds + 12, then x, y, z. The last rows only close the loop, out of sight.
    static let route: [[Float]] = [[0, 262, 58, -300], [4, 240, 46, -265], [9, 194, 30, -219], [12, 163, 16, -184], [16, 134, 13, -164], [20, 95, 15, -146], [24, 60, 19, -126], [28, 41, 27, -110], [32, 46, 44, -98], [37, 95, 66, -110], [44, 210, 92, -170], [60, 420, 120, -330], [90, 420, 120, -500], [120, 262, 58, -300]]
    static func land(_ x: Float, _ z: Float) -> Float { let r = simd_length(F2(x, z)), a = atan2(z, x); return r > 330 ? 1.0 + 26 * smooth(340, 620, r) * fb2(x * 0.006, z * 0.006, 4) : -3 + 5.4 * smooth(66 + 6 * sin(a * 3), 56 + 6 * sin(a * 3), r) }
    init(_ g: Gfx) throws {
        self.g = g; st = try Stage(g); st.useMirror = true; st.mirrorFX = true; sparkP = try st.pipe("shell_vs", "bolt_fs", add: true); sparkM = try st.pipe("shell_vs", "bolt_fs", add: true, samples: 1)
        for _ in 0..<3 { sb.append(g.device.makeBuffer(length: MemoryLayout<Shell>.stride * Self.maxShells, options: .storageModeShared)!) }
        var r = Rng(17); var m = Mesh()
        m.paint(1, 1, 1, 2); m.quad(F3(-3000, 0, 3000), F3(3000, 0, 3000), F3(3000, 0, -3000), F3(-3000, 0, -3000)); st.add(m, shadow: false, mirror: false)
        m = Mesh(); m.paint(0.10, 0.17, 0.05, 1); m.field(-80, 80, -80, 80, 80, 80) { Self.land($0, $1) }; st.add(m); m = Mesh(); m.paint(0.045, 0.06, 0.05, 1); for i in 0..<120 { for j in 0..<8 { func P(_ i: Int, _ j: Int) -> F3 { let a = Float(i) / 120 * 6.2832, q = 335 + Float(j) * 40; let x = cos(a) * q, z = sin(a) * q; return F3(x, j == 0 ? -1 : Self.land(x, z), z) }; m.quad(P(i, j), P(i, j + 1), P(i + 1, j + 1), P(i + 1, j)) } }; st.add(m, shadow: false)
        // star fort, pedestal
        m = Mesh(); let star: [F2] = (0..<22).map { let a = Float($0) / 22 * 6.2832, q: Float = $0 % 2 == 0 ? 27 : 20; return F2(cos(a) * q, sin(a) * q) }; m.paint(0.40, 0.36, 0.30, 8); m.with(T(0, 4.6, 0) * RX(.pi / 2)) { m.cutout(star, 5.6) }; m.paint(0.10, 0.17, 0.05, 1); m.with(T(0, 7.42, 0) * RX(.pi / 2)) { m.cutout(star.map { $0 * 0.94 }, 0.1) }
        m.paint(0.46, 0.41, 0.33, 8); func block(_ w0: Float, _ w1: Float, _ y0: Float, _ y1: Float) { let k: Float = 1.41421; m.with(RY(.pi / 4)) { m.lathe([F2(w0 / 2 * k, y0), F2(w1 / 2 * k, y1)], 4, flat: true); m.lathe([F2(w1 / 2 * k, y1), F2(0, y1)], 4, flat: true) } }
        block(20, 19, 7, 11); block(15.5, 14.5, 11, 13); block(13, 11.4, 13, 24); block(13.2, 13.4, 24, 25.4); block(11, 10.4, 25.4, 29); block(12, 12, 29, 30); m.paint(4.2, 2.5, 1.0, 6); for s in 0..<4 { m.with(RY(Float(s) * .pi / 2)) { for x in [Float(-3), 0, 3] { m.box(F3(1.3, 4.2, 0.1), at: F3(x, 19.5, -6.12)) } } }; m.paint(0.46, 0.41, 0.33, 8); for s in 0..<4 { m.with(RY(Float(s) * .pi / 2)) { for x in [Float(-4.6), -1.5, 1.5, 4.6] { m.box(F3(0.7, 9.5, 0.7), at: F3(x, 18.6, -6.2)) } } }; st.add(m)
        // Liberty: a sculpted model (Assets/source/liberty.glb, Meshy), 36 m from her sandals to the tip of the flame
        let vg = F3(0.20, 0.43, 0.36); func liberty(_ file: String) throws -> Mesh { let m = Mesh(); m.x = T(0, 30, 0) * S(Self.libertyScale) * T(0, 0.9525, 0); try m.load(g.resources.appendingPathComponent(file)) { h in if h > 0.927 { m.paint(9.5, 5.0, 1.25, 6) } else { m.paint(vg.x, vg.y, vg.z, 3) } }; m.x = matrix_identity_float4x4; return m }
        let lib = st.add(try liberty("liberty.bin")); lib.low = st.add(try liberty("liberty_far.bin"), []); lib.lowAt = 130
        // Old Glory on a great pole
        m = Mesh(); let fp = Self.flagAt; m.paint(0.70, 0.70, 0.72, 1); m.rod(F3(fp.x, 0, fp.z), F3(fp.x, 50.5, fp.z), 0.42, 0.24, 12); m.paint(0.90, 0.58, 0.16, 10); m.ball(0.75, at: F3(fp.x, 51.1, fp.z), 16); st.add(m)
        m = Mesh(); let NX = 90, NY = 40; for i in 0..<NX { for j in 0..<NY { func P(_ i: Int, _ j: Int) { let u = Float(i) / Float(NX), v = Float(j) / Float(NY); m.paint(u, v, 0, 5, ex: u); m.add(F3(u * 26, v * 13.7, 0), F3(0, 0, 1)) }; P(i, j); P(i + 1, j); P(i + 1, j + 1); P(i, j); P(i + 1, j + 1); P(i, j + 1) } }; let fd = Self.flagDir; st.add(m, [Inst(T(fp.x, 35.8, fp.z) * RY(-atan2(fd.z, fd.x)))])
        // the city
        m = Mesh(); m.paint(0.10, 0.11, 0.14, 4); m.box(F3(1, 1, 1), at: F3(0, 0.5, 0)); var bi: [Inst] = []; for i in 0..<300 { let a = 1.57 + (r.f() + r.f() - 1) * 1.35, q = r.f(352, 540), k = exp(-pow((a - 1.45) * 2.3, 2)), h = (14 + 26 * r.f() + 105 * k * pow(r.f(), 2.2)) * (i < 300 ? 1 : 0.7), w = r.f(11, 26); bi.append(Inst(T(cos(a) * q, 0, sin(a) * q) * S(w, h, r.f(11, 26)), F4(r.f(), h, 0, 0))); if h > 78 { bi.append(Inst(T(cos(a) * q, h, sin(a) * q) * S(w * 0.6, h * 0.16, w * 0.6), F4(r.f(), h, 0, 0))); bi.append(Inst(T(cos(a) * q, h * 1.16, sin(a) * q) * S(1.2, h * 0.22, 1.2), F4(-1, h, 0, 0))) } }; st.add(m, bi)
        // suspension bridge
        m = Mesh(); let bz: Float = -300; for sx in [Float(-1), 1] { let x = sx * 105; for z in [Float(-7), 7] { m.paint(0.26, 0.28, 0.34, 1); m.box(F3(5, 92, 4), at: F3(x, 46, z)) }; for y in [Float(30), 62, 90] { m.box(F3(4.4, 4, 18), at: F3(x, y, 0)) } }; m.box(F3(680, 2.4, 17), at: F3(0, 26, 0)); func cab(_ x: Float) -> Float { abs(x) < 105 ? 31 + 57 * pow(x / 105, 2) : 88 - 60 * min(1, (abs(x) - 105) / 150) }
        for z in [Float(-7), 7] { for i in 0..<102 { let x = -255 + Float(i) * 5; m.rod(F3(x, cab(x), z), F3(x + 5, cab(x + 5), z), 0.55, nil, 5); m.box(F3(0.22, max(0.1, cab(x) - 26), 0.22), at: F3(x, (cab(x) + 26) / 2, z)); if i % 2 == 0 { m.paint(5.5, 4.0, 2.4, 6); m.ball(0.75, at: F3(x, cab(x) + 0.8, z), 6); m.paint(0.26, 0.28, 0.34, 1) } } }; m.paint(5, 2.9, 1.1, 6); for i in 0..<56 { m.box(F3(0.9, 0.5, 0.5), at: F3(-330 + Float(i) * 12, 31, -8.5)) }; st.add(m, [Inst(T(-60, 0, bz) * RY(0.22))])
        // tall ships
        m = Mesh(); m.paint(0.13, 0.085, 0.06, 1); for i in 0..<16 { let a = Float(i) / 16, b = Float(i + 1) / 16; func sec(_ t: Float) -> [F3] { let z = 17 - 34 * t, w = 4.3 * pow(sin(min(1, t * 0.80 + 0.20) * .pi), 0.55) * (t > 0.92 ? 0.5 : 1), y = 3.2 + 2.6 * pow(abs(t - 0.45) * 2, 2); return [F3(-w, y, z), F3(-w * 0.8, 0.8, z), F3(0, -1.2, z), F3(w * 0.8, 0.8, z), F3(w, y, z)] }; let A = sec(a), B = sec(b); for k in 0..<4 { m.quad(A[k], A[k + 1], B[k + 1], B[k]) }; m.quad(A[4], A[0], B[0], B[4]) }
        m.paint(5, 2.9, 1.1, 6); for i in 0..<9 { for s in [Float(-1), 1] { m.box(F3(0.1, 0.5, 0.7), at: F3(s * 4.12, 3.1, 11 - Float(i) * 2.7)) } }; for (z, h) in [(Float(9), Float(24)), (0, 28), (-9, 23)] { m.paint(0.22, 0.14, 0.09, 1); m.rod(F3(0, 2, z), F3(0, h + 3, z), 0.35, 0.16, 7); for k in 0..<4 { let y0 = 6 + Float(k) * (h - 5) / 4, y1 = y0 + (h - 5) / 4 * 0.90, w0 = 8.2 - Float(k) * 1.35, w1 = w0 - 1.0; m.paint(0.80, 0.76, 0.68, 9); let n = 6; m.with(T(0, 0, z) * RY(0.65) * T(0, 0, -z)) { for i in 0..<n { for j in 0..<n { func Q(_ i: Int, _ j: Int) -> F3 { let u = Float(i) / Float(n), v = Float(j) / Float(n); return F3((u - 0.5) * 2 * mix(w0, w1, v) * 0.88, mix(y0, y1, v), z - 1.6 * sin(u * .pi) * sin(v * .pi * 0.8 + 0.3)) }; m.quad(Q(i, j), Q(i + 1, j), Q(i + 1, j + 1), Q(i, j + 1)) } } }; m.paint(0.22, 0.14, 0.09, 1); m.rod(F3(-w0, y0, z), F3(w0, y0, z), 0.12, nil, 5) } }; m.rod(F3(0, 5.5, -16), F3(0, 10, -25), 0.25, 0.1, 6); m.paint(6, 4.6, 2.8, 6); for z in stride(from: Float(-23), through: 14, by: 2.6) { let y: Float = z < -9 ? 9 + (z + 23) * 1.2 : 26 + 1.4 * sin(z); m.ball(0.13, at: F3(0, y, z), 5) }; ships = st.add(m, [])
        m = Mesh(); m.paint(0.75, 0.75, 0.78, 9); m.with(RX(-.pi / 2)) { m.with(S(1, 1, 0.5)) { m.lathe([F2(0.8, -3.5), F2(1.3, -1), F2(1.1, 2), F2(0.2, 4.4)], 10) } }; m.box(F3(1.7, 1.0, 2.6), at: F3(0, 0.9, 0.4)); m.paint(6, 4, 1.9, 6); m.box(F3(1.74, 0.35, 2.0), at: F3(0, 1.05, 0.4)); m.ball(0.2, at: F3(0, 2.6, 0.8), 6); m.paint(1.5, 3.4, 8, 6); m.ball(0.14, at: F3(0, 0.6, -3.7), 5); boats = st.add(m, []); for _ in 0..<56 { let a = r.f(0, 6.283); boatAt.append((a, r.f(84, 280), r.f(0, 6.283))) }
        // bald eagle
        m = Mesh(); m.paint(0.075, 0.045, 0.028, 7); m.with(RX(-.pi / 2)) { m.lathe([F2(0, -0.62), F2(0.12, -0.5), F2(0.21, -0.1), F2(0.20, 0.25), F2(0.13, 0.45)], 14); m.paint(0.88, 0.87, 0.84, 7); m.lathe([F2(0.13, 0.45), F2(0.12, 0.60), F2(0.10, 0.72), F2(0, 0.80)], 14) }; m.paint(0.95, 0.60, 0.08, 7); m.with(T(0, -0.01, -0.77) * RX(-.pi / 2 + 0.3)) { m.lathe([F2(0.055, 0), F2(0.045, 0.08), F2(0.005, 0.19)], 8) }; m.paint(0.02, 0.02, 0.02, 7); for s in [Float(-1), 1] { m.ball(0.018, at: F3(s * 0.085, 0.04, -0.66), 6) }
        m.paint(0.86, 0.85, 0.82, 7); for i in -3...3 { let a = Float(i) * 0.13; m.with(T(0, 0.02, 0.45) * RY(a)) { m.quad(F3(-0.055, 0, 0), F3(-0.075, 0, 0.52), F3(0.075, 0, 0.52), F3(0.055, 0, 0)) } }
        for s in [Float(-1), 1] { for i in 0..<26 { let t = Float(i) / 25, x = s * (0.14 + 1.75 * t), z0 = -0.24 - 0.14 * sin(t * 2.6) + 0.22 * t * t, L = i > 17 ? 0.62 + 0.18 * (1 - t) : 0.50 - 0.06 * t, an = s * (i > 17 ? (t - 0.68) * 2.9 : 0.05), v = r.f(0.75, 1.3); m.paint(0.070 * v, 0.044 * v, 0.028 * v, 7, ex: abs(x)); m.with(T(x, 0.03 + 0.004 * Float(i % 2), z0) * RY(an)) { m.quad(F3(-0.05, 0, 0), F3(-0.055, 0, L), F3(0.055, 0, L), F3(0.05, 0, 0)) }; m.paint(0.10 * v, 0.062 * v, 0.036 * v, 7, ex: abs(x)); m.with(T(x, 0.045, z0 - 0.03)) { m.quad(F3(-0.055, 0, 0), F3(-0.055, -0.01, 0.24), F3(0.055, -0.01, 0.24), F3(0.055, 0, 0)) } } }; eagle = st.add(m, [])
    }
    static let pal: [F3] = [F3(1.0, 0.16, 0.08), F3(0.20, 0.45, 1.0), F3(1.0, 0.93, 0.80), F3(1.0, 0.62, 0.18), F3(0.55, 0.28, 1.0), F3(0.15, 0.85, 1.0)]
    private func rate(_ s: Float) -> Float { if s < 52 || s > 146 { return 0 }; return 0.10 + 0.14 * smooth(58, 72, s) - 0.23 * smooth(98, 101, s) + 0.23 * smooth(111, 115, s) + 0.45 * smooth(116, 130, s) }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let s = t.truncatingRemainder(dividingBy: Self.cycle)
        let c = spline([[0, 170, 9, -190, 0, 36, 0, 0.78], [16, 40, 13, -128, -18, 37, -8, 0.92], [28, -30, 38, -66, -37, 42, -28, 1.02], [40, -66, 50, -52, -8, 48, 0, 0.98], [54, -14, 60, -25, 1.5, 57, 0, 0.92], [68, 30, 54, -42, 0, 60, 14, 0.98], [84, 56, 18, -112, 0, 62, 30, 1.0], [98, 14, 3.5, -140, 18, 60, 60, 0.86], [112, -14, 5, -128, 34, 62, 60, 0.88], [124, -104, 46, -70, 14, 84, 70, 1.05], [135, -40, 86, -8, 50, 92, 120, 1.10], [143, 92, 48, -130, 0, 60, 20, 0.95], [150, 170, 9, -190, 0, 36, 0, 0.78]], t)
        let eye = F3(c[0], c[1], c[2]), night = smooth(26, 50, s) * (1 - smooth(141, 150, s)), gold = 1 - smooth(20, 46, s) * (1 - smooth(142, 150, s))
        var f = FrameU(); f.t = t; f.dt = dt; f.res = F2(Float(out.width), Float(out.height)); f.camera(eye: eye, look: F3(c[3], c[4], c[5]), up: F3(0.025 * sin(t * 0.21), 1, 0), fovY: c[6], aspect: f.res.x / f.res.y, near: 0.15)
        // the show: burst times sit on a fixed clock, so every shell is known in advance
        var sh: [Shell] = [], lights: [(F3, Float, F3)] = [], flash: Float = 0; let step: Float = 0.16, n1 = Int(floor((t + 1.7) / step))
        for n in stride(from: n1, through: n1 - Int(7.6 / step), by: -1) where n >= 0 {
            let tb = Float(n) * step, q = Float(n % 9973), sb = tb.truncatingRemainder(dividingBy: Self.cycle), age = t - tb; if hash1(q + 0.13) > rate(sb) { continue }
            let h1 = hash1(q + 0.31), h2 = hash1(q + 0.57), h3 = hash1(q + 0.77), big = sb > 116, bx = Float(n % 7) - 3, base = F3(bx * 34, 1, 92 + 26 * abs(sin(Float(n % 7) * 2.1)))
            let p = F3(base.x + (h1 - 0.5) * 36, (big ? 62 : 82) + 58 * h2, base.z + (h3 - 0.5) * 40), ty = [0, 1, 2, 3, 1, 4, 5, 0, 2, 1][Int(hash1(q + 0.91) * 9.99)]
            var c1 = Self.pal[Int(hash1(q + 0.43) * 5.99)], c2 = Self.pal[Int(hash1(q + 0.67) * 5.99)]; if ty == 2 { c1 = F3(1, 0.60, 0.20); c2 = F3(1, 0.45, 0.12) }
            if age < 0 { let k = 1 + age / 1.7, y = 1 + (p.y - 1) * (1 - pow(1 - k, 2)), w = F3(mix(base.x, p.x, k) + 0.6 * sin(t * 30 + q), y, mix(base.z, p.z, k)); st.bolt(w, w - F3(0, 5 * (1 - k) + 0.8, 0), 0.28, F3(9, 5.4, 2.0)); st.glow(w, 2.0, F3(2.4, 1.4, 0.5)); continue }
            let L: Float = ty == 2 ? 5.8 : 3.8; if age > L || sh.count >= Self.maxShells - 4 { continue }
            sh.append(Shell(p: F4(p, tb), c1: F4(c1, Float(ty)), c2: F4(c2, hash1(q + 0.2) * 100)))
            let fl = exp(-age * 2.1); lights.append((p, 320, c1 * 62 * fl)); flash += fl * 0.10; if age < 0.35 { st.glow(p, 20 * (0.5 + age), c1 * 5 * (1 - age / 0.35)) }; if age > 0.6 { st.glow(p + F3(age * 3, -age * 2, 0), 16 + 4 * age, mix(c1, F3(1, 1, 1), 0.5) * 0.030 * (1 - age / L)) }
        }
        // the flag drawn in fire, over the water
        let fa = s - 102; if fa > 0 && fa < 10 { for k in 0..<3 { sh.append(Shell(p: F4(92, 96, 150, t - fa), c1: F4(1, 1, 1, 8), c2: F4(1, 1, 1, Float(k)))) }; let b = smooth(0.8, 2, fa) * (1 - smooth(6.5, 9.5, fa)); lights.append((F3(120, 96, 140), 300, F3(0.4, 0.6, 1.3) * 16 * b)); lights.append((F3(66, 90, 140), 300, F3(1.4, 0.6, 0.5) * 16 * b)) }
        lights.sort { simd_length_squared($0.2) > simd_length_squared($1.2) }; lights = Array(lights.prefix(8))
        // the eagle flies its own route: in over your shoulder, across the harbour well clear of the flag, up past Liberty and out of the top left of the picture; it is only put away once it is far out of view
        let es = s > 100 ? s - 150 : s; if es > -9 && es < 27 { func P(_ u: Float) -> F3 { let q = spline(Self.route, u + 12); return F3(q[0], q[1] + 0.5 * sin(u * 0.9), q[2]) }
            let p = P(es), v = P(es + 0.15) - P(es - 0.15), ac = P(es + 0.5) + P(es - 0.5) - p * 2, side = simd_normalize(simd_cross(v, F3(0, 1, 0))); eagle.inst = [Inst(facing(p, v, roll: -max(-0.8, min(0.8, simd_dot(ac, side) * 0.55)) + 0.05 * sin(t * 0.8)) * S(1.35))] } else { eagle.inst.removeAll() }
        ships.inst = (0..<4).map { i in let a = 3.55 + Float(i) * 0.62 + t * 0.0021, q: Float = 150 + 26 * Float(i % 2); return Inst(facing(F3(cos(a) * q, 0.4 + 0.3 * sin(t * 0.7 + Float(i)), sin(a) * q), F3(-sin(a), 0, cos(a)), roll: 0.03 * sin(t * 0.6 + Float(i) * 2)) * S(0.92)) }
        boats.inst = boatAt.enumerated().map { i, b in let p = F3(cos(b.0) * b.1, 0.35 + 0.18 * sin(t + Float(i)), sin(b.0) * b.1); if i % 5 == 0 { st.glow(p + F3(0, 1.4, 0), 3.4, F3(0.7, 0.42, 0.18) * night) }; return Inst(facing(p, F3(cos(b.2 + 0.1 * sin(t * 0.1)), 0, sin(b.2)), roll: 0.05 * sin(t * 1.1 + Float(i)))) }
        let tf = 0.9 + 0.1 * sin(t * 11) * sin(t * 7.3); st.glow(Self.torch + F3(0, 0, 0), 7, F3(1.5, 0.80, 0.24) * tf); st.glow(Self.torch, 2.4, F3(4, 2.2, 0.6) * tf); for i in 0..<16 { let q = Float(i), a = (t * 0.55 + hash1(q)).truncatingRemainder(dividingBy: 1); st.glow(Self.torch + F3(0.7 * sin(q * 7 + t * 2) * a + a * 1.6, 0.6 + 6 * a, 0.7 * cos(q * 5) * a), 0.10, F3(9, 4.6, 1.2) * (1 - a)) }
        for i in 0..<7 { let bx = Float(i) - 3; st.glow(F3(bx * 34, 2, 92 + 26 * abs(sin(Float(i) * 2.1))), 7, F3(0.8, 0.45, 0.2) * night * (rate(s) > 0 ? 1 : 0.3)) }
        lights += [(Self.torch, 34, F3(9, 4.8, 1.5) * 1.4 * tf), (F3(-26, 9, -30), 62, F3(5.2, 5.0, 4.4) * 2.3 * night), (F3(26, 9, -30), 62, F3(4.6, 5.2, 5.6) * 2.0 * night), (F3(0, 9, 30), 60, F3(3, 3.4, 4.6) * 0.8 * night), (F3(-44, 8, -54), 58, F3(6.0, 5.6, 4.8) * 1.5 * night), (F3(-24, 22, -58), 44, F3(5, 4.6, 4) * 1.4 * night), (F3(-9, 58, -20), 26, F3(4, 4.2, 4) * 0.9 * night)]
        let dir = night > 0.5 ? simd_normalize(F3(-0.45, 0.42, -0.60)) : simd_normalize(F3(-0.80, 0.115 + 0.05 * gold, 0.42)), dim = abs(night - 0.5) * 2, fl = min(flash, 0.9)
        var u = StageU(); u.sun = F4(dir, 1); u.sunCol = F4((night > 0.5 ? F3(0.24, 0.33, 0.55) : F3(4.6, 2.15, 0.78)) * dim, 0); u.skyT = F4(mix(F3(0.30, 0.34, 0.62), F3(0.030, 0.050, 0.115), night) + F3(0.10, 0.08, 0.08) * fl, 0); u.skyH = F4(mix(F3(0.80, 0.42, 0.30), F3(0.042, 0.048, 0.092), night) + F3(0.12, 0.10, 0.09) * fl, 0); u.gnd = F4(mix(F3(0.16, 0.11, 0.09), F3(0.03, 0.03, 0.045), night), 0)
        u.fog = F4(0.00055, 0.012, 0, 0.12); u.fogCol = F4(mix(F3(0.70, 0.38, 0.28), F3(0.025, 0.030, 0.060), night) + F3(0.07, 0.06, 0.06) * fl, 180); u.misc = F4(0, 0.02, 0.8, 0); u.lights(lights); st.u = u; f.p0 = F4(night, gold, fl, 0); f.p1 = F4(Float(Self.perShell), 0, 0, 0)
        turn = (turn + 1) % 3; let b = sb[turn], cnt = sh.count; if cnt > 0 { sh.withUnsafeBytes { b.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
        st.mirExtra = cnt == 0 ? nil : { [st, sparkM] e in e.setVertexBuffer(b, offset: 0, index: 2); e.tris(sparkM, st.dsRead, 6, cnt * Self.perShell) }
        st.focus = F3(-14, 24, -14); st.shadowR = (70, 330); st.shadowDepth = 900
        st.render(cmd, out, f) { e in if cnt > 0 { e.setVertexBuffer(b, offset: 0, index: 2); e.tris(self.sparkP, self.st.dsRead, 6, cnt * Self.perShell) } }
    }
}
