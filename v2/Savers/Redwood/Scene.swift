// Redwood Cathedral: a glide along the floor of an old-growth forest, up through the crowns at sunrise, and back down at dusk.
import Foundation
import Metal
import simd

typealias SceneType = RedwoodScene

final class RedwoodScene: Scene {
    static let usesStage = true
    let g: Gfx, st: Stage
    static let W: Float = 1620, cycle: Float = 210, K = 2 * Float.pi / 1620           // everything repeats every W metres, so the flight never ends
    private var trunks: [Group] = [], bough: Group, boughFar: Group, fern: [Group] = [], logs: Group, ground: Group, birds: Group, sapling: Group, lastCell = Int.min
    private var expo: Float = 1
    var look: Look { Look(exposure: expo, bloom: 0.15, saturation: 1.12, vignette: 0.5, aberration: 0.0010, grain: 0.012) }
    var maxPixels: Int { g.weak ? 1_000_000 : 3_200_000 }

    static func px(_ z: Float) -> Float { 15 * sin(z * K * 3) + 6.5 * sin(z * K * 8 + 1) }
    static func gh(_ x: Float, _ z: Float) -> Float { let c = x - px(z); return 7.5 * (1 - exp(-c * c / 700)) + 1.1 * sin(z * K * 11 + x * 0.05) + 0.42 * sin(x * 0.23 + z * K * 45) + 0.2 * sin(z * K * 101 - x * 0.31) }

    init(_ g: Gfx) throws {
        self.g = g; st = try Stage(g); var r = Rng(5); var m = Mesh()
        for k in 0..<3 {
            m = Mesh(); m.paint(0.27, 0.135, 0.078, 1, ex: Float(k) / 3); let q = Float(k) * 2.1; var prof: [F2] = []
            for i in 0..<26 { let y = pow(Float(i) / 25, 1.9) * 84; prof.append(F2(max(0.03, (1 + 1.05 * exp(-y / 1.5) + 0.35 * exp(-y / 7)) * (1 - 1.0 * y / 84)), y - 1)) }
            m.lathe(prof, 48, shape: { a, y in let e = exp(-max(y, 0) / 9); return 1 + (0.13 * sin(a * 5 + q) + 0.10 * sin(a * 9 + q * 3)) * (0.18 + e) + 0.035 * sin(a * 17 + y * 0.12 + q) + 0.02 * sin(a * 29 - y * 0.07) })
            for _ in 0..<9 { let y = r.f(9, 34), a = r.f(0, 6.28), rr = 0.98 * (1 - y / 86); m.rod(F3(cos(a) * rr * 0.8, y, sin(a) * rr * 0.8), F3(cos(a) * (rr + r.f(0.3, 1.1)), y + r.f(-0.2, 0.4), sin(a) * (rr + 0.5)), 0.07, 0.02, 5) }
            trunks.append(st.add(m, []))
        }
        // a bough: arching limb with flat sprays of needles
        func makeBough(_ n: Int, _ leaf: Int, _ big: Float) -> Mesh {
            let m = Mesh(); var r = Rng(77); let len: Float = 6.2; func c(_ t: Float) -> F3 { F3(0, 0.55 * t - 2.0 * t * t, -t * len) }
            m.paint(0.20, 0.12, 0.08, 1, ex: 0.5); let nr = n < 20 ? 2 : 5; for i in 0..<nr { let q = Float(nr); m.rod(c(Float(i) / q), c(Float(i + 1) / q), 0.09 * (1.1 - Float(i) / q), 0.09 * (0.9 - Float(i) / q), n < 20 ? 3 : 4) }
            for i in 0..<n { let t = 0.16 + 0.84 * Float(i) / Float(n), sd: Float = i % 2 == 0 ? 1 : -1, sl = (1.0 + 1.5 * sin(t * 2.9)) * r.f(0.7, 1.2); let o = c(t), dir = simd_normalize(F3(sd, r.f(-0.35, 0.05), -0.75))
                for j in 0..<leaf { let q = (Float(j) + 0.6) / Float(leaf), p = o + dir * sl * q + F3(0, -0.22 * q * q * sl, 0), v = r.f(0.7, 1.25)
                    m.paint(0.075 * v, 0.155 * v, 0.045 * v, 2, ex: t); let s2 = simd_normalize(simd_cross(dir, F3(0, 1, 0))), w = (0.42 * (1 - 0.55 * q)) * big * (leaf > 9 ? 0.62 : 1)
                    for e in [Float(1), -1] { let tip = p + (s2 * e + dir * 0.75) * w + F3(0, r.f(-0.14, 0.03), 0), ww = dir * 0.10 * big; m.tri(p - ww, p + ww, tip) } } }
            return m
        }
        bough = st.add(makeBough(44, 16, 1), [], far: 38); boughFar = st.add(makeBough(24, 5, 1.8), [], far: 330); boughFar.near = 38; boughFar.low = st.add(makeBough(14, 2, 3.0), []); boughFar.lowAt = 85
        for k in 0..<2 {                                      // sword ferns
            m = Mesh(); for i in 0..<15 { let a = Float(i) / 15 * 6.283 + r.f(-0.2, 0.2), L = r.f(0.8, 1.35), up = r.f(0.7, 1.25), v = r.f(0.75, 1.3); let d = F3(cos(a), 0, sin(a)), s = F3(-sin(a), 0, cos(a)); func c(_ t: Float) -> F3 { d * L * (t * 0.95) + F3(0, up * (t * 1.35 - 1.25 * t * t), 0) }
                let nn = k == 0 ? 15 : 7; for j in 0..<nn { let t = Float(j + 1) / Float(nn + 1), w = 0.21 * pow(sin(min(1, t * 1.15 + 0.12) * .pi), 0.7) * (k == 0 ? 1 : 1.2), h = 0.5 / Float(nn); m.paint(0.085 * v * (1 + t * 0.6), 0.19 * v * (1 + t * 0.45), 0.040 * v, 2, ex: t * 0.35); for e in [Float(1), -1] { m.tri(c(t - h * 0.8), c(t + h), c(t + h * 0.9) + s * e * w - F3(0, 0.035, 0)) } } }
            fern.append(st.add(m, [], far: k == 0 ? 30 : 110, shadow: k == 0)); if k == 1 { fern[1].near = 30 }
        }
        m = Mesh(); m.paint(0.22, 0.12, 0.075, 3); m.with(T(0, 0, 13) * RX(-.pi / 2)) { m.lathe([F2(0, 0), F2(1.15, 0), F2(1.18, 0.05), F2(1.12, 8), F2(0.98, 18), F2(0.8, 26), F2(0, 26)], 28, shape: { a, y in 1 + 0.06 * sin(a * 7 + y * 0.2) + 0.03 * sin(a * 13) }) }
        for i in 0..<18 { let a = Float(i) / 18 * 6.283, q = r.f(0.9, 2.6); m.rod(F3(cos(a) * 0.8, sin(a) * 0.8, 13), F3(cos(a) * q, sin(a) * q, 13 + r.f(0.2, 1.0)), 0.2, 0.05, 6) }; logs = st.add(m, [])
        m = Mesh(); m.paint(0.16, 0.10, 0.06, 4); m.field(-130, 130, -150, 40, 130, 95) { _, _ in 0 }; ground = st.add(m, shadow: false)
        m = Mesh(); m.paint(0.05, 0.05, 0.06, 5); m.with(RX(-.pi / 2)) { m.lathe([F2(0, -0.35), F2(0.09, -0.1), F2(0.08, 0.15), F2(0, 0.4)], 6) }; for s in [Float(-1), 1] { m.ex = 0; m.tri(F3(0, 0, -0.14), F3(0, 0, 0.16), F3(s * 0.5, 0, 0)); m.ex = 1; m.v[m.v.count - 1].n.w = 0.55; m.add(F3(s * 0.5, 0, -0.12), F3(0, 1, 0), 0.55); m.add(F3(s * 0.45, 0, 0.12), F3(0, 1, 0), 0.5); m.add(F3(s * 1.05, 0, 0.12), F3(0, 1, 0), 1.2) }; birds = st.add(m, [], shadow: false)
        m = Mesh(); m.paint(0.22, 0.13, 0.08, 1, ex: 0.2); m.rod(F3(0, 0, 0), F3(0, 7.5, 0), 0.09, 0.02, 6); var y: Float = 1.2; while y < 7.3 { let L = 2.0 * (1 - y / 8.4), a0 = r.f(0, 6.28); for i in 0..<7 { let a = a0 + Float(i) * 0.898 + r.f(-0.25, 0.25), d = F3(cos(a), 0, sin(a)), s = F3(-sin(a), 0, cos(a)); for j in 0..<8 { let t = (Float(j) + 0.5) / 8, p = d * L * t + F3(0, y + r.f(-0.05, 0.05) - 0.75 * t * t * L * 0.6, 0), w = 0.62 * (1 - 0.55 * t) * (1 - y / 11), v = r.f(0.6, 1.3); m.paint(0.10 * v, 0.20 * v, 0.05 * v, 2, ex: 0.2 + 0.05 * y); for e in [Float(1), -1] { m.tri(p - d * 0.11, p + d * 0.13, p + (s * e + d * 0.6) * w - F3(0, 0.05, 0)) } } }; y += 0.27 }; sapling = st.add(m, [], far: 130)
    }
    private func h(_ i: Int, _ j: Int, _ k: Float) -> Float { let a = Float(((i % 180) + 180) % 180), b = Float(j + 40); return hash1(a * 1.731 + b * 53.27 + k * 9.17) }

    private func plant(_ z: Float) {
        let c = Int(floor(z / 9)); if c == lastCell { return }; lastCell = c
        for q in trunks + fern + [bough, boughFar, logs, sapling] { q.inst.removeAll(keepingCapacity: true) }
        for i in c - 23...c + 4 { for j in -16...16 {
            let zz = (Float(i) + 0.15 + 0.7 * h(i, j, 1)) * 9, x0 = Self.px(zz), x = x0 + (Float(j) + 0.15 + 0.7 * h(i, j, 2)) * 9, d = abs(x - x0), y = Self.gh(x, zz), big = h(i, j, 3)
            if h(i, j, 4) < (d < 24 ? 0.50 : 0.62) && d > 6.2 {
                let rr = d < 20 ? 1.1 + 1.9 * big * big : 0.7 + 1.5 * big * big, hs = 0.74 + 0.3 * h(i, j, 5), m = T(x, y - 0.3, zz) * RY(h(i, j, 6) * 6.28) * RX((h(i, j, 7) - 0.5) * 0.04); trunks[Int(h(i, j, 8) * 2.99)].inst.append(Inst(m * S(rr, hs, rr), F4(h(i, j, 9), rr, 0, 0)))
                let nb = 50; for b in 0..<nb { let t = Float(b) / Float(nb), yy = (30 + 51.5 * pow(t, 0.85)) * hs, a = Float(b) * 2.4 + h(i, j, 10) * 6, k = (1.25 - 0.80 * t * t) * (0.8 + 0.5 * hash1(Float(b) + big * 90)); let inst = Inst(m * T(0, yy, 0) * RY(a) * T(0, 0, -rr * (1 - yy / 88) * 0.8) * S(k), F4(h(i, j, 9), hash1(Float(b)), 0, 0)); bough.inst.append(inst); boughFar.inst.append(inst) }
            } else if d > 4.5 && h(i, j, 11) < 0.30 { let k = 0.5 + 0.9 * h(i, j, 12); sapling.inst.append(Inst(T(x, y - 0.1, zz) * RY(h(i, j, 13) * 6) * S(k), F4(h(i, j, 14), 0, 0, 0))) }
            if d < 75 { for f in 0..<(d < 30 ? 22 : 9) { let k = Float(f) + 20, fz = (Float(i) + h(i, j, k)) * 9, fx = Self.px(fz) + (Float(j) + h(i, j, k + 0.33)) * 9, fd = abs(fx - Self.px(fz)); if fd < 1.7 + 1.0 * h(i, j, k + 0.5) { continue }; let q = Inst(T(fx, Self.gh(fx, fz) - 0.06, fz) * RY(h(i, j, k + 0.66) * 6.28) * S(0.7 + 0.8 * h(i, j, k + 0.8)), F4(h(i, j, k + 0.9), 0, 0, 0)); fern[0].inst.append(q); fern[1].inst.append(q) } }
            if j == 2 && h(i, 0, 15) < 0.20 { let sd: Float = h(i, 1, 16) > 0.5 ? 1 : -1, lx = x0 + sd * 15; logs.inst.append(Inst(T(lx, Self.gh(lx, zz) + 0.75, zz) * RY(sd * (0.12 + 0.45 * h(i, 2, 17))) * RX(0.05) * S(0.9 + 0.5 * h(i, 3, 18)))) }
        } }
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let s = t.truncatingRemainder(dividingBy: Self.cycle), lap = Self.W / Self.cycle, z = -s * lap
        let rise = smooth(92, 112, s) * (1 - smooth(136, 156, s)), swoop = 1.5 * sin(s * 0.21) + 1.2 * sin(s * 0.13 + 2)
        func pos(_ q: Float) -> F3 { let zz = -q * lap, x = Self.px(zz) + 1.6 * sin(q * 0.33), up = smooth(92, 112, q) * (1 - smooth(136, 156, q)); return F3(x, Self.gh(x, zz) + mix(3.6 + 1.4 * sin(q * 0.21), 83 + 3 * sin(q * 0.2), up), zz) }
        _ = swoop; let eye = pos(s), a = pos(s + 1.6), b = pos(s + 0.8), bank = ((pos(s + 1.2).x + pos(s - 1.2).x) - 2 * eye.x) * 0.35
        let climb = smooth(90, 98, s) * (1 - smooth(103, 112, s)); let gaze = 0.16 * (1 - rise) * (0.55 + 0.45 * sin(s * 0.17)) - 0.07 * rise + 0.45 * climb, dir = simd_normalize(a - eye) + F3(0.18 * sin(s * 0.11), gaze, 0); _ = b
        var f = FrameU(); f.t = t; f.dt = dt; f.res = F2(Float(out.width), Float(out.height)); let roll = max(-0.35, min(0.35, bank)); f.camera(eye: eye, look: eye + dir, up: F3(sin(roll), cos(roll), 0), fovY: 1.16, aspect: f.res.x / f.res.y, near: 0.08)
        plant(z)
        ground.inst = [Inst(T((eye.x / 2).rounded() * 2, 0, (z / 2).rounded() * 2))]
        birds.inst = (0..<18).map { i in let q = Float(i), c = pos(s + 2.6 + 0.10 * q); return Inst(facing(F3(c.x - 26 + 0.6 * abs(q - 9) + (s - 105) * 1.5 + 5 * hash1(q), 86 + 3 * hash1(q + 3) + sin(t * 0.7 + q), c.z - 16 - 2.6 * abs(q - 8)), F3(0.35, 0.02, -1)) * S(1.1), F4(hash1(q + 9), 0, 0, 0)) }; birds.on = s > 100 && s < 150

        // light: gold morning -> silver mist -> sunrise over the crowns -> blue dusk
        let keys: [(Float, F3, F3, F3, F3, F3, Float)] = [   // time, sun, zenith, horizon, fog, sun dir, density
            (0, F3(9.5, 6.3, 3.4), F3(0.30, 0.46, 0.62), F3(0.36, 0.38, 0.30), F3(0.16, 0.19, 0.17), F3(0.42, 0.66, -0.72), 0.0060), (52, F3(9.0, 6.2, 3.5), F3(0.30, 0.46, 0.62), F3(0.36, 0.38, 0.30), F3(0.17, 0.20, 0.18), F3(0.30, 0.62, -0.80), 0.0064),
            (68, F3(3.0, 3.3, 3.8), F3(0.40, 0.55, 0.78), F3(0.40, 0.48, 0.56), F3(0.34, 0.44, 0.55), F3(0.10, 0.60, -0.90), 0.0160), (92, F3(4.0, 3.6, 3.4), F3(0.40, 0.55, 0.78), F3(0.42, 0.48, 0.54), F3(0.36, 0.44, 0.52), F3(0.05, 0.50, -0.90), 0.0150),
            (110, F3(6.2, 3.3, 1.5), F3(0.14, 0.27, 0.60), F3(0.62, 0.40, 0.28), F3(0.36, 0.30, 0.34), F3(-0.22, 0.17, -0.96), 0.0170), (138, F3(6.4, 3.1, 1.3), F3(0.12, 0.24, 0.56), F3(0.62, 0.37, 0.24), F3(0.34, 0.27, 0.31), F3(-0.25, 0.15, -0.95), 0.0170),
            (160, F3(0.9, 1.35, 2.3), F3(0.07, 0.13, 0.27), F3(0.07, 0.11, 0.18), F3(0.040, 0.075, 0.125), F3(-0.35, 0.62, -0.75), 0.0085), (194, F3(0.9, 1.35, 2.3), F3(0.07, 0.13, 0.27), F3(0.07, 0.11, 0.18), F3(0.040, 0.075, 0.125), F3(-0.30, 0.62, -0.75), 0.0085),
            (210, F3(9.5, 6.3, 3.4), F3(0.30, 0.46, 0.62), F3(0.36, 0.38, 0.30), F3(0.16, 0.19, 0.17), F3(0.42, 0.66, -0.72), 0.0060)]
        let i = max(0, keys.lastIndex { $0.0 <= s } ?? 0), A = keys[i], B = keys[min(i + 1, keys.count - 1)], k = smooth(A.0, max(B.0, A.0 + 0.01), s), dusk = smooth(152, 164, s) * (1 - smooth(196, 209, s))
        var u = StageU(); u.sun = F4(simd_normalize(mix(A.5, B.5, k)), 1); u.sunCol = F4(mix(A.1, B.1, k), dusk); u.skyT = F4(mix(A.2, B.2, k), 0); u.skyH = F4(mix(A.3, B.3, k), 0); u.gnd = F4(mix(F3(0.10, 0.085, 0.05), F3(0.02, 0.03, 0.045), dusk), 0)
        u.fog = F4(mix(A.6, B.6, k), 0.045, 5, i >= 1 && i <= 5 ? mix(i == 1 ? 1 : 0.42, i == 5 ? 1 : 0.42, k) : 1); u.fogCol = F4(mix(A.4, B.4, k), 130); u.misc = F4(0, -1000, 1.5, 0); expo = mix(1.05, 1.25, dusk)
        var lamps: [(F3, Float, F3)] = []
        if dusk > 0.01 { for q in 0..<230 { let c = Float(q), fz = z + 8 - ((hash1(c) * 90 - z).truncatingRemainder(dividingBy: 90) + 90).truncatingRemainder(dividingBy: 90), x = Self.px(fz) + (hash1(c + 0.3) - 0.5) * 34 + 1.2 * sin(t * 0.5 + c), y = Self.gh(x, fz) + 0.6 + 4.5 * hash1(c + 0.6) * hash1(c + 0.7) + 0.5 * sin(t * 0.7 + c * 2), on = pow(max(0, sin(t * (0.7 + 0.5 * hash1(c + 0.9)) + c * 3)), 3) * dusk
            if on < 0.02 { continue }; st.glow(F3(x, y, fz), 0.16, F3(9, 5.6, 1.1) * on); st.glow(F3(x, y, fz), 0.9, F3(0.55, 0.30, 0.05) * on); if lamps.count < 16 && hash1(c + 0.45) > 0.6 && fz < z { lamps.append((F3(x, y, fz), 6, F3(5, 2.9, 0.6) * on)) } } }
        for q in 0..<150 { let c = Float(q) + 500, dz = (hash1(c) * 26 + s * lap).truncatingRemainder(dividingBy: 26); let p = F3(eye.x + (hash1(c + 0.2) - 0.5) * 22 + sin(t * 0.3 + c), eye.y + (hash1(c + 0.4) - 0.45) * 9 + 0.5 * sin(t * 0.4 + c * 2), z - 26 + dz); st.glow(p, 0.022, u.sunCol.v3 * 0.35 * (1 - rise) * (1 - dusk) * (0.5 + 0.5 * sin(t + c))) }
        u.lights(lamps); st.u = u; st.focus = F3(eye.x, mix(12, 60, rise), z - 30); st.shadowR = (34, 135); st.shadowDepth = 520
        st.render(cmd, out, f)
    }
}
