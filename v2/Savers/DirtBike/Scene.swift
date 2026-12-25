// Dirt Bike Derby: one motocross race, from the gate to the flag, afternoon into floodlit dusk. Every bike rides on simulated springs over the real ground.
import Foundation
import Metal
import simd
typealias SceneType = DirtBike

final class Course {
    let L: Line2, H: Relief; private var bumps: [(Float, Float, Float, Float)] = []       // centre, up ramp, top, height; ramps are smooth
    private var whoops: [(Float, Float)] = []; let near: Relief, along: Relief
    static let pts: [(Float, Float)] = [(0, 62), (0, 22), (0, -20), (4, -55), (26, -74), (49, -60), (52, -25), (45, 5), (56, 32), (86, 34), (100, 8), (93, -28), (106, -62), (134, -64), (146, -32), (142, 10), (139, 50), (118, 80), (84, 88), (50, 82), (22, 93), (3, 84)]
    static func hills(_ x: Float, _ z: Float) -> Float { let r = simd_length(F2((x - 72) / 1.25, z - 8)); return fb2(F2(x * 0.011 + 3, z * 0.011), 3) * 5 + 26 * smooth(95, 230, r) * (0.4 + fb2(F2(x * 0.012, z * 0.012 + 9), 4)) + 3.5 * smooth(20, -40, simd_length(F2(x - 72, z + 5)) - 20) }
    init() {
        L = Line2(Course.pts.map { F3($0.0, 0, $0.1) }, closed: true); let L = self.L, N = Int(L.length), P = (0..<N).map { L.at(Float($0)) }
        func s(_ x: Float, _ z: Float) -> Float { var b: Float = 1e9, q = 0; for i in 0..<N { let d = simd_length_squared(P[i] - F3(x, 0, z)); if d < b { b = d; q = i } }; return Float(q) }
        bumps = [(s(0, -26), 9, 9, 1.9), (s(51, -32), 6, 0, 1.1), (s(46, 4), 6, 0, 1.15), (s(97, -14), 10, 12, 2.3), (s(145, -8), 11, 14, 2.6), (s(140, 40), 6, 0, 1.0), (s(84, 88), 8, 6, 1.6)]; whoops = [(s(70, 34), 0), (s(120, -66), 0)]; let w0 = s(56, 34), w1 = s(83, 35)
        let bumps = self.bumps
        // nearest point of the track for every metre of ground
        var near0 = [F2](repeating: F2(99, 0), count: 1); _ = near0; near0 = []
        let mk = { (x: Float, z: Float) -> (Float, Float, Float) in var b: Float = 1e9, q = 0; for i in stride(from: 0, to: N, by: 3) { let d = simd_length_squared(P[i] - F3(x, 0, z)); if d < b { b = d; q = i } }; var bs = Float(q), bd = b; if b < 900 { for k in -16...16 { let u = Float(q) + Float(k) * 0.2, d = simd_length_squared(L.at(u) - F3(x, 0, z)); if d < bd { bd = d; bs = u } } }; let sd = dot(F3(x, 0, z) - L.at(bs), L.side(bs)); return (bd.squareRoot() * (sd < 0 ? -1 : 1), bs, 0) }
        near = Relief(-60, 210, -130, 150, step: 1) { mk($0, $1).0 }; along = near
        let turnAt = (0..<N).map { i -> Float in let a = L.head(Float(i) - 4), b = L.head(Float(i) + 4); var d = b - a; while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }; return d / 8 }
        H = Relief(-60, 210, -130, 150, step: 0.5) { x, z in let (d, s, _) = mk(x, z), a = abs(d); var y = Course.hills(x, z); if a > 26 { return y + 0.35 * fb2(F2(x * 0.3, z * 0.3), 3) }
            let wide: Float = 5.2 + 2.2 * (smooth(L.length - 45, L.length - 25, s) + smooth(60, 40, s)) , on = 1 - smooth(wide, wide + 5, a); y += 0.35 * fb2(F2(x * 0.3, z * 0.3), 3) * (1 - on)
            for (c, r, top, h) in bumps { var u = s - c; if u > L.length / 2 { u -= L.length }; if u < -L.length / 2 { u += L.length }; let e = top / 2; let up = pow(smooth(-e - r, -e, u), 0.9) * (1 - smooth(e, e + r * 1.25, u)); y += h * up * (1 - smooth(wide - 0.6, wide + 2.6, a)) }
            if s > w0 && s < w1 { y += 0.30 * (1 - cos((s - w0) / 4.5 * 2 * .pi)) * smooth(w0, w0 + 3, s) * (1 - smooth(w1 - 3, w1, s)) * (1 - smooth(wide - 0.5, wide + 1.5, a)) }
            let k = turnAt[min(N - 1, max(0, Int(s) % N))], out = d * (k > 0 ? 1 : -1); y += min(2.0, abs(k) * 26) * smooth(1.5, 6.4, out) * (1 - smooth(6.8, 10.5, out)); y += 0.28 * smooth(wide - 0.8, wide + 0.5, a) * (1 - smooth(wide + 0.8, wide + 3, a)); y -= 0.05 * on * (0.5 + 0.5 * sin(d * 3.1 + sin(s * 0.13) * 2)); return y }
    }
}

final class DirtBike: WorldScene {
    var C: Course!, land: [Field] = [], far: [Field] = [], still: [Field] = [], bike: RModel!, man: Human!, motos: [Moto] = [], lamps: [(F3, F3)] = [], S0: Tape<Float>!, flagm: RModel!, gate: RModel!, gateAt = matrix_identity_float4x4; let N = 9, len: Float = 178
    let tint: [F3] = [F3(0.90, 0.20, 0.02), F3(0.03, 0.16, 0.75), F3(0.85, 0.85, 0.85), F3(0.95, 0.62, 0.02), F3(0.05, 0.05, 0.06), F3(0.05, 0.45, 0.55), F3(0.42, 0.06, 0.50), F3(0.95, 0.40, 0.45), F3(0.30, 0.55, 0.05)], suit: [F3] = [F3(0.95, 0.35, 0.05), F3(0.10, 0.30, 0.95), F3(0.92, 0.92, 0.92), F3(0.95, 0.75, 0.10), F3(0.25, 0.25, 0.28), F3(0.10, 0.65, 0.75), F3(0.60, 0.20, 0.75), F3(0.95, 0.60, 0.65), F3(0.45, 0.75, 0.15)]
    override func build() throws {
        C = Course(); let H = C.H, L = C.L, near = C.near
        land = w.ground(-58, 208, -128, 148, step: 0.5, tile: 48, { H.at($0, $1) }) { p, n in let a = abs(near.at(p.x, p.z)); return (F3(0.34, 0.215, 0.125), 100, smooth(4.6, 9.5, a) * smooth(0.55, 0.8, n.y)) }
        far = w.ground(-700, 850, -760, 780, step: 14, tile: 28, { x, z in let e = max(max(-50 - x, x - 200), max(-120 - z, z - 140)); return Course.hills(x, z) + (e < 6 ? -4 : 0) + 60 * smooth(250, 700, simd_length(F2(x - 72, z - 8))) * fb2(F2(x * 0.004, z * 0.004), 3) }) { p, n in (F3(0.3, 0.2, 0.12), 100, 1) }
        bike = try w.model("bike"); man = Human(try w.model("rider")); var r = Rng(5); func up(_ x: Float, _ z: Float) -> F3 { F3(x, H.at(x, z), z) }
        func scatter(_ n: Int, _ lo: Float, _ hi: Float, _ keep: (Float, Float, Float) -> Bool = { _, _, _ in true }) -> [F3] { var o: [F3] = []; var k = 0; while o.count < n && k < n * 30 { k += 1; let x = r.f(-56, 206), z = r.f(-126, 146), a = abs(near.at(x, z)); if a > lo && a < hi && keep(x, z, a) { o.append(up(x, z)) } }; return o }
        let ga = try w.model("grassA"), da = try w.model("dryA"); ga.far = 60; da.far = 60; ga.lodAt = [6, 17]; da.lodAt = [6, 17]; ga.shadow = false; da.shadow = false
        still.append(w.scatter(ga, scatter(16000, 7.5, 30).map { T($0) * RY(r.f(0, 6.3)) * S(r.f(0.7, 1.5)) }, cell: 14)); still.append(w.scatter(da, scatter(15000, 6.0, 30).map { T($0) * RY(r.f(0, 6.3)) * S(r.f(0.7, 1.5)) }, cell: 14))
        for (m, n) in [(try w.model("oak"), 70), (try w.model("birch"), 60), (try w.model("autumn"), 40)] { m.lodAt = [3, 9]; still.append(w.scatter(m, scatter(n, 17, 60).map { T($0) * RY(r.f(0, 6.3)) * S(r.f(0.8, 1.35)) }, cell: 30)) }
        let pine = try w.model("pine"); pine.lodAt = [2.6, 8]; still.append(w.scatter(pine, scatter(260, 26, 200).map { T($0 - F3(0, 0.2, 0)) * RY(r.f(0, 6.3)) * S(r.f(0.8, 1.6)) }, cell: 40)); var fp: [M44] = []; for _ in 0..<2600 { let a = r.f(0, 6.283), d = r.f(170, 520), x = 72 + cos(a) * d, z = 8 + sin(a) * d; if x > -50 && x < 200 && z > -120 && z < 140 { continue }; fp.append(T(x, Course.hills(x, z) + 60 * smooth(250, 700, simd_length(F2(x - 72, z - 8))) * fb2(F2(x * 0.004, z * 0.004), 3) - 1.5, z) * RY(r.f(0, 6.3)) * S(r.f(1.0, 2.0))) }; still.append(w.scatter(pine, fp, cell: 90))
        for m in [try w.model("rockA"), try w.model("rockB"), try w.model("rockC")] { still.append(w.scatter(m, scatter(45, 10, 40).map { T($0) * RY(r.f(0, 6.3)) * S(r.f(0.3, 1.3)) })) }
        // trackside: bales outside the bends, fences and people where it is good to watch
        var bales: [M44] = [], fen: [M44] = [], crowd: [M44] = [], crowd2: [M44] = [], tents: [M44] = [], flags: [M44] = [], ty: [M44] = []; var s: Float = 0
        while s < L.length { var k = L.head(s + 5) - L.head(s - 5); while k > .pi { k -= 2 * .pi }; while k < -.pi { k += 2 * .pi }; k /= 10; let sd = L.side(s), p = L.at(s), o: Float = k > 0 ? 1 : -1, hd = L.head(s); let start = s < 58 || s > L.length - 42
            if abs(k) > 0.030 { let q = p + sd * o * 10.8; let y = H.at(q.x, q.z); if Int(s / 7) % 3 != 0 { bales.append(T(q.x, y - 0.04, q.z) * RY(hd + .pi / 2 + r.f(-0.08, 0.08))); if r.f(0, 1) > 0.45 { bales.append(T(q.x, y + 0.42, q.z) * RY(hd + .pi / 2 + r.f(-0.2, 0.2))) } } else { ty.append(T(q.x, y, q.z) * RY(hd + .pi / 2)) } }
            for q in [-1, 1] as [Float] where start || fb2(F2(s * 0.02, q * 5 + 2), 2) > 0.44 { let e: Float = start ? 11.5 : 13.6, a = p + sd * q * e; if abs(near.at(a.x, a.z)) > e - 1.5 { if Int(s * 0.5) % 2 == 0 && s.truncatingRemainder(dividingBy: 3.2) < 1.3 { let y = H.at(a.x, a.z); fen.append(T(a.x, y, a.z) * RY(hd + (q > 0 ? .pi / 2 : -.pi / 2))) }
                for _ in 0..<(start ? 6 : 4) { let b = p + sd * q * (e + 0.8 + abs(r.f(0, 1)) * 5) + L.dir(s) * r.f(-0.9, 0.9); if abs(near.at(b.x, b.z)) > e { let M = T(up(b.x, b.z)) * RY(hd + (q > 0 ? .pi / 2 : -.pi / 2) + r.f(-0.5, 0.5)) * S(r.f(0.92, 1.08)); if r.f(0, 1) > 0.35 { crowd.append(M) } else { crowd2.append(M) } } }
                if r.f(0, 1) > 0.90 { let b = p + sd * q * (e + 0.3); if abs(near.at(b.x, b.z)) > e - 1 { flags.append(T(up(b.x, b.z)) * RY(r.f(-0.4, 0.4))) } }; if r.f(0, 1) > 0.95 { let b = p + sd * q * (e + 9); if abs(near.at(b.x, b.z)) > 17 { tents.append(T(up(b.x, b.z)) * RY(hd + (q > 0 ? .pi / 2 : -.pi / 2))) } } } }
            s += 1.6 }
        let pal = [F3(0.9, 0.35, 0.05), F3(0.05, 0.2, 0.8), F3(0.9, 0.9, 0.9), F3(0.95, 0.7, 0.05), F3(0.1, 0.1, 0.12), F3(0.1, 0.55, 0.7), F3(0.6, 0.6, 0.62), F3(0.55, 0.12, 0.1)]; func pc(_ i: Int, _ b: Float) -> F4 { F4(b + hash1(Float(i) * 1.7) * 9.9, pick(pal, hash1(Float(i) * 3.1 + b)).x, pick(pal, hash1(Float(i) * 3.1 + b)).y, pick(pal, hash1(Float(i) * 3.1 + b)).z) }
        let fa = try w.model("fan"), fb = try w.model("fanB"); fa.lodAt = [4, 11]; fb.lodAt = [4, 11]; still.append(w.scatter(fa, crowd, cell: 16) { pc($0, 10) }); still.append(w.scatter(fb, crowd2, cell: 16) { pc($0, 10) }); still.append(w.scatter(try w.model("hay"), bales)); still.append(w.scatter(try w.model("tyres"), ty)); still.append(w.scatter(try w.model("fence"), fen, cell: 24) { pc($0 / 3, 0) }); still.append(w.scatter(try w.model("tent"), tents) { pc($0, 0) }); flagm = try w.model("flag"); still.append(w.scatter(flagm, flags) { pc($0, 20) })
        func over(_ s: Float) -> M44 { let p = L.at(s); return T(p.x, H.at(p.x, p.z), p.z) * RY(L.head(s)) }; gateAt = over(12); still.append(w.scatter(try w.model("arch"), [over(38), over(L.length * 0.62)]) { [F4(0, 0.95, 0.42, 0.03), F4(0, 0.04, 0.22, 0.85)][$0] }); gate = try w.model("gate")
        var tw: [M44] = []; for (x, z) in [(22, 40), (-16, -10), (28, -40), (72, 8), (74, -52), (120, 2), (118, -38), (122, 44), (64, 66), (166, -40)] as [(Float, Float)] { let to = L.at(Course.pts.enumerated().min { hypot($0.element.0 - x, $0.element.1 - z) < hypot($1.element.0 - x, $1.element.1 - z) }.map { Float($0.offset) / Float(Course.pts.count) * L.length } ?? 0); let p = up(x, z), d = to - p; tw.append(T(p) * RY(atan2(-d.x, -d.z))); lamps.append((p + F3(0, 16, 0), simd_normalize(F3(to.x, H.at(to.x, to.z), to.z) - p - F3(0, 16, 0)))) }; still.append(w.scatter(try w.model("tower"), tw))
        race(); look.bloom = 0.085; story()
    }
    func race() {
        let L = C.L, H = C.H, n = Int(L.length), ds = L.length / Float(n); var v = (0..<n).map { i -> Float in var k = L.head(Float(i) * ds + 4) - L.head(Float(i) * ds - 4); while k > .pi { k -= 2 * .pi }; while k < -.pi { k += 2 * .pi }; return min(17.5, (10.5 / max(1e-3, abs(k) / 8)).squareRoot()) }
        for _ in 0..<2 { for i in 0..<2 * n { let a = i % n, b = (i + 1) % n; v[b] = min(v[b], (v[a] * v[a] + 2 * 6.0 * ds).squareRoot()) }; for i in (0..<2 * n).reversed() { let a = i % n, b = (i + 1) % n; v[a] = min(v[a], (v[b] * v[b] + 2 * 6.5 * ds).squareRoot()) } }
        var s: Float = 11, u: Float = 0; S0 = Tape(len + 20) { t in if t > 6 { let i = Int(s / ds) % n, tgt = v[i]; u += max(-9, min(6.5, (tgt - u) * 5)) / 120; s += u / 120 }; return s }; let S0 = self.S0!
        func smo(_ t: Float) -> Float { let x = max(0, t) * 120, i = Int(x), a = S0.v[min(i, S0.v.count - 1)], b = S0.v[min(i + 1, S0.v.count - 1)]; return mix(a, b, x - Float(i)) }
        var out = [Moto?](repeating: nil, count: N); let N = self.N, len = self.len; out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let q = b.baseAddress!; DispatchQueue.concurrentPerform(iterations: N) { i in let fi = Float(i), lane0 = -6.4 + 1.6 * fi, grp: Float = i % 2 == 0 ? -1 : 1, rank = Float(i / 2)
            func pos(_ t: Float) -> F3 { let go = smooth(8, 18, t), slot = [0, 1, 2, 3, 4] as [Float]; let gap = 0.62 * slot[Int(rank)] + (grp > 0 ? 0.30 + 0.9 * sin(t * 0.075 + 0.6) : 0) + 0.05 * wob(t * 0.3, fi) + 0.12; let s = smo(t - gap * go * smooth(6, 7, t)); let race = grp * 1.75 + 0.65 * wob(s * 0.02, fi + 4), ln = mix(lane0, race, smooth(7.5, 15, t)); return L.at(s) + L.side(s) * ln }
            let line: (Float) -> (F3, Float) = { t in let p = pos(t), a = pos(t - 0.05), b = pos(t + 0.05), d = b - a; let l = simd_length(d); let s = smo(t); return (p, l > 0.004 ? atan2(-d.x, -d.z) : L.head(s)) }
            q[i] = Moto(dur: len + 8, seed: fi * 0.1, whip: [0.7, -0.5, 0.2, 0.9, -0.8, 0.3, -0.3, 0.6, -0.6][i], line: line) { H.at($0, $1) } } }; motos = out.map { $0! }
    }
    /// The whole field at race time t; dust, clods and engine heat
    func field(_ T0: Float, dust: Float = 1) {
        w.show(land); w.show(far); w.show(still); w.put(gate, gateAt * T(0, -2 * smooth(9, 10, T0), 0) * RX(-1.25 * smooth(5.95, 6.12, T0)))
        for (i, m) in motos.enumerated() { let idle = 1 - smooth(5.5, 7, T0); m.put(w, bike, man, T0, tint: tint[i], suit: suit[i]) { [unowned self] p, _ in if idle > 0 { let rv = sin(T0 * 3 + Float(i) * 2) ; p.r[man.head] = p.r[man.head] * qy(0.25 * idle * wob(T0 * 0.8, Float(i))) * qx(0.03 * rv * idle) }; if T0 > 171 && i == 0 { p.r[man.chest] = p.r[man.chest] * qx(0.2) } }
            let e = Float(i); func em(_ t: Float) -> (F3, F3, Float) { let q = max(0, min(t, len + 6)); let (p, _, v) = m.contact(q); let s = m.ride.at(q), sp = simd_length(v), g = H(p.x, p.z), ground = 1 - smooth(0.02, 0.3, p.y - g), a = m.contact(min(q + 0.1, len + 6)).2, acc = max(0, (simd_length(a) - sp) / 0.1), turnV = abs(m.lean.at(q)); _ = s; return (F3(p.x, g + 0.05, p.z), v, t < 6 ? 0 : ground * min(1, sp / 7) * (0.30 + 0.09 * acc + 0.9 * turnV)) }
            if dust > 0 { Trail(rate: 15, life: 2.4, size: F2(0.25, 1.9), color: F3(0.46, 0.33, 0.22), alpha: 0.34 * dust, rise: 0.35, drag: 0.30, spread: 0.35).draw(w, T0, seed: e, em) }
            Trail.clods(w, T0, seed: e, rate: 80, size: 0.028) { t in let (p, v, s) = em(t); let l = simd_length(v); return (p, l > 0.1 ? v * (-3.2 / max(l, 1)) + F3(0, 1.6, 0) : F3(), min(1, s * 1.1)) } }
        if T0 < 172 { let f = lightsOn; if f > 0 { for (p, d) in lamps.sorted(by: { simd_length($0.0 - w.f.eye.v3) < simd_length($1.0 - w.f.eye.v3) }).prefix(7) { w.lamp(p, 85, F3(1.0, 0.90, 0.74) * 6.5 * f, size: 16, dir: d, cone: 1.0); w.glow(p, 2.6, F3(1.0, 0.9, 0.7) * 1.6 * f) } } }
    }
    func H(_ x: Float, _ z: Float) -> Float { C.H.at(x, z) }
    func clear(_ c: Cam, _ h: Float = 0.45) -> Cam { var c = c; c.eye.y = max(c.eye.y, H(c.eye.x, c.eye.z) + h); return c }
    func P(_ i: Int, _ t: Float) -> F3 { motos[i].ride.body(t).0.pos }
    func fwd(_ i: Int, _ t: Float) -> F3 { let a = P(i, max(0, t - 0.5)), b = P(i, t + 0.5), d = F3(b.x - a.x, 0, b.z - a.z); return simd_length(d) > 0.05 ? simd_normalize(d) : -motos[i].ride.body(t).0.columns.2.v3 }
    func mid(_ t: Float, _ ids: [Int]) -> F3 { ids.reduce(F3()) { $0 + P($1, t) } / Float(ids.count) }
    var lightsOn: Float = 0, hour: Float = 0
    /// When rider i passes the place on the track nearest (x, z), after a moment
    func pass(_ i: Int, _ x: Float, _ z: Float, _ after: Float) -> Float { var b: Float = 1e9, r = after; var t = after; while t < after + 48 { let p = P(i, t), d = hypot(p.x - x, p.z - z); if d < b - 0.01 { b = d; r = t }; t += 0.05 }; return r }
    override func setup(_ t: Float) {
        // hour 0 bright afternoon, 1 golden, 2 dusk
        let h = hour, g = smooth(0, 1, h), d = smooth(1, 2, h); w.u.sun = F4(simd_normalize(F3(mix(0.55, 0.85, g), mix(mix(0.62, 0.20, g), 0.07, d), mix(0.45, 0.25, g))), 0); let sc = mix(mix(F3(3.3, 2.9, 2.35), F3(3.9, 2.25, 1.05), g), F3(0.55, 0.22, 0.12), d); w.u.sunCol = F4(sc, 0)
        w.u.w0 = F4(mix(mix(F3(0.10, 0.24, 0.62), F3(0.13, 0.21, 0.46), g), F3(0.018, 0.030, 0.085), d), 0); w.u.w1 = F4(mix(mix(F3(0.56, 0.66, 0.80), F3(0.82, 0.55, 0.34), g), F3(0.30, 0.12, 0.10), d), mix(0.46, 0.52, g)); w.u.skyT = F4(mix(mix(F3(0.30, 0.42, 0.66), F3(0.28, 0.32, 0.46), g), F3(0.05, 0.06, 0.12), d), 0); w.u.skyH = F4(mix(mix(F3(0.42, 0.45, 0.48), F3(0.46, 0.34, 0.25), g), F3(0.10, 0.06, 0.07), d), 0); w.u.gnd = F4(mix(F3(0.17, 0.12, 0.08), F3(0.04, 0.03, 0.03), d), 0)
        w.u.fog = F4(mix(0.0012, 0.0019, g), 0.03, 0, mix(0.30, 0.38, g)); w.u.fogCol = F4(mix(mix(F3(0.50, 0.58, 0.70), F3(0.72, 0.50, 0.33), g), F3(0.14, 0.075, 0.08), d), 160); w.u.w3 = F4(0.36, 0.25, 0.16, 0); w.u.mb = F4(0.40, 0.35, 0, 0.32); w.radii = (13, 48, 230); w.u.misc.z = 0.55; exposure = mix(mix(0.92, 0.95, g), 1.25, d); lightsOn = smooth(1.3, 1.8, h)
    }
    /// Sets the time of day, then draws the race
    func at(_ h: Float, _ T0: Float, dust: Float = 1) { hour = h; let k = w.pass; _ = k; setup(0); field(T0, dust: dust) }
    func story() {
        func follow(_ i: Int, _ t: Float, back: Float, up: Float, side: Float, ahead: Float = 4, fov: Float = 0.8) -> Cam { let p = P(i, t), q = P(i, t - 0.12), f = fwd(i, t), s = F3(-f.z, 0, f.x); return clear(Cam(eye: F3(q.x, mix(H(q.x, q.z) + 0.34, q.y, 0.45), q.z) - f * back + F3(0, up, 0) + s * side, look: p + f * ahead + F3(0, 0.75, 0), fov: fov)) }
        let j1 = pass(3, 97, -14, 30) - 1.7, j2 = pass(0, 145, -8, 78) - 2.0, j3 = pass(1, 0, -26, 135) - 1.9, fin = pass(0, C.L.at(38).x, C.L.at(38).z, 138) - 4.2
        acts = [
            Act(16.5, fade: 1.0) { [unowned self] s in at(0, s * 0.55, dust: 1); let g = C.L.at(12), k = smooth(0, 1, s / 17), a = Cam(eye: F3(g.x - 34, 20, g.z - 44), look: F3(g.x + 14, 5, g.z - 6), fov: 0.72), b = Cam(eye: F3(g.x - 5.5, H(g.x, g.z) + 1.5, g.z - 9.5), look: F3(g.x + 1.5, H(g.x, g.z) + 1.0, g.z + 3), fov: 0.62); let e = k * k * (3 - 2 * k); var c = Cam.lerp(a, b, e); c.eye.y += 3 * sin(.pi * e); return clear(c, 0.7) },
            Act(8.5) { [unowned self] s in let t = 5.2 + s; at(0, t); let g = C.L.at(12); w.u.dof = F4(4, 0.6, 0, 0); let p = P(4, t); return clear(Cam(eye: F3(g.x + 4.6, H(g.x, g.z) + 0.55, g.z - 7), look: mix(F3(g.x - 1.5, H(g.x, g.z) + 0.8, g.z), F3(p.x, p.y + 0.4, p.z), 0.55 * smooth(0.8, 2.6, s)), fov: 0.86).shake(s, 0.004)) },
            Act(17) { [unowned self] s in let t = 13.2 + s; at(0, t); let c = mid(t, [0, 1, 2, 3, 4, 5]), f = nlerp(fwd(0, t - 0.8), fwd(4, t), 0.5); let a = follow(8, t, back: 6.5, up: 2.3, side: 1.2, ahead: 9, fov: 0.95), b = Cam(eye: c - f * 17 + F3(0, 11, 0) + F3(f.z, 0, -f.x) * 7, look: c + F3(0, 0.6, 0), fov: 0.72); return Cam.lerp(a, clear(b, 3), smooth(8, 14, s)) },
            Act(13) { [unowned self] s in let t = j1 + s * 0.42; at(0.25, t); w.u.mb.x = 0.6; return jump(3, 97, -14, t, s) },
            Act(19) { [unowned self] s in let t = 40 + s; at(0.45, t); return follow(5, t, back: 2.9, up: 1.05, side: 0.55 * sin(s * 0.25), ahead: 7, fov: 1.02).shake(t, 0.006) },
            Act(15) { [unowned self] s in let t = 62.0 + s; at(0.65, t); let c = mid(t, [2, 3, 4]), f = fwd(3, t), sd = F3(-f.z, 0, f.x); return clear(Cam(eye: c - sd * mix(6.5, 4.6, s / 15) + f * 2.6 + F3(0, 0.75, 0), look: c + f * 0.4 + F3(0, 0.55, 0), fov: 0.78).shake(t, 0.005), 0.5) },
            Act(10.5) { [unowned self] s in let t = j2 + s * 0.5; at(0.95, t); w.u.mb.x = 0.6; return jump(0, 145, -8, t, s) },
            Act(20) { [unowned self] s in let t = 94 + s; at(1.05, t, dust: 1.25); let i = 1, p = P(i, t), f = fwd(i, t), sd = F3(-f.z, 0, f.x); let k = smooth(8, 12, s); return clear(Cam(eye: p + f * mix(4.2, 2.6, k) + sd * mix(-1.6, 2.2, k) + F3(0, 0.55, 0), look: p - f * 1.5 + F3(0, 0.62, 0), fov: 0.92).shake(t, 0.006), 0.4) },
            Act(17) { [unowned self] s in let t = 118 + s; at(1.25, t, dust: 1.2); let c = mid(t, [0, 1, 2, 3]), a = s * 0.10 + 2.2; return clear(Cam(eye: c + F3(cos(a) * 17, 7.5, sin(a) * 17), look: c + F3(0, 0.4, 0), fov: 0.62), 4) },
            Act(17) { [unowned self] s in let t = 138 + s * 0.8; at(1.75, t); return follow(3, t, back: 4.2, up: 1.5, side: -0.9, ahead: 6, fov: 0.95).shake(t, 0.005) },
            Act(11.5) { [unowned self] s in let t = j3 + 1.4 + s * 0.5; at(1.9, t); w.u.mb.x = 0.8; return jump(1, 0, -26, t, s) },
            Act(17) { [unowned self] s in let t = fin + s * 0.8; at(2.0, t); finish(t - fin); let i = 0, p = P(i, t), f = fwd(i, t), sd = F3(-f.z, 0, f.x), a = Cam(eye: p + f * 6.5 + sd * 2.4 + F3(0, 1.0, 0), look: p + F3(0, 0.75, 0), fov: 0.7), b = Cam(eye: p + f * 13 - sd * 8 + F3(0, 6, 0), look: p + F3(0, 3.4, 0), fov: 0.95); return clear(Cam.lerp(a, b, smooth(7, 15, s)), 0.6) },
        ]
    }
    func jump(_ i: Int, _ x: Float, _ z: Float, _ t: Float, _ s: Float) -> Cam {
        var b: Float = 1e9, at: Float = 0; for k in 0..<Int(C.L.length) { let d = simd_length(C.L.at(Float(k)) - F3(x, 0, z)); if d < b { b = d; at = Float(k) } }; let L = C.L, q = L.at(at + 9), sd = L.side(at + 9), g = H(q.x, q.z), p = P(i, t); let e = q + sd * 8.6 + L.dir(at) * 10; w.u.dof = F4(9, 0.45, 0, 0); let near = mix(p, F3(q.x, g + 1.9, q.z), 0.40); return clear(Cam(eye: F3(e.x, g + 1.7, e.z), look: near + F3(0, 0.5, 0), fov: 0.86).shake(s, 0.003), 0.6)
    }
    func finish(_ t: Float) { if w.pass == 0 { return }; for k in 0..<9 { let b = 4.2 + Float(k) * 1.2 + hash1(Float(k)) * 0.8, a = t - b; if a < 0 || a > 2.6 { continue }; let g = C.L.at(38 + Float(k % 4) * 14), c = F3(g.x + (hash1(Float(k) * 3) - 0.5) * 70, 34 + 16 * hash1(Float(k) * 7), g.z - 30 - 40 * hash1(Float(k) * 5)), col = pick([F3(1, 0.5, 0.12), F3(0.2, 0.5, 1), F3(1, 0.85, 0.5)], hash1(Float(k) * 9)); let e = 1 - exp(-a * 2.4), f = pow(max(0, 1 - a / 2.6), 1.6); w.lamp(c, 120, col * 5 * f * exp(-a * 3), size: 30); for j in 0..<90 { let u = Float(j) + 0.5, y = 1 - 2 * u / 90, r = (1 - y * y).squareRoot(), an = u * 2.39996, d = F3(cos(an) * r, y, sin(an) * r); let p = c + d * 13 * e * (0.85 + 0.3 * hash1(u)) + F3(0, -2.4 * a * a, 0), p2 = c + d * 13 * (1 - exp(-(a - 0.09) * 2.4)) * (0.85 + 0.3 * hash1(u)) + F3(0, -2.4 * (a - 0.09) * (a - 0.09), 0); w.bolt(p2, p, 0.09, col * 5 * f * (0.6 + 0.4 * sin(u * 9 + t * 30 * smooth(1, 2, a)))) } } }
}
