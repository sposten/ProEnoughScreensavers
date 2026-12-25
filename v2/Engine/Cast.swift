// Cast: vehicles and people put together from their parts. A Bike or Truck reads its Ride and moves every joint; the rider hangs on by hands and feet.
import Foundation
import simd

/// A grid of heights, filled on all cores, read smoothly
final class Relief { let x0: Float, z0: Float, s: Float, nx: Int, nz: Int; private var y: [Float]
    init(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, step: Float, _ h: @escaping (Float, Float) -> Float) { self.x0 = x0; self.z0 = z0; s = step; nx = Int((x1 - x0) / step) + 1; nz = Int((z1 - z0) / step) + 1; y = [Float](repeating: 0, count: nx * nz); let w = nx, n = nz; y.withUnsafeMutableBufferPointer { p in let b = p.baseAddress!; nonisolated(unsafe) let q = b; DispatchQueue.concurrentPerform(iterations: n) { j in for i in 0..<w { q[j * w + i] = h(x0 + Float(i) * step, z0 + Float(j) * step) } } } }
    func at(_ x: Float, _ z: Float) -> Float { let u = min(max((x - x0) / s, 1), Float(nx) - 3), v = min(max((z - z0) / s, 1), Float(nz) - 3), i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j); func c(_ p: Float, _ q: Float, _ r: Float, _ t: Float, _ k: Float) -> Float { q + 0.5 * k * (r - p + k * (2 * p - 5 * q + 4 * r - t + k * (3 * (q - r) + t - p))) }
        return y.withUnsafeBufferPointer { y in func row(_ d: Int) -> Float { let o = (j + d) * nx + i; return c(y[o - 1], y[o], y[o + 1], y[o + 2], a) }; return c(row(-1), row(0), row(1), row(2), b) } }
    func normal(_ x: Float, _ z: Float, _ e: Float = 0.3) -> F3 { simd_normalize(F3(at(x - e, z) - at(x + e, z), 2 * e, at(x, z - e) - at(x, z + e))) }
}

/// One bike and its rider over a clip
final class Moto {
    static let spec = Ride.Spec(base: 1.49, track: 0, wheel: 0.342, travel: 0.30, k: 62, c: 7.5, air: 0.9, height: 0.55)
    static let ax = simd_normalize(F3(0, cos(0.4625), sin(0.4625)))
    let ride: Ride, lean: Tape<Float>, stand: Tape<Float>, sq: Tape<F2>, seed: Float, whip: Float
    init(dur: Float, seed: Float, whip: Float = 0, line: @escaping (Float) -> (F3, Float), ground: @escaping (Float, Float) -> Float) {
        self.seed = seed; self.whip = whip; let r = Ride(Moto.spec, dur: dur, line: line, ground: ground); ride = r
        var l: Float = 0, lv: Float = 0, x: Float = 0, v: Float = 0, sd: Float = 0, pz: Float = 0, vz: Float = 0; let h: Float = 1 / 120
        lean = Tape(dur) { t in let a = Ride.lateral(line, t + 0.10), g = max(-0.95, min(0.95, atan(a / 9.8))) * (1 - r.at(t).air * 0.8); if t == 0 { l = g }; lv += ((g - l) * 90 - lv * 17) * h; l += lv * h; return l }
        // legs as springs: the hips keep their own momentum
        var py = r.at(0).vy; sq = Tape(dur) { t in let s = r.at(t), a = max(-60, min(60, (s.vy - py) / h)); py = s.vy; v += (-x * 110 - v * 13 - a * 0.85) * h; x += v * h; x = max(-0.30, min(0.16, x)); let p0 = line(max(0, t - 0.08)).0, p1 = line(t).0, p2 = line(t + 0.08).0, al = (simd_length(p2 - p1) - simd_length(p1 - p0)) / 0.0064; vz += (al * 0.9 - pz * 80 - vz * 14) * h; pz += vz * h; return F2(x, max(-0.16, min(0.16, pz))) }
        stand = Tape(dur) { t in var rough: Float = 0; for k in 0..<6 { let q = r.at(t + Float(k) * 0.12 - 0.2); rough = max(rough, abs(q.vy) * 0.28 + q.air) }; sd += (min(1, max(0, rough)) - sd) * h * 6; return sd }
    }
    /// extra: where the rider may look or gesture. slip: a rear end stepping out in corners.
    func put(_ w: World, _ bike: RModel, _ man: Human, _ t: Float, tint: F3, suit: F3, gesture: ((inout Pose, M44) -> Void)? = nil) {
        let (M0, s) = ride.body(t), ln = lean.at(t), R = Moto.spec.wheel, B = w.pass, st = ride.steer(t); _ = B
        let air = smooth(0.25, 1, s.air), wp = whip * air * sin(min(1, s.air) * 1.6), slide = -ln * 0.16 * (1 - s.air); let M = M0 * T(0, -R, 0) * RZ(-ln - wp * 0.55) * RY(slide + wp * 0.45) * T(0, R, 0)
        var p = Pose(bike); let hf = (ride.hub(s, 0) + ride.hub(s, 1)) / 2, hr = (ride.hub(s, 2) + ride.hub(s, 3)) / 2; let sd = -st * 1.1 + ln * 0.10 + wp * 0.35
        p["steer"] = q(sd, Moto.ax); p.off[bike.b("slider")] = Moto.ax * (hf / Moto.ax.y); p["wheelF"] = qx(-s.spin); let arm = bike.bind[bike.b("wheelR")] - bike.bind[bike.b("swing")]; let sw = asin(max(-0.6, min(0.6, (hr - 0.06 - 0) / arm.z))) - atan2(-0.06, arm.z); p["swing"] = qx(-sw); p["wheelR"] = qx(-s.spin * 1.01 + sw); p.solve()
        do { let u = bike.b("shockU"), l = bike.b("shockL"), a = p.g[u].pos, b = p.g[l].pos, rd = bike.bind[l] - bike.bind[u], r = turn(rd, F3(1, 0, 0), b - a, F3(1, 0, 0)); p.g[u] = M44(r, a); p.g[l] = M44(r, b) }
        w.put(bike, M, a: F4(seed, tint.x, tint.y, tint.z), pose: p)
        // rider, posed in the frame of the bike
        let k = stand.at(t), z = sq.at(t), up = k; var o = Pose(man.m); let hipRest = man.m.bind[man.hips]; let hip = F3(ln * 0.05, mix(0.755, 0.90, up) + z.x, mix(0.10, 0.27, up) + z.y * 0.8 + 0.10 * air), fold = mix(0.66, 1.16, up) - z.y * 1.2 - 0.12 * air + max(0, -z.x) * 1.1, ct = ln * 0.52 + wp * 0.4
        o.off[man.hips] = hip - hipRest; o.r[man.hips] = qz(ct * 0.45) * qx(-fold * 0.62) * qy(-ln * 0.2); o.r[man.spine] = qz(ct * 0.3) * qx(-fold * 0.30); o.r[man.chest] = qz(ct * 0.25) * qx(-fold * 0.16 + 0.02 * wob(t * 3, seed)); o.r[man.neck] = qx(fold * 0.45) * qz(-ct * 0.2) * qy(-st * 0.7 + ln * -0.25); o.r[man.head] = qx(fold * 0.50 - s.pitch * 0.4) * qz(ln * 0.35) * qy(-st * 0.8 - ln * 0.3 + 0.10 * wob(t * 0.9, seed + 2)); gesture?(&o, M); o.solve()
        func off(_ sg: Float) -> Float { smooth(0.42, 0.72, ln * sg) * (1 - s.air) }; func grip(_ sg: Float) -> (F3, simd_float3x3) { let S = p.g[bike.b("steer")], g = S * F4((F3(sg * 0.345, 0.115, -0.6075) + Moto.ax * 0.72) - bike.bind[bike.b("steer")], 1), H = S.rot3 * simd_float3x3(F3(0, sg * 0.94, -sg * 0.35), F3(0, 0.35, 0.94), F3(sg, 0, 0)); return (g.v3 - H * F3(-sg * 0.034, -0.098, 0.004), H) }
        man.settle(&o, feet: [Float(-1), 1].map { sg in let k = off(sg), H = o.g[man.legs[sg < 0 ? 0 : 1].a].pos, pg = F3(sg * 0.165, 0.092, 0.150); return k > 0.98 ? nil : mix(pg, H, k) }, hands: [grip(-1).0, grip(1).0])
        for i in 0...1 { let sg: Float = i == 0 ? -1 : 1; let S = p.g[bike.b("steer")], g = S * F4((F3(sg * 0.345, 0.115, -0.6075) + Moto.ax * 0.72) - bike.bind[bike.b("steer")], 1); let H = S.rot3 * simd_float3x3(F3(0, sg * 0.94, -sg * 0.35), F3(0, 0.35, 0.94), F3(sg, 0, 0)); let wr = g.v3 - H * F3(-sg * 0.034, -0.098, 0.004); man.hand(&o, i, wr, pole: F3(sg * 0.85, -0.18 + 0.12 * up, 0.42), end: H)
            // inside foot comes off the peg in tight corners
            let out = smooth(0.42, 0.72, -ln * sg * -1) * (1 - s.air), pg = F3(sg * 0.165, 0.092, 0.150), ot = F3(sg * 0.46, 0.05, -0.34); let e = simd_float3x3(qy(-sg * (0.10 + 0.25 * out)) * qx(mix(-0.10, 0.10, out))); let hj = o.g[man.legs[i].a].pos, od = ot - hj, ft = mix(pg, hj + simd_normalize(od) * min(simd_length(od), man.legLen * 0.95), out); man.foot(&o, i, ft, pole: simd_normalize(F3(sg * mix(0.30, 0.7, out), 0.35, -1)), end: e) }
        w.put(man.m, M, a: F4(seed, suit.x, suit.y, suit.z), pose: o)
    }
    func contact(_ t: Float, rear: Bool = true) -> (F3, F3, F3) { let (M, s) = ride.body(t), a = M.pt(F3(0, -Moto.spec.wheel, rear ? 0.745 : -0.745)); _ = s; let b = ride.line(t + 0.02).0 - ride.line(max(0, t - 0.02)).0; return (a, M.dir(F3(0, 0, -1)), F3(b.x, 0, b.z) / 0.04) }
}

/// A monster truck: chassis, axles on links, telescoping dampers, steering on both ends
final class Truck {
    static let spec = Ride.Spec(base: 3.35, track: 2.45, wheel: 0.84, travel: 0.62, k: 34, c: 5.2, air: 0.45, height: 1.15, inertia: F2(0.40, 0.42))
    let ride: Ride, lean: Tape<F2>
    init(dur: Float, line: @escaping (Float) -> (F3, Float), ground: @escaping (Float, Float) -> Float, kick: ((Float, inout Float, inout Float) -> Void)? = nil) { let r = Ride(Truck.spec, dur: dur, line: line, ground: ground, kick: kick); ride = r; var a = F2(), v = F2(); lean = Tape(dur) { t in let lat = Ride.lateral(line, t), p0 = line(max(0, t - 0.1)).0, p1 = line(t).0, p2 = line(t + 0.1).0, ac = (simd_length(p2 - p1) - simd_length(p1 - p0)) / 0.01; let g = F2(max(-0.22, min(0.22, -lat * 0.022)), max(-0.14, min(0.14, ac * 0.014))) * (1 - r.at(t).air); v += ((g - a) * 38 - v * 6.5) / 120; a += v / 120; return a } }
    /// Returns the chassis matrix. extra: added turn in the air (flips), about the centre of mass.
    @discardableResult func put(_ w: World, _ ch: RModel, _ body: RModel, _ t: Float, tint: F3, flip: Float = 0, twist: Float = 0, stand: Float = 0) -> M44 {
        let (M1, s) = ride.body(t), M0 = M1 * T(0, -0.84, 1.675) * RX(stand) * T(0, 0.84, -1.675) * T(0, 0.8, 0) * RX(flip) * RZ(twist) * T(0, -0.8, 0); var p = Pose(ch); let l = lean.at(t), st = ride.steer(t); p["chassis"] = qx(l.y) * qz(l.x); p.solve()
        for (e, i) in [("F", 0), ("R", 2)] { let a = ch.b("axle" + e), yl = ride.hub(s, i), yr = ride.hub(s, i + 1), b = ch.bind[a]; p.g[a] = T(b.x, (yl + yr) / 2, b.z) * M44(qz(atan2(yr - yl, Truck.spec.track))); for j in 0..<ch.names.count where j != a && p.child(j, of: a) { let nm = ch.names[j]; if nm.hasPrefix("hub") { p.r[j] = qy((e == "F" ? 1 : -0.55) * st) }; if nm.hasPrefix("wheel") { p.r[j] = qx(-s.spin) }; p.local(j) } }
        let C = p.g[ch.b("chassis")]; for e in ["F", "R"] { for n in ["L", "R"] { for z in ["a", "b"] { let u = ch.b("up" + n + e + z), d = ch.b("lo" + n + e + z), a = p.g[u].pos, b = p.g[d].pos, r = turn(ch.bind[d] - ch.bind[u], F3(1, 0, 0), b - a, C.dir(F3(1, 0, 0))); p.g[u] = M44(r, a); p.g[d] = M44(r, b) }
                let k = ch.b("link" + n + e), a = p.g[k].pos, end = (p.g[ch.b("axle" + e)] * F4(F3(n == "L" ? -0.44 : 0.44, -0.03, 0), 1)).v3; p.g[k] = M44(turn(F3((n == "L" ? -1 : 1) * 0.08, -0.39, ch.bind[ch.b("axle" + e)].z * 0.69), F3(1, 0, 0), end - a, F3(1, 0, 0)), a) }
            let k = ch.b("shaft" + e), a = p.g[k].pos, z = ch.bind[ch.b("axle" + e)].z, end = (p.g[ch.b("axle" + e)] * F4(0, 0.03, -0.38 * (z > 0 ? 1 : -1), 1)).v3; p.g[k] = M44(turn(F3(0, -0.48, z * 0.69), F3(1, 0, 0), end - a, F3(1, 0, 0)), a) }
        w.put(ch, M0, a: F4(0, tint.x, tint.y, tint.z), pose: p); let X = M0 * C * T(-ch.bind[ch.b("chassis")]); w.put(body, X, a: F4()); return X
    }
    func contact(_ i: Int, _ t: Float) -> F3 { let (M, s) = ride.body(t), o = Ride.pads(Truck.spec)[i]; return M.pt(F3(o.x, ride.hub(s, i) - Truck.spec.wheel, -o.y)) }
}

/// Dust and clods thrown up along a remembered path. Everything is a function of time: a puff born at time b looks the same whenever it is drawn.
struct Trail {
    var rate: Float = 26, life: Float = 2.2, size: F2 = F2(0.35, 2.2), color = F3(0.45, 0.33, 0.22), alpha: Float = 0.5, rise: Float = 0.5, drag: Float = 0.25, spread: Float = 0.5, wind = F3(0.6, 0, 0.3)
    /// emit: birth time -> (place, ground speed, strength)
    func draw(_ w: World, _ t: Float, seed: Float, _ emit: (Float) -> (F3, F3, Float)) { if w.pass == 0 { return }; let k1 = Int(floor(t * rate)), n = Int(life * rate); for k in max(0, k1 - n)...max(0, k1) { let h = hash1(Float(k) * 1.13 + seed * 17), h2 = hash1(Float(k) * 2.71 + seed * 5), b = (Float(k) + h * 0.9) / rate, a = t - b; if a < 0 || a > life { continue }; let (p, v, s) = emit(b); if s < 0.02 { continue }; let u = a / life, e = 1 - exp(-a * 2.2), q = p + v * drag * e + F3(h - 0.5, 0.25 + 0.5 * h2, h2 - 0.5) * spread * (0.3 + e * 1.6) + F3(0, rise * a * (0.6 + h), 0) + wind * a
            w.puff(q, mix(size.x, size.y, pow(u, 0.6)) * (0.7 + 0.6 * h2), color, alpha * s * smooth(0, 0.06, u) * pow(1 - u, 1.4), seed: h, spin: h2 * 6 + a * (h - 0.5) * 0.6, age: u * 0.8) } }
    static func clods(_ w: World, _ t: Float, seed: Float, rate: Float = 90, life: Float = 0.9, color: F3 = F3(0.20, 0.13, 0.08), size: Float = 0.03, _ emit: (Float) -> (F3, F3, Float)) { if w.pass == 0 { return }; let k1 = Int(floor(t * rate)); for k in max(0, k1 - Int(life * rate))...max(0, k1) { let h = hash1(Float(k) * 1.91 + seed * 13), h2 = hash1(Float(k) * 3.17 + seed * 7), h3 = hash1(Float(k) * 0.77 + seed * 3), b = (Float(k) + h) / rate, a = t - b; if a < 0 || a > life { continue }; let (p, v, s) = emit(b); if s < h3 { continue }; let q = p + v * a * (0.6 + 0.8 * h) + F3(h2 - 0.5, 0, h3 - 0.5) * a * 2.2 + F3(0, (1.5 + 3 * h3) * a - 4.9 * a * a, 0); if q.y < p.y - 0.3 && a > 0.2 { continue }; w.puff(q, size * (0.5 + 1.6 * h2 * h2), color * (0.7 + 0.6 * h), smooth(life, life * 0.8, a), kind: 1, seed: h) } }
}
func fb2(_ p: F2, _ n: Int) -> Float { fb2(p.x, p.y, n) }
/// Follows a drawn line at given speeds. v: (time, speed) keys. Works backwards from nothing: place and heading at any time.
final class Drive { let L: Line2, s: Tape<Float>, s0: Float
    init(_ pts: [(Float, Float)], closed: Bool = false, from s0: Float = 0, dur: Float, _ v: [[Float]]) { L = Line2(pts.map { F3($0.0, 0, $0.1) }, closed: closed); self.s0 = s0; var x = s0; s = Tape(dur + 2) { t in let r = x; x += path(v, t)[0] / 120; return r } }
    func S(_ t: Float) -> Float { let x = max(0, t) * 120, i = Int(x), n = s.v.count - 1; return mix(s.v[min(i, n)], s.v[min(i + 1, n)], x - Float(i)) }
    func at(_ t: Float) -> (F3, Float) { let q = S(t); return (L.at(q), L.head(q, 1.2)) }
    func time(at q: Float) -> Float { Float(s.v.firstIndex { $0 >= q } ?? s.v.count) / 120 }
}
extension Truck {
    /// The longest flight between a and b: (take-off, landing)
    func flight(_ a: Float, _ b: Float) -> (Float, Float) { var best: (Float, Float) = (a, a), st: Float?; var t = a; while t < b { let up = ride.at(t).air > 0.12; if up && st == nil { st = t }; if !up, let q = st { if t - q > best.1 - best.0 { best = (q, t) }; st = nil }; t += 1 / 60 }; return best }
}
/// Any car on Ride springs. Bones named w0, w1... are wheels; each one finds the ground for itself.
final class Machine { let ride: Ride, m: RModel, wheels: [(Int, F3)], ground: (Float, Float) -> Float, sway: Tape<F2>; let droop: Float
    init(_ m: RModel, _ s: Ride.Spec, dur: Float, line: @escaping (Float) -> (F3, Float), ground: @escaping (Float, Float) -> Float) { self.m = m; self.ground = ground; let r = Ride(s, dur: dur, line: line, ground: ground); ride = r; droop = s.travel * 0.5; wheels = m.names.indices.filter { m.names[$0].hasPrefix("w") }.map { ($0, m.bind[$0]) }
        var a = F2(), v = F2(); sway = Tape(dur) { t in let lat = Ride.lateral(line, t); let g = F2(max(-0.09, min(0.09, -lat * 0.012)), 0.006 * wob(t * 2.3, s.base)); v += ((g - a) * 60 - v * 7) / 120; a += v / 120; return a } }
    /// The body matrix: origin on the ground under the middle of the wheelbase
    func body(_ t: Float) -> M44 { let l = sway.at(t); return ride.body(t).0 * T(0, -ride.S.wheel, 0) * RZ(l.x) * RX(l.y) }
    @discardableResult func put(_ w: World, _ t: Float, tint: F3, at M0: M44? = nil, free: Bool = false) -> M44 { let M = M0 ?? body(t), st = ride.steer(t), s = ride.at(t); var p = Pose(m); for (i, b) in wheels { var dy: Float = 0; if !free { let c = M.pt(F3(b.x, 0, b.z)), h = max(ground(c.x, c.z), max(ground(c.x + ride.S.wheel * 0.5, c.z), ground(c.x, c.z - ride.S.wheel * 0.5)) - ride.S.wheel * 0.14); dy = max(-droop, min(droop, h - c.y)) }; p.off[i] = F3(0, dy, 0); p.r[i] = qy(b.z < -1 ? st : 0) * qx(-s.spin * ride.S.wheel / b.y) }; p.solve(); w.put(m, M, a: F4(0, tint.x, tint.y, tint.z), pose: p); return M }
}
extension Human {
    /// Someone standing or crouching on something that moves: feet stay where they are, the body gives. M: frame of the thing; at: where they stand in it.
    func ridealong(_ w: World, _ M: M44, _ at: F3, yaw: Float, _ t: Float, seed: Float, crouch: Float = 0.18, push: F3 = F3(), tint: F3 = F3(), hands: ((inout Pose) -> Void)? = nil) {
        let X = M * T(at) * RY(yaw); var p = Pose(m); let a = F3(wob(t * 1.7, seed), 0, wob(t * 1.4, seed + 5)) * 0.045 + push, c = crouch + 0.05 * wob(t * 2.6, seed + 9); p.off[hips] = F3(a.x, -c, a.z + 0.05); p.r[hips] = qx(-0.10 - crouch * 0.9) * qz(-a.x * 0.8); p.r[spine] = qx(-0.10 - crouch * 0.4) * qz(a.x * 1.2); p.r[chest] = qx(-0.05); p.r[neck] = qx(0.15 + crouch * 0.6); p.r[head] = qy(0.4 * wob(t * 0.6, seed + 2)) * qx(0.12 + crouch * 0.4)
        for i in 0...1 { let sd: Float = i == 0 ? -1 : 1; p.r[arm[i].0] = qx(0.45 + 0.2 * wob(t * 1.1, seed + Float(i))) * qz(-sd * 0.5); p.r[arm[i].1] = qx(0.8) }; p.solve(); hands?(&p)
        for i in 0...1 { let sd: Float = i == 0 ? -1 : 1; foot(&p, i, F3(sd * 0.20, legs[0].ankle.y, sd * 0.10), pole: F3(sd * 0.35, 0, -1), end: simd_float3x3(qy(-sd * 0.25))) }; w.put(m, X, a: F4(seed, tint.x, tint.y, tint.z), pose: p) }
}
/// A fireball with debris, smoke that stays behind, and light. a: seconds since it began.
func boom(_ w: World, _ p: F3, _ a: Float, _ k: Float = 1, seed: Float = 0, vel: F3 = F3(), wind: F3 = F3(1, 0, 0.5), flash: Float = 1) { if w.pass == 0 || a < 0 || a > 7 { return }
    if a < 1.6 { w.lamp(p + F3(0, 2, 0) * k, 60 * k, F3(1, 0.45, 0.14) * 30 * min(1, flash * 2) * exp(-a * 3.2), size: 5 * k) }; if a < 0.12 && flash > 0 { w.glow(p + F3(0, 1, 0), 14 * k * (0.4 + 0.6 * flash), F3(1, 0.7, 0.4) * 6 * flash * (1 - a / 0.12)) }
    for i in 0..<46 { let f = Float(i), h = hash1(f * 3.7 + seed), h2 = hash1(f * 1.9 + seed * 3), h3 = hash1(f * 7.3 + seed), an = h * 6.283, up = 0.15 + 0.95 * h2, d = F3(cos(an) * (1.05 - up * 0.6), up, sin(an) * (1.05 - up * 0.6)), b = h3 * 0.18, t = a - b, L = 1.1 + 1.3 * h2; if t < 0 || t > L { continue }; w.puff(p + d * 6.0 * k * (1 - exp(-t * 3)) * (0.4 + 0.8 * h3) + vel * (1 - exp(-t)) + F3(0, 2.2 * t * k, 0), k * mix(0.8, 3.4, pow(t / L, 0.5)), F3(0.26, 0.17, 0.10), 0.95 * (1 - pow(t / L, 3)), kind: 2, seed: h, spin: h * 6 + t * 0.4, age: t / L) }
    for i in 0..<26 { let f = Float(i), h = hash1(f * 5.1 + seed), h2 = hash1(f * 2.3 + seed), t = a - 0.4 - f * 0.10; if t < 0 { continue }; w.puff(p + F3((h - 0.5) * 6, 2 + t * (2.6 - 0.2 * t) * 1.2, (h2 - 0.5) * 6) * k + wind * t, k * (2.0 + t * 1.1), F3(0.045, 0.040, 0.036), 0.8 * smooth(0, 0.5, t) * (1 - smooth(4, 6.4, a)), seed: h, spin: h * 6 + t * 0.2, age: min(1, t * 0.12)) }
    for i in 0..<40 { let f = Float(i), h = hash1(f * 9.1 + seed), h2 = hash1(f * 4.7 + seed), h3 = hash1(f * 6.1 + seed), an = h * 6.283, v = F3(cos(an) * (3 + 9 * h2), 5 + 11 * h3, sin(an) * (3 + 9 * h2)) * k.squareRoot() + vel * 0.6, q = p + v * a - F3(0, 4.9 * a * a, 0); if q.y < p.y - 1 || a > 3 { continue }; w.puff(q, 0.04 + 0.12 * h2 * h2, F3(0.04, 0.035, 0.03), 1, kind: 1, seed: h); if i % 3 == 0 { w.bolt(q - v * 0.05, q, 0.035, F3(1, 0.5, 0.15) * 4 * exp(-a * 1.2)) } } }
/// Forked lightning from a to b; gone in a third of a second
func strike(_ w: World, _ a: F3, _ b: F3, _ t: Float, seed: Float, _ c: F3 = F3(0.75, 0.85, 1.2), r: Float = 1.2) { if w.pass == 0 || t < 0 || t > 0.45 { return }; let f = 0.8 * smooth(0, 0.04, t) * exp(-t * 7) ; var p = a; let n = 18; for i in 1...n { let k = Float(i) / Float(n), j = simd_length(b - a) * 0.055 * (i == n ? 0 : 1), q = mix(a, b, k) + F3(hash1(seed + Float(i)) - 0.5, (hash1(seed + Float(i) * 3) - 0.5) * 0.4, hash1(seed + Float(i) * 7) - 0.5) * 2 * j; w.bolt(p, q, r, c * 16 * f); if i % 5 == 2 { var u = q; for m in 1...5 { let v = u + (b - a) * 0.035 + F3(hash1(seed * 2 + Float(i * m)) - 0.5, -0.2, hash1(seed * 5 + Float(i * m)) - 0.5) * j * 1.6; w.bolt(u, v, r * 0.45, c * 7 * f); u = v } }; p = q } }
/// A passage with flat sides: creatures can stand on any of them. pts: outline seen along -z, floor first, going to the right.
struct Tunnel { let pts: [F2], mid: F2; let x0: Float
    init(_ p: [F2], mid: F2, x: Float = 0) { pts = p; self.mid = mid; x0 = x }
    private func inward(_ i: Int) -> F2 { let a = pts[i], b = pts[(i + 1) % pts.count], d = simd_normalize(b - a), n = F2(-d.y, d.x); return simd_dot(n, mid - a) > 0 ? n : -n }
    /// Nearest place on the lining to a point, and which way is up there
    func near(_ p: F3) -> (F3, F3) { let q = F2(p.x - x0, p.y); var best: Float = 1e9, r = F2(), n = F2(0, 1); for i in pts.indices { let a = pts[i], b = pts[(i + 1) % pts.count], d = b - a, k = max(0, min(1, simd_dot(q - a, d) / simd_dot(d, d))), c = a + d * k, l = simd_length(q - c); if l < best { best = l; r = c; n = inward(i) } }; return (F3(r.x + x0, r.y, p.z), F3(n.x, n.y, 0)) }
    /// th: 0 floor, pi/2 right-hand wall, pi ceiling
    func at(_ th: Float, _ z: Float) -> (F3, F3) { func hit(_ th: Float) -> (F2, F2) { let d = F2(sin(th), -cos(th)); var t: Float = 1e9, n = F2(0, 1); for i in pts.indices { let a = pts[i], b = pts[(i + 1) % pts.count], e = b - a, den = d.x * e.y - d.y * e.x; if abs(den) < 1e-6 { continue }; let w = a - mid, tt = (w.x * e.y - w.y * e.x) / den, u = (w.x * d.y - w.y * d.x) / den; if tt > 0 && u >= -1e-4 && u <= 1.0001 && tt < t { t = tt; n = inward(i) } }; return (mid + d * t, n) }
        let (p, _) = hit(th); var n = F2(); for k in -4...4 { n += hit(th + Float(k) * 0.09).1 }; n = simd_normalize(n); return (F3(p.x + x0, p.y, z), F3(n.x, n.y, 0)) }
    func route(_ f: @escaping (Float) -> (Float, Float)) -> Route { return { t in let e: Float = 0.10, a = f(t - e), b = f(t + e), c = f(t); let (p, up) = self.at(c.0, c.1), d = self.at(b.0, b.1).0 - self.at(a.0, a.1).0; var fw = simd_length(d) > 1e-4 ? d : F3(0, 0, -1); fw = simd_normalize(fw - up * dot(fw, up)); let r = simd_cross(fw, up); return M44(columns: (F4(r, 0), F4(up, 0), F4(-fw, 0), F4(p, 1))) } }
    var ground: (M44, F3) -> M44 { return { fr, _ in let (p, n) = self.near(fr.pos); var f = -fr.columns.2.v3; f = simd_normalize(f - n * dot(f, n)); let r = simd_cross(f, n); return M44(columns: (F4(r, 0), F4(n, 0), F4(-f, 0), F4(p, 1))) } }
}
/// Four-legged creatures of any kind. Legs are (upper, lower, foot) bones; tail and neck are chains.
final class Beast { let m: RModel, legs: [Leg], root: Int, spine: [Int], neck: [Int], tail: [Int], jaw: Int?, arms: [(Int, Int, Int)]; let long: Float; var wave: Float = 0.10
    /// legs: bone names of upper, lower, foot, and when in the stride each sets off (0..1)
    init(_ m: RModel, legs L: [(String, String, String, Float)], poles: [F3], root: String, spine: [String], neck: [String], tail: [String], jaw: String? = nil, arms: [(String, String, String)] = [], stance: Float = 0.94) { self.m = m; self.root = m.b(root); self.spine = spine.map { m.b($0) }; self.neck = neck.map { m.b($0) }; self.tail = tail.map { m.b($0) }; self.jaw = jaw.map { m.b($0) }; self.arms = arms.map { (m.b($0.0), m.b($0.1), m.b($0.2)) }
        legs = L.enumerated().map { i, l in let c = m.b(l.2), an = m.bind[c]; return Leg(a: m.b(l.0), b: m.b(l.1), c: c, toe: nil, home: F3(an.x * stance, 0, an.z), phase: l.3, pole: poles[i], ankle: an) }; let l = legs[0]; long = simd_length(m.bind[l.b] - m.bind[l.a]) + simd_length(m.bind[l.c] - m.bind[l.b]) }
    func gait(_ v: Float, _ s: Float) -> Gait { let k = smooth(0.8, 7, v / s.squareRoot()); return Gait(duty: mix(0.70, 0.40, k), stride: mix(0.75, 2.7, pow(max(0, k), 0.8)) * long / 1.35, lift: 0) }
    func plan(_ r: @escaping Route, _ dur: Float, scale: Float = 1, ground: ((M44, F3) -> M44)? = nil) -> Steps { Steps(legs, route: r, dur: dur, scale: scale, gait: { self.gait($0, scale) }, ground: ground) }
    struct Act { var look = F2(), jaw: Float = 0, arms: Float = 0, dead: Float = 0, crouch: Float = 0, rear: Float = 0 }
    @discardableResult func put(_ w: World, _ st: Steps?, _ route: Route, _ t: Float, scale: Float = 1, seed: Float = 0, tint: F3 = F3(), act A: Act = Act()) -> (M44, Pose) { var p = Pose(m); let R = route(t), v = st?.v(t) ?? 0, k = smooth(0.8, 7, v), go = smooth(0.02, 0.5, v), ph = (st?.ph(t) ?? 0) * 2 * .pi, al = 1 - A.dead
        func rel(_ d: Float) -> F2 { let q = route(t + d), l = R.rot3.transpose * q.dir(F3(0, 0, -1)); return F2(atan2(-l.x, -l.z), atan2(l.y, (l.x * l.x + l.z * l.z).squareRoot())) }        // how the way bends ahead or behind
        let ah = rel(0.22), be = rel(-0.35), hop = 0.055 * k * sin(ph * 2 + 0.6) + 0.016 * go * (1 - k) * cos(ph * 2)
        p.off[root] = F3(0.03 * sin(ph) * go * (1 - k), (hop - 0.05 * k - A.crouch) * long * al + 0.012 * sin(t * 2.1 + seed), 0); p.r[root] = qx(0.10 * k * sin(ph * 2) + A.rear * 0.55) * qz(0.05 * sin(ph) * go) * qy(-0.06 * sin(ph) * go)
        for (i, b) in spine.enumerated() { let f = Float(i + 1) / Float(spine.count); p.r[b] = qy(ah.x * 0.25 * f + 0.09 * sin(ph + 0.5) * go * (1 - 0.5 * k)) * qx(ah.y * 0.25 * f - 0.13 * k * sin(ph * 2 + 1.2) + A.rear * 0.25) }
        for (i, b) in neck.enumerated() { let n = Float(neck.count); p.r[b] = qy((ah.x * 0.7 + A.look.x + 0.20 * wob(t * 0.7, seed + Float(i))) / n - 0.05 * sin(ph) * go) * qx((ah.y * 0.6 + A.look.y + 0.10 * wob(t * 0.9, seed + 4)) / n - 0.06 * k * sin(ph * 2 + 0.6) - A.rear * 0.5) }
        for (i, b) in tail.enumerated() { let f = Float(i + 1) / Float(tail.count), s = sin(t * 1.9 + seed * 3 - f * 3.2), g = sin(ph - f * 2.6); p.r[b] = qy((be.x * 1.6) / Float(tail.count) + (s * wave * (1 - 0.4 * k) + g * wave * 1.2 * go) * (0.6 + f)) * qx(be.y * 1.6 / Float(tail.count) + 0.07 * sin(t * 1.3 + seed - f * 2.2) + (f - 0.35) * 0.20 * (1 - k) + 0.5 * A.dead * f) }
        if let j = jaw { p.r[j] = qx(-A.jaw * 0.75 - 0.04 * sin(t * 3 + seed)) }
        for (i, a) in arms.enumerated() { let sd: Float = i == 0 ? -1 : 1, s = A.arms, w2 = 0.08 * sin(t * 2.3 + seed + sd); p.r[a.0] = qx(0.5 * s + w2 + 0.12 * k * sin(ph * 2)) * qy(-sd * 0.35 * s); p.r[a.1] = qx(0.8 * s + w2); p.r[a.2] = qx(1.1 * s - 0.2 + w2) }
        p.solve(); let X = R * (A.dead > 0 ? T(0, -0.62 * scale * A.dead, 0) * RZ(A.dead * 2.7) * T(0, -0.30 * scale * A.dead, 0) : matrix_identity_float4x4) * S(scale), I = X.inverse
        if let st { for (i, l) in legs.enumerated() { let (F, _, sw) = st.foot(i, t, lift: long * scale * mix(0.13, 0.24, k), roll: 0), loc = I * F, up = simd_normalize(loc.columns.1.v3); let r3 = simd_float3x3(simd_normalize(loc.columns.0.v3), up, simd_normalize(loc.columns.2.v3)); var to = loc.pos + up * l.ankle.y, e = r3; if let q = sw { e = r3 * simd_float3x3(qx(-0.9 * sin(q * .pi))) }
            if A.dead > 0 { let h = p.g[l.a].pos, c = h + F3(l.pole.x * 0.45 * long, -0.42 * long + 0.05 * sin(t * 17 + Float(i)) * (1 - A.dead) , (l.ankle.z - m.bind[l.a].z) * 0.6); to = mix(to, c, A.dead); e = simd_float3x3(qx(-1.0 * A.dead)) }; p.reach(l.a, l.b, l.c, to, l.pole, end: e, poleRest: F3(0, 1, 0)) } }
        w.put(m, X, a: F4(seed, tint.x, tint.y, tint.z), pose: p); return (X, p) }
}

// ---- things that swim and fly. All face -z; M is where the body is, ph the beat in turns.
extension World {
    /// Whale: the beat runs down the back and grows towards the flukes. bend: x turn, y dive curve
    func whale(_ m: RModel, _ M: M44, beat ph: Float, amp: Float = 1, bend: F2 = F2(), fins: Float = 0, jaw: Float = 0) { var p = Pose(m); let w = ph * 2 * .pi; let c = ["neck", "head"], b = ["t1", "t2", "t3", "t4", "fluke"], a: [Float] = [0.05, 0.10, 0.15, 0.19, 0.30]; for (i, n) in b.enumerated() { p[n] = qx(amp * a[i] * sin(w - 0.55 * Float(i)) - bend.y * 0.16) * qy(bend.x * 0.15) }; for (i, n) in c.enumerated() { p[n] = qx(-0.03 * amp * sin(w + 0.7 + 0.4 * Float(i)) + bend.y * 0.12) * qy(-bend.x * 0.10) }; p["jaw"] = qx(-jaw); for (s, n) in [(Float(-1), "L"), (Float(1), "R")] { p["f\(n)1"] = qz(s * (-0.18 + 0.13 * sin(w * 0.5 + 0.4) + fins)) * qy(-s * 0.12); p["f\(n)2"] = qz(s * (0.10 * sin(w * 0.5 - 0.3) + fins * 0.5)); p["f\(n)3"] = qz(s * 0.12 * sin(w * 0.5 - 0.9)); p["k\(n)"] = qz(-s * amp * 0.16 * sin(w - 2.9)) }; p.solve(); put(m, M, pose: p) }
    /// Manta: a flap that rolls out along each wing. bank: extra lift of one wing over the other
    func manta(_ m: RModel, _ M: M44, beat ph: Float, amp: Float = 1, bank: Float = 0, a: F4 = F4(0, 0, 0, 0)) { var p = Pose(m); let w = ph * 2 * .pi; for (s, n) in [(Float(-1), "L"), (Float(1), "R")] { for i in 1...3 { let k = Float(i); p["\(n)\(i)"] = qz(s * (0.06 + amp * (0.13 + 0.10 * k) * sin(w - 0.75 * (k - 1)) + bank * s * 0.1)) * qx(0.16 * amp * cos(w - 0.75 * (k - 1))) } }; for i in 1...5 { p["t\(i)"] = qx(0.07 * sin(w - 0.6 * Float(i))) * qy(0.06 * sin(w * 0.4 - 0.5 * Float(i))) }; p.solve(); put(m, M * T(0, -0.10 * amp * sin(w), 0), a: a, pose: p) }
    /// Bird: wings beat from shoulder to tip, the feet of the tail plumes follow behind. glide 0..1 holds the wings out
    func bird(_ m: RModel, _ M: M44, beat ph: Float, glide: Float = 0, t: Float, look: F2 = F2()) { var p = Pose(m); let w = ph * 2 * .pi, a = 1 - glide; for (s, n) in [(Float(-1), "L"), (Float(1), "R")] { let up = max(0, cos(w)); p["\(n)1"] = qz(s * (0.12 + a * 0.62 * sin(w))) * qx(a * 0.16 * cos(w)); p["\(n)2"] = qz(s * a * (0.30 * sin(w - 0.7) - 0.28 * up)) * qy(-s * a * 0.22 * up); p["\(n)3"] = qz(s * a * (0.42 * sin(w - 1.4) - 0.10)) * qy(-s * a * 0.32 * up) }; for i in 1...3 { p["n\(i)"] = qx(-0.10 + a * 0.05 * sin(w + 0.5) + look.y * 0.3) * qy(look.x * 0.3) }; p["head"] = qx(0.30 - a * 0.10 * sin(w + 0.5)) * qy(look.x * 0.2); for i in 1...8 { let k = Float(i); p["p\(i)"] = qx(a * 0.05 * sin(w - 0.5 * k) + 0.05 * sin(t * 1.3 - 0.6 * k)) * qy(0.07 * sin(t * 0.9 - 0.55 * k)) }; p.solve(); put(m, M * T(0, -a * 0.26 * sin(w), 0), pose: p) }
}
/// A long body that follows its own head along a curve
final class Serpent { let m: RModel, chain: [Int]; let gap: Float; init(_ m: RModel) { self.m = m; chain = (0..<26).map { m.b("c\($0)") }; gap = m.bind[chain[1]].z - m.bind[chain[0]].z }
    /// path: distance along the way -> place in the world. s: how far the head has come
    func points(_ s: Float, scale k: Float, _ path: (Float) -> F3) -> [F3] { var o: [F3] = [path(s)], u = s; for _ in 1...chain.count { var step = gap * k; for _ in 0..<3 { let l = simd_length(path(u - step) - o.last!); step *= gap * k / max(l, 0.2 * gap * k) }; u -= step; o.append(path(u)) }; return o }
    @discardableResult func put(_ w: World, _ s: Float, scale k: Float = 1, up: F3 = F3(0, 1, 0), jaw: Float = 0, look: F2 = F2(), a: F4 = F4(0, 0, 0, 0), _ path: (Float) -> F3) -> (M44, [F3]) { let P = points(s, scale: k, path), X = T(P[0]) * S(k); var p = Pose(m); p.solve(); p.r[m.b("head")] = qy(look.x) * qx(look.y); p.r[m.b("jaw")] = qx(-jaw); let q = P.map { ($0 - P[0]) / k }; var U = [F3](repeating: up, count: q.count); do { var u = up; for i in stride(from: q.count - 2, through: 0, by: -1) { let d = simd_normalize(q[i + 1] - q[i]); u = u + up * (0.10 * (1 - abs(dot(up, d)))); u = simd_normalize(u - d * dot(u, d)); U[i] = u } }; for (i, c) in chain.enumerated() { p.g[c] = M44(turn(F3(0, 0, 1), F3(0, 1, 0), simd_normalize(q[i + 1] - q[i]), U[i]), q[i]) }; for i in p.g.indices where !chain.contains(i) && i > 0 { p.local(i) }; w.put(m, X, a: a, pose: p); return (X * p.g[m.b("head")], P) } }
/// A shoal: every fish keeps its own place around a wandering centre
struct Shoal { let n: Int, seed: Float, spread: F3, speed: Float, size: Float
    func put(_ w: World, _ m: RModel, _ t: Float, _ way: (Float) -> F3) { for i in 0..<n { let f = Float(i) + seed * 100, r = pow(hash1(f * 1.7), 0.6), a = hash1(f * 3.1) * 6.283, b = hash1(f * 5.3) * 2 - 1, lag = hash1(f * 7.7) * 1.0; func at(_ t: Float) -> F3 { let u = t - lag * spread.z / max(speed, 0.1), sw = a + 0.25 * sin(u * 0.4 + f), q = 0.8 + 0.2 * sin(u * 0.7 + f * 2); return way(u) + F3(cos(sw) * r * spread.x * q, b * spread.y * q + 0.12 * size * sin(u * 1.9 + f), sin(sw) * r * spread.x * q) }; let p = at(t), d = at(t + 0.08) - p, e = simd_length(d) > 1e-5 ? simd_normalize(d) : F3(0, 0, -1); w.put(m, T(p) * RY(atan2(-e.x, -e.z)) * RX(asin(max(-0.9, min(0.9, e.y))) * 0.8) * S(size * (0.8 + 0.4 * hash1(f * 9.1))), a: F4(30.02 + 4.9 * hash1(f), 0, 0, 0)) } } }

// ---- the sea: eight rolling waves, the same in Swift as in the shader (Tools/ocean.inc)
struct Sea { var state: Float = 1; static let dir: [Float] = [0.0, 0.5, -0.42, 0.95, -0.8, 0.25, 1.3, -1.25]
    static func grid() -> Mesh { var m = Mesh(), R: [Float] = [0]; while R.last! < 3400 { R.append(R.last! + max(0.34, R.last! * 0.030)) }; let n = 240; func v(_ i: Int, _ j: Int) -> Vtx { let a = (Float(j) + (i % 2 == 0 ? 0 : 0.5)) / Float(n) * 2 * .pi; return Vtx(p: F4(cos(a) * R[i], 0, sin(a) * R[i], 130), n: F4(0, 1, 0, 0), c: F4(0.02, 0.05, 0.06, 0)) }; for i in 0..<R.count - 1 { for j in 0..<n { let a = v(i, j), b = v(i, j + 1), c = v(i + 1, j), d = v(i + 1, j + 1); m.v += i % 2 == 0 ? [a, c, b, b, c, d] : [a, c, d, a, d, b] } }; return m }
    func at(_ x: Float, _ z: Float, _ t: Float) -> F3 { var q = F2(x, z), h: Float = 0; for _ in 0..<3 { var dx: Float = 0, dz: Float = 0; h = 0; var L: Float = 64; for i in 0..<8 { let k = 2 * Float.pi / L, A = state * 0.0105 * L, c = cos(Sea.dir[i]), s = sin(Sea.dir[i]), p = k * (c * q.x + s * q.y) - (9.81 * k).squareRoot() * t + Float(i) * 1.7; h += A * sin(p); dx += c * A * 0.75 * cos(p); dz += s * A * 0.75 * cos(p); L *= 0.66 }; q = F2(x - dx, z - dz) }; return F3(x, h, z) }
}
