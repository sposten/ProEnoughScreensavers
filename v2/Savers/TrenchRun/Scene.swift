// Trench Run: out of the jump, down onto the surface of a machine moon, through its canyon at full throttle, one shot, and away.
// Every ship and structure here is an original design.
import Foundation
import Metal
import simd

typealias SceneType = TrenchScene

final class TrenchScene: Scene {
    static let usesStage = true
    let g: Gfx, st: Stage
    static let HW: Float = 8, H: Float = 14, L: Float = 48, V: Float = 64, cycle: Float = 94, tEnd: Float = 67.4
    private var tiles: [Group] = [], plates: [Group] = [], bridges: [Group] = [], towers: Group, wing: Group, drone: Group, wall: Group, guns: Group
    var look = Look(exposure: 1.12, bloom: 0.16, saturation: 1.12, vignette: 0.5, aberration: 0.0022, grain: 0.014)
    var maxPixels: Int { g.weak ? 1_300_000 : 4_000_000 }

    init(_ g: Gfx) throws {
        self.g = g; st = try Stage(g); let HW = Self.HW, H = Self.H, L = Self.L
        func grey(_ m: Mesh, _ r: inout Rng, _ k: Float = 1) { let v = r.f(0.20, 0.46) * k, t = r.f(); m.paint(v * (t > 0.9 ? 1.15 : 0.95), v, v * (t > 0.75 ? 1.16 : 1.05), 0, ex: r.f(), w: r.f()) }
        // canyon: five different 48 m sections of floor, walls and rim
        for k in 0..<5 {
            var r = Rng(UInt64(k + 3)); let m = Mesh()
            m.paint(0.26, 0.27, 0.30, 0, ex: 0.3); m.quad(F3(-HW, 0, 0), F3(HW, 0, 0), F3(HW, 0, -L), F3(-HW, 0, -L)); m.quad(F3(-HW, 0, 0), F3(-HW, 0, -L), F3(-HW, H, -L), F3(-HW, H, 0)); m.quad(F3(HW, 0, -L), F3(HW, 0, 0), F3(HW, H, 0), F3(HW, H, -L))
            for _ in 0..<110 { grey(m, &r); let s = F3(r.f(0.5, 4), r.f(0.15, 1.1), r.f(0.6, 7)); m.box(s, at: F3(r.f(-HW + s.x / 2, HW - s.x / 2), s.y / 2, -r.f(s.z / 2, L - s.z / 2))) }
            for sd in [Float(-1), 1] {
                for lvl in 0..<4 { let y0 = Float(lvl) * H / 4; var z: Float = 0; while z < L { let w = min(r.f(2, 9), L - z); grey(m, &r); let d = r.f(0.15, 1.1), hh = r.f(2.0, 3.3); m.box(F3(d, hh, w - r.f(0.1, 0.5)), at: F3(sd * (HW - d / 2), y0 + hh / 2 + 0.05, -z - w / 2)); z += w } }
                for _ in 0..<190 { grey(m, &r); let s = F3(r.f(0.3, 1.7), r.f(0.15, 1.6), r.f(0.2, 3.2)); m.box(s, at: F3(sd * (HW - s.x / 2), r.f(0.3, H - 1), -r.f(s.z / 2, L - s.z / 2))) }
                for _ in 0..<3 { let y = r.f(1, H - 2), d = r.f(1.0, 1.5), q = r.f(0.10, 0.28); grey(m, &r, 0.8); m.rod(F3(sd * (HW - d), y, 0), F3(sd * (HW - d), y, -L), q, nil, 8) }
                for _ in 0..<5 { m.paint(0.35, 0.65, 1.0, 1, w: r.f(1.5, 4)); if r.f() < 0.4 { m.paint(1.0, 0.5, 0.15, 1, w: 4) }; m.box(F3(0.08, 0.10, r.f(1, 5)), at: F3(sd * (HW - 1.22), r.f(1.5, H - 1.5), -r.f(4, L - 4))) }
                for i in 0..<8 { m.paint(0.42, 0.44, 0.48, 0, ex: r.f(), w: 0.2); m.box(F3(1.5, H + 0.5, 0.7), at: F3(sd * (HW + 0.1), H / 2, -Float(i) * 6 - 2)) }
                for _ in 0..<120 { grey(m, &r); let s = F3(r.f(0.6, 5), r.f(0.2, 2.2), r.f(0.6, 6)); m.box(s, at: F3(sd * r.f(HW + 1 + s.x / 2, 47), H + s.y / 2, -r.f(s.z / 2, L - s.z / 2))) }
                m.paint(0.24, 0.25, 0.28, 0, ex: 0.6); let a = sd * (HW), b = sd * 48; if sd > 0 { m.quad(F3(a, H, 0), F3(b, H, 0), F3(b, H, -L), F3(a, H, -L)) } else { m.quad(F3(b, H, 0), F3(a, H, 0), F3(a, H, -L), F3(b, H, -L)) }
            }
            tiles.append(st.add(m, []))
        }
        for k in 0..<3 {                                     // open surface plates, 96 m
            var r = Rng(UInt64(k + 40)); let m = Mesh(); m.paint(0.24, 0.25, 0.28, 0, ex: 0.6); m.quad(F3(-48, H, 48), F3(48, H, 48), F3(48, H, -48), F3(-48, H, -48))
            for _ in 0..<260 { grey(m, &r); let big = r.f() < 0.12; let s = F3(r.f(1, big ? 22 : 7), r.f(0.3, big ? 7 : 2.4), r.f(1, big ? 26 : 8)); m.box(s, at: F3(r.f(-48 + s.x / 2, 48 - s.x / 2), H + s.y / 2, r.f(-48 + s.z / 2, 48 - s.z / 2))) }
            plates.append(st.add(m, []))
        }
        for k in 0..<3 {                                     // things to fly under and over
            var r = Rng(UInt64(k + 70)); let m = Mesh()
            for i in 0..<(k == 1 ? 1 : 3) { grey(m, &r, 1.1); m.box(F3(HW * 2, r.f(0.7, 1.4), r.f(1.0, 2.4)), at: F3(0, Float(i) * 0.5, Float(i) * 2.2)) }
            for _ in 0..<36 { grey(m, &r); m.box(F3(r.f(0.4, 2.4), r.f(0.3, 1.0), r.f(0.4, 2)), at: F3(r.f(-HW, HW), r.f(-0.8, 1.3), r.f(-1, 5))) }
            if k == 2 { grey(m, &r); for i in 0..<4 { m.rod(F3(-HW, -1.2 + Float(i) * 0.7, 2 + Float(i % 2)), F3(HW, -1.2 + Float(i) * 0.7, 2 + Float(i % 2)), 0.22) } }
            m.paint(1, 0.45, 0.12, 1, w: 7); for x in stride(from: -HW + 1.5, to: HW, by: 2.6) { m.box(F3(0.5, 0.12, 0.12), at: F3(x, -0.75, 1.9)) }
            bridges.append(st.add(m, []))
        }
        var r = Rng(99); var m = Mesh()                        // gun towers on the rim
        grey(m, &r); m.lathe([F2(2.4, 0), F2(2.2, 1.5), F2(1.5, 2), F2(1.3, 5), F2(2.1, 5.6), F2(2.1, 7.2), F2(1.2, 8)], 8, flat: true); for _ in 0..<26 { grey(m, &r); m.box(F3(r.f(0.4, 1.4), r.f(0.4, 1.6), r.f(0.4, 1.4)), at: F3(r.f(-1.6, 1.6), r.f(0.5, 7), r.f(-1.6, 1.6))) }
        m.paint(1, 0.4, 0.1, 1, w: 9); m.box(F3(0.25, 0.25, 0.25), at: F3(0, 8.3, 0)); towers = st.add(m, [])
        m = Mesh(); m.paint(0.33, 0.34, 0.38, 0); m.ball(1.3, 10); for x in [Float(-0.5), 0.5] { m.rod(F3(x, 0.2, 0), F3(x, 0.2, -4.6), 0.2, 0.13); m.paint(0.18, 0.18, 0.2, 0) }; guns = st.add(m, [])
        // wingmen: slim twin-boom interceptors with forward-swept wings
        m = Mesh(); m.paint(0.78, 0.80, 0.84, 2)
        m.with(RX(-.pi / 2)) { m.lathe([F2(0, -2.3), F2(0.34, -2.0), F2(0.42, -0.6), F2(0.40, 0.8), F2(0.22, 2.4), F2(0.05, 3.7), F2(0, 3.8)], 12, shape: { a, _ in 1 - 0.28 * abs(sin(a)) }) }
        m.paint(0.04, 0.07, 0.12, 3); m.with(T(0, 0.24, -0.9) * S(0.26, 0.24, 0.85)) { m.ball(1, 12) }
        for s in [Float(-1), 1] {
            m.paint(0.70, 0.72, 0.77, 2); let a = F3(s * 0.3, 0.02, 1.7), b = F3(s * 0.3, 0.02, 0.0), c = F3(s * 3.1, -0.22, -1.3), d = F3(s * 3.1, -0.22, -0.5), u = F3(0, 0.09, 0)
            if s > 0 { m.quad(a + u, d + u, c + u, b + u); m.quad(b - u, c - u, d - u, a - u) } else { m.quad(b + u, c + u, d + u, a + u); m.quad(a - u, d - u, c - u, b - u) }
            m.quad(b + u, c + u, c - u, b - u); m.quad(b - u, c - u, c + u, b + u); m.quad(a - u, d - u, d + u, a + u); m.quad(a + u, d + u, d - u, a - u)
            m.paint(0.10, 0.28, 0.62, 2); m.box(F3(0.7, 0.21, 0.55), at: F3(s * 2.2, -0.14, -0.35))
            m.paint(0.55, 0.57, 0.62, 2); m.with(T(s * 1.05, 0, 0.9) * RX(-.pi / 2)) { m.lathe([F2(0.16, -1.9), F2(0.27, -1.5), F2(0.30, 0.3), F2(0.18, 1.3), F2(0, 1.4)], 12) }
            m.paint(0.4, 0.7, 1.0, 1, w: 14); m.with(T(s * 1.05, 0, 2.82) * RX(.pi / 2)) { m.disc(0.15, 0, 12) }
            m.paint(0.66, 0.68, 0.72, 2); m.with(T(s * 1.05, 0.55, 1.9) * RZ(-s * 0.25)) { m.box(F3(0.07, 1.1, 0.8)) }; m.rod(F3(s * 3.1, -0.22, -0.3), F3(s * 3.1, -0.22, -2.9), 0.07, 0.035)
        }
        wing = st.add(m, [])
        // hunters: dark crescents
        m = Mesh(); for i in 0..<14 { let a = (Float(i) / 13 - 0.5) * 3.9, w = 0.62 * cos(a * 0.38); m.paint(0.10, 0.10, 0.12, 2); m.with(T(sin(a) * 1.9, 0, 1.0 - cos(a) * 1.9) * RY(-a)) { m.box(F3(0.62, 0.34 * w + 0.05, 1.0 * w + 0.12)) } }
        m.paint(0.12, 0.12, 0.15, 2); m.ball(0.55, 14); m.paint(1, 0.32, 0.06, 1, w: 12); m.box(F3(0.7, 0.07, 0.07), at: F3(0, 0.1, -0.53)); m.ball(0.17, at: F3(0, 0, 0.55), 8); drone = st.add(m, [])
        // the far wall and the one weak spot
        m = Mesh(); r = Rng(7); m.paint(0.27, 0.28, 0.31, 0); m.box(F3(HW * 2, H, 6), at: F3(0, H / 2, -3))
        for _ in 0..<240 { grey(m, &r); let x = r.f(-HW, HW), y = r.f(0.3, H - 0.3); if simd_length(F2(x, y - 5)) < 2.6 { continue }; m.box(F3(r.f(0.3, 2), r.f(0.3, 1.8), r.f(0.3, 1.6)), at: F3(x, y, 0.1)) }
        m.with(T(0, 5, 0) * RX(.pi / 2)) { m.paint(0.42, 0.43, 0.46, 0); m.lathe([F2(2.6, 0), F2(2.6, 1.3), F2(1.9, 1.6), F2(1.5, 1.0), F2(1.3, 0.2)], 24); m.paint(0.35, 0.65, 1.0, 1, w: 9); m.disc(1.35, 0.22, 24); m.paint(1, 0.5, 0.15, 1, w: 8); m.lathe([F2(2.25, 1.52), F2(2.1, 1.60)], 24) }
        wall = st.add(m, [])
    }

    func path(_ s: Float) -> F3 {
        let w = smooth(11, 15, s) * (1 - smooth(63, 66, s)), low = 6.6 + 2.5 * sin(s * 0.73 + 1), up = max(s - 64.4, 0)
        return F3(w * (3.7 * sin(s * 0.86) + 1.2 * sin(s * 1.9 + 1)) + 46 * (1 - smooth(0, 12.5, s)), mix(92, low, smooth(0, 13.8, s)) + 13 * up * up, -Self.V * s)
    }
    private func h(_ i: Int, _ k: Float = 0) -> Float { hash1(Float(i % 997) * 1.37 + k * 19.7) }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let cyc = floor(t / Self.cycle), s = t - cyc * Self.cycle, zE = -Self.V * Self.tEnd, away = s > 71.5
        var f = FrameU(); f.t = t; f.dt = dt; f.res = F2(Float(out.width), Float(out.height))
        let p = path(s), q = path(s + 0.5), acc = (path(s + 0.35).x + path(s - 0.35).x - 2 * p.x) / 0.1225, shake = smooth(12, 14, s) * (1 - smooth(68, 71, s)) * 0.035
        var eye = p + F3(sin(t * 37) + sin(t * 23), sin(t * 41) + sin(t * 29), 0) * shake * 0.5, look = q + F3(0, -0.6 - 9 * (1 - smooth(0, 11, s)), -8), roll = max(-0.75, min(0.75, -acc * 0.045)) + 0.5 * sin(smooth(1, 11, s) * .pi) + 1.5 * sin(smooth(66, 71.5, s) * .pi)
        if away { eye = F3(0, 0, 0); look = F3(0.05 * sin(s * 0.3), 0.05 + 0.02 * (s - 70), 1); roll = 0.12 * sin((s - 71) * 0.35) }
        let jump = smooth(87.5, 93.5, s); f.camera(eye: eye, look: look, up: F3(sin(roll), cos(roll), 0), fovY: away ? 0.95 + 0.6 * jump : 1.22, aspect: f.res.x / f.res.y, near: 0.08)
        let boom = s - 77.5                                                                   // the station goes
        f.p0 = F4(away ? 1 : 0, away ? boom : -100, jump, max(0, 1 - s / 1.6)); f.p1 = F4(simd_normalize(F3(-0.05, 0.03, 1)), 0.36 - 0.10 * smooth(71, 80, s)); f.p2 = F4(cyc, s, 0, 0)
        for x in tiles + plates + bridges + [towers, guns, wall] { x.inst.removeAll(keepingCapacity: true); x.on = !away }
        wing.inst.removeAll(); drone.inst.removeAll()
        var lamps: [(F3, Float, F3)] = []
        if !away {
            let i0 = Int(-eye.z / Self.L) - 1
            for i in i0..<i0 + 15 where i >= 0 { let z = -Float(i) * Self.L; if z - Self.L < zE - 1 { continue }; tiles[Int(h(i) * 4.99)].inst.append(Inst(T(0, 0, z)))
                for sd in [Float(-1), 1] where h(i, sd + 3) > 0.45 { let tw = F3(sd * (12 + 12 * h(i, sd)), Self.H, z - 10 - 25 * h(i, sd + 7)); towers.inst.append(Inst(T(tw))); let aim = path(s + 1.2 + 0.1 * sd); guns.inst.append(Inst(facing(tw + F3(0, 9.1, 0), aim - tw - F3(0, 9, 0))))
                    let ph = t * 1.9 + h(i, sd + 9) * 5, n = floor(ph), a = ph - n; if s > 5 && s < 66 && hash1(n + Float(i)) > 0.35 { let o = tw + F3(0, 9.3, 0), tgt = path(s - a * 0.5 + 0.9) + F3(hash1(n * 3) - 0.5, hash1(n * 5) - 0.3, 0) * 9, d = simd_normalize(tgt - o), c = o + d * (a * 150 + 4); st.bolt(c, c + d * 5, 0.22, F3(9, 3.0, 0.5)); if a < 0.10 { st.glow(o + d * 4.5, 1.6, F3(9, 3.5, 0.8) * (1 - a * 10)) } } }
            }
            let j0 = Int((-eye.z / 96).rounded())
            for j in j0 - 1..<j0 + 8 { let z = -Float(j) * 96; for k in -7...7 { let open = z - 48 < zE; if k == 0 && !(open && z + 48 <= zE + 96) { continue }; if k == 0 { let zz = zE - 48 - Float(max(0, Int((zE - z) / 96))) * 96; plates[0].inst.append(Inst(T(0, 0.02, zz))); continue }
                plates[Int(h(j * 17 + k + 400) * 2.99)].inst.append(Inst(T(Float(k) * 96, 0, z) * RY(Float(Int(h(j + k * 31 + 300) * 4)) * .pi / 2))) } }
            for b in 0..<35 { let tb = 15.8 + Float(b) * 1.36 + 0.5 * h(b, 5), y = path(tb).y, over = b % 3 == 1; let yb = over ? max(1.2, y - 4.2) : min(Self.H + 0.5, y + 3.4); if tb < s - 0.6 || tb > s + 11 { continue }; bridges[b % 3].inst.append(Inst(T(0, yb, -Self.V * tb))); lamps.append((F3(0, yb - 1.2, -Self.V * tb + 3), 13, F3(10, 4.2, 1.2) * 1.3)) }
            wall.inst = [Inst(T(0, 0, zE))]; lamps.append((F3(0, 5, zE + 4), 40, F3(5, 11, 20) * 2.2))
            // wingmen fly the same line a moment ahead
            for w in 0..<3 {
                let lead: Float = [0.24, 0.36, 0.31][w], off = [F3(-3.0, -1.7, 0), F3(1.1, 0.6, 0), F3(4.0, -1.5, 0)][w] * (1 + 2.2 * (1 - smooth(6, 13, s)) + 0.8 * smooth(65, 68, s)), bob = F3(sin(t * 1.3 + Float(w) * 2), 0.6 * sin(t * 1.7 + Float(w)), 0) * 0.5
                var c = path(s + lead) + off + bob; if s > 13 && s < 64 { c.x = max(-6.0, min(6.0, c.x)); c.y = max(2.0, c.y) }
                let d = path(s + lead + 0.25) - path(s + lead - 0.05), ax = (path(s + lead + 0.35).x + path(s + lead - 0.35).x - 2 * path(s + lead).x) / 0.1225
                let m = facing(c, d, roll: -max(-1.0, min(1.0, -ax * 0.07)) * -1 + 0.12 * sin(t * 2 + Float(w))) * S(0.62); wing.inst.append(Inst(m))
                for e in [Float(-1.05), 1.05] { let b = (m * F4(e, 0, 2.9, 1)).v3; st.glow(b, 0.55, F3(1.6, 3.6, 8) * (0.9 + 0.2 * sin(t * 50 + e))); st.bolt(b, (m * F4(e, 0, 7.5, 1)).v3, 0.13, F3(0.7, 1.9, 5)) }
                let ph = t * 2.6 + Float(w) * 0.37, n = floor(ph), a = ph - n; if s > 14 && s < 63 && hash1(n + Float(w) * 9) > 0.62 { for e in [Float(-3.1), 3.1] { let o = (m * F4(e, -0.2, -3 - a * 230, 1)).v3; st.bolt(o, o + simd_normalize(d) * 5, 0.13, F3(1.2, 4, 10)) } }
            }
            // hunters sweep past overhead; some of them lose
            for k in 0..<5 { let t0 = 20 + Float(k) * 9.1, a = s - t0; if a < 0 || a > 6 { continue }; let sd: Float = k % 2 == 0 ? 1 : -1, hit = a > 4.1
                for e in 0..<2 { let lead = -0.15 + a * 0.22 - Float(e) * 0.10; var c = path(s + lead); c.x = max(-5.2, min(5.2, c.x * 0.5 + sd * (3 - Float(e) * 5) + sin(a * 2.2))); c.y = min(12, c.y + 2.7 + 0.5 * sin(a * 3 + Float(e))); let d = path(s + lead + 0.2) - path(s + lead)
                    if !hit || e == 1 { drone.inst.append(Inst(facing(c, d, roll: 0.6 * sin(a * 2.2 + 1.5) * sd) * S(0.72))); st.glow(c + F3(0, 0, 0.6), 0.8, F3(7, 2.2, 0.4)); let ph = a * 5, n = floor(ph), b = ph - n; if hash1(n + Float(k)) > 0.4 { let o = c + simd_normalize(d) * (b * 40 + 2); st.bolt(o, o + simd_normalize(d) * 3.4, 0.14, F3(9, 2.8, 0.4)) } }
                    else { let b = a - 4.1, o = path(t0 + 4.1 + 0.75) + F3(0, 2.7, 0) - F3(0, 0, b * 38); blast(o, b / 1.7, 5.5, Float(k)); lamps.insert((o, 45, F3(30, 13, 4) * 3 * max(0, 1 - b)), at: 0) } } }
            for k in 0..<22 { let t0 = 15.5 + Float(k) * 2.2, a = (s - t0) / 1.5; if a < 0 || a > 1 { continue }; let z = path(t0 + 0.9 + 0.8 * h(k, 2)).z, o = F3(h(k, 3) > 0.5 ? 7 : -7, 2 + 10 * h(k, 4), z); blast(o, a, 3.4, Float(k) + 0.5); lamps.insert((o * F3(0.8, 1, 1), 26, F3(30, 12, 3) * 2 * (1 - a)), at: 0) }
            // the shot
            if s > 63.2 && s < 67.6 { let a = s - 63.2; for e in [Float(-0.35), 0.35] { let z = mix(path(63.2).z - 10, zE + 1.5, min(1, a / 3.0)); let o = F3(e, mix(path(63.2).y, 5, smooth(0, 2.4, a)), z); if a < 3 { st.glow(o, 1.7, F3(2.5, 6, 16)); st.glow(o, 0.6, F3(14, 16, 20)); st.bolt(o, o + F3(0, 0, 9), 0.3, F3(1.5, 4, 10)); lamps.insert((o, 30, F3(5, 12, 24) * 2), at: 0) } } }
            if s > 66.2 { let a = (s - 66.2) / 2.4; if a < 1 { for k in 0..<4 { blast(F3(Float(k) * 3 - 4.5, 6 + Float(k % 2) * 4, zE + 2), a, 10, Float(k) + 3) } } }
            if s > 12 && s < 70 { for k in 0..<70 { let c = h(k, 1), z = eye.z - 55 + (c * 60 + s * Self.V * 0.5).truncatingRemainder(dividingBy: 60), o = F3(h(k, 2) * 15 - 7.5, h(k, 3) * 13 + 0.5, z); st.bolt(o, o + F3(0, 0, 1.6), 0.012, F3(0.5, 0.65, 0.9) * 0.9) } }
        } else {
            for w in 0..<3 { let a = s - 71.5, o = F3([-1.6, 0.5, 2.1][w] * (1 + a * 0.035), [-0.5, 0.75, -0.75][w] + 0.12 * sin(t * 0.9 + Float(w) * 2), 30 - a * 2.05 + Float(w) * 3.4 - jump * 60), m = facing(o, F3(0.02, 0, -1), roll: 0.3 * sin(t * 0.6 + Float(w))) * S(0.62); if o.z > 0.4 { wing.inst.append(Inst(m)); for e in [Float(-1.05), 1.05] { st.glow((m * F4(e, 0, 3, 1)).v3, 0.5, F3(1.2, 2.8, 7)) } } }
            if boom > 0 { lamps.append((F3(0, 2, 60), 200, F3(40, 24, 12) * 3 * exp(-boom * 0.5))) }
        }
        var u = StageU(); u.sun = F4(simd_normalize(F3(0.62, 0.50, away ? -0.5 : -0.42)), 1); u.sunCol = F4(5.4, 4.7, 3.9, 0); u.skyT = F4(0.10, 0.17, 0.34, 0); u.skyH = F4(0.07, 0.10, 0.19, 0); u.gnd = F4(0.035, 0.04, 0.06, 0)
        u.fog = F4(away ? 0 : 0.0018, 0.16, 5, away ? 0 : 0.32); u.fogCol = F4(0.045, 0.075, 0.15, 170); u.misc = F4(0, -1000, away ? 0 : 1.3, 0); u.lights(lamps); st.u = u
        st.focus = eye + F3(0, 7 - eye.y, -34) + F3(0, 0, -20 * (1 - smooth(9, 13, s))); st.shadowR = (44, 190); st.shadowDepth = 700
        st.render(cmd, out, f)
    }
    private func blast(_ o: F3, _ a: Float, _ r: Float, _ seed: Float) {
        if a < 0 || a >= 1 { return }; let k = 1 - (1 - a) * (1 - a)
        for i in 0..<3 { let j = Float(i); st.glow(o + F3(hash1(seed + j) - 0.5, hash1(seed * 3 + j) - 0.4, hash1(seed * 7 + j) - 0.5) * r * 0.6 * k, r * (0.35 + 0.65 * k) * (1 - 0.2 * j), F3(3, 2.6, 2.2), kind: 1, age: min(0.99, a * (1 + 0.15 * j)), seed: seed + j) }
        st.glow(o, r * 2.2, F3(6, 2.8, 1) * pow(1 - a, 4)); for i in 0..<14 { let j = Float(i) + seed * 13, d = simd_normalize(F3(hash1(j) - 0.5, hash1(j + 5) - 0.35, hash1(j + 9) - 0.5)); let p = o + d * r * 1.9 * k * (0.5 + hash1(j + 2)); st.bolt(p, p + d * r * 0.22, 0.05, F3(9, 4, 1) * pow(1 - a, 2)) }
    }
}
