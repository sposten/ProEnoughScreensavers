// Motion: feet that stay where they are put down, bodies that ride on them, wheels on springs. Everything is worked out when the saver starts and read back by time.
import Foundation
import simd

/// A walker's planned route: where its root is at any moment (position, facing -z, up).
typealias Route = (Float) -> M44
struct Leg { let a: Int, b: Int, c: Int, toe: Int?; var home: F3, phase: Float, pole: F3, ankle: F3 }        // hip, knee, ankle; home: where the foot rests in model space
struct Gait { var duty: Float = 0.62, stride: Float = 1.4, lift: Float = 0.12, swing: Float = 1 }           // stride: ground covered in one full cycle

/// Plans every footfall over [0, dur]. A planted foot is one fixed point in the world from touch-down to lift-off, on any slope, turn or speed.
final class Steps {
    struct Fall { var down: Float, up: Float, at: M44 }
    fileprivate var dip: [Float]?                                     // how far the hips must sink, planned ahead
    let falls: [[Fall]], phase: [Float], dt: Float = 1.0 / 60, legs: [Leg], speed: [Float], dur: Float
    init(_ legs: [Leg], route: Route, dur: Float, scale: Float = 1, gait: (Float) -> Gait, ground: ((M44, F3) -> M44)? = nil) {      // ground: puts a foot frame on the surface
        self.legs = legs; self.dur = dur; let n = Int(dur * 60) + 2; var ph = [Float](repeating: 0, count: n), sp = ph; var p: Float = 0, still = false
        for i in 0..<n { let t = Float(i) / 60, a = route(t - 0.02), b = route(t + 0.02); let turnV = simd_length(b.dir(F3(0, 0, -1)) - a.dir(F3(0, 0, -1))) / 0.04 * 0.35 * scale; let v = max(simd_length(b.pos - a.pos) / 0.04, turnV); sp[i] = v; let G = gait(v), st = G.stride * scale
            // slow: finish the step in the air, then stand
            if v < 0.05 * scale { var allDown = true; for l in legs { let u = p - l.phase; if u - floor(u) >= G.duty { allDown = false } }; if !allDown && !still { p += 1.1 / 60 } else { still = true } } else { still = false; p += max(v / st, 0.25 * min(1, v / (0.3 * scale))) / 60 }
            ph[i] = p }
        phase = ph; speed = sp; var F: [[Fall]] = []
        for l in legs { var list: [Fall] = [], down: Float = -1, was = false
            for i in 0..<n { let u = ph[i] - l.phase, fr = u - floor(u), on = fr < gait(sp[i]).duty; if on && !was { down = i == 0 ? -0.5 : Float(i) / 60 }; if was && !on || (on && i == n - 1) { let up = i == n - 1 ? dur + 1 : Float(i) / 60, normal = min(up - max(down, 0), gait(sp[min(n - 1, Int(max(0, down) * 60))]).duty * gait(sp[min(n - 1, Int(max(0, down) * 60))]).stride * scale / max(sp[min(n - 1, Int(max(0, down) * 60) + 2)], 0.35 * scale)); let mid = down <= 0 && i < n - 1 ? up - normal * 0.5 : down + normal * 0.5; let R = route(mid), q = F3(l.home.x, l.home.y, l.home.z) * scale; var fr = R; fr.columns.3 = F4(R.pt(q), 1); list.append(Fall(down: down, up: up, at: ground?(fr, R.dir(F3(0, 1, 0))) ?? fr)) }; was = on }
            if let f0 = list.first, f0.down > 0 {      // in the air at the start: it left a footprint one stride back, before the shot began
                let j = min(n - 1, Int(f0.down * 60) + 2), v = max(sp[j], 0.35 * scale), G = gait(v), per = G.stride * scale / v, mid = f0.down + G.duty * per * 0.5 - per, R = route(mid); var fr = R; fr.columns.3 = F4(R.pt(l.home * scale), 1); list.insert(Fall(down: -9, up: min(-0.001, f0.down - (1 - G.duty) * per), at: ground?(fr, R.dir(F3(0, 1, 0))) ?? fr), at: 0) }
            if list.isEmpty { var fr = route(0); fr.columns.3 = F4(fr.pt(l.home * scale), 1); list = [Fall(down: -1, up: dur + 1, at: ground?(fr, F3(0, 1, 0)) ?? fr)] }; F.append(list) }
        falls = F
    }
    func ph(_ t: Float) -> Float { let x = min(max(t * 60, 0), Float(phase.count - 2)), i = Int(x); return mix(phase[i], phase[i + 1], x - Float(i)) }
    func v(_ t: Float) -> Float { let x = min(max(t * 60, 0), Float(speed.count - 2)), i = Int(x); return mix(speed[i], speed[i + 1], x - Float(i)) }
    /// Foot frame in the world, heel lift angle (toes stay down), and 0...1 progress through the swing (nil while planted)
    func foot(_ l: Int, _ t: Float, lift: Float, roll: Float) -> (M44, Float, Float?) {
        let f = falls[l]; var i = 0; while i < f.count - 1 && f[i + 1].down <= t { i += 1 }; let a = f[i]
        if t <= a.up || i == f.count - 1 { let D = max(0.05, a.up - max(a.down, 0)), k = (t - a.down) / D; return (a.at, a.up > dur ? 0 : roll * smooth(0.55, 1.0, k), nil) }      // planted
        let b = f[i + 1], k = min(max((t - a.up) / max(1e-3, b.down - a.up), 0), 1), e = k * k * (3 - 2 * k) * 0.75 + k * 0.25; let up = a.at.dir(F3(0, 1, 0)), up2 = b.at.dir(F3(0, 1, 0)), y = lift * pow(sin(.pi * pow(k, 0.85)), 1.2)
        let qa = Q(a.at.rot3), qb = Q(b.at.rot3), R = simd_slerp(qa, qb, e); return (M44(simd_float3x3(R), mix(a.at.pos, b.at.pos, e) + nlerp(up, up2, e) * y), mix(roll, -0.30 * min(1, roll * 2), smooth(0, 0.85, k)) * (1 - smooth(0.88, 1, k)), k)
    }
}

/// The human figure used by riders, marines, raiders and gnomes. Bone names come from Tools/bl/human.py.
struct Human {
    let m: RModel, legs: [Leg]; let hips: Int, spine: Int, chest: Int, neck: Int, head: Int, arm: [(Int, Int, Int)], legLen: Float, hipY: Float
    init(_ m: RModel) { self.m = m; hips = m.b("hips"); spine = m.b("spine"); chest = m.b("chest"); neck = m.b("neck"); head = m.b("head"); arm = ["L", "R"].map { (m.b("arm" + $0), m.b("fore" + $0), m.b("hand" + $0)) }; hipY = m.bind[m.b("thighL")].y
        legs = ["L", "R"].enumerated().map { i, s in let c = m.b("foot" + s), an = m.bind[c]; return Leg(a: m.b("thigh" + s), b: m.b("shin" + s), c: c, toe: m.index["toe" + s], home: F3(an.x * 0.72, 0, an.z), phase: i == 0 ? 0 : 0.5, pole: F3(i == 0 ? -0.10 : 0.10, 0, -1), ankle: an) }; legLen = simd_length(m.bind[legs[0].b] - m.bind[legs[0].a]) + simd_length(m.bind[legs[0].c] - m.bind[legs[0].b]) }
    /// Stride and stance time at a speed, in leg lengths, after measured human walking and running
    func gait(_ v: Float, _ s: Float = 1) -> Gait { let L = legLen * s, fr = v / (9.8 * L).squareRoot(), run = smooth(0.62, 0.85, fr); let walk = 2 * L * 0.80 * pow(max(fr, 0.05) / 0.40, 0.42), runS = L * (1.9 + 1.35 * min(fr, 3.2)); return Gait(duty: mix(mix(0.66, 0.58, smooth(0.1, 0.55, fr)), max(0.22, 0.41 - 0.078 * fr), run), stride: mix(walk, runS, run) / s, lift: 0, swing: run) }
    func plan(_ r: @escaping Route, _ dur: Float, scale: Float = 1, ground: ((M44, F3) -> M44)? = nil) -> Steps { Steps(legs, route: r, dur: dur, scale: scale, gait: { gait($0, scale) }, ground: ground) }
    /// Walks or runs along a plan. Returns the pose and the world matrix to draw it with. `upper` may change spine, arms and head before the legs are placed.
    func stride(_ st: Steps, _ route: Route, _ t: Float, scale: Float = 1, seed: Float = 0, arms: Bool = true, crouch: Float = 0, upper: ((inout Pose, Float) -> Void)? = nil) -> (Pose, M44) {
        if st.dip == nil { st.dip = []; let n = Int(st.dur * 60) + 2; let raw = (0..<n).map { i -> Float in var d: Float = 0; _ = core(st, route, Float(i) / 60, scale, 0, false, 0, nil, 0, &d); return max(0, d) }
            var a = (0..<n).map { i in (max(0, i - 11)...min(n - 1, i + 11)).reduce(Float(0)) { max($0, raw[$1]) } }; for r in [6, 5, 4] { let b = a; a = (0..<n).map { i in var s: Float = 0; for k in -r...r { s += b[min(n - 1, max(0, i + k))] }; return s / Float(2 * r + 1) } }; st.dip = a }
        let x = min(max(t * 60, 0), Float(st.dip!.count - 2)), i = Int(x); var d: Float = 0; return core(st, route, t, scale, seed, arms, crouch, upper, max(0, mix(st.dip![i], st.dip![i + 1], x - Float(i)) - crouch * legLen), &d)
    }
    private func core(_ st: Steps, _ route: Route, _ t: Float, _ scale: Float, _ seed: Float, _ arms: Bool, _ crouch: Float, _ upper: ((inout Pose, Float) -> Void)?, _ dip: Float, _ drop: inout Float) -> (Pose, M44) {
        var p = Pose(m); let R = route(t), v = st.v(t), G = gait(v, scale), L = legLen, fr = v / (9.8 * L * scale).squareRoot(), run = smooth(0.62, 0.85, fr), go = smooth(0.03, 0.22, fr), w = st.ph(t) * 2 * .pi, a0 = route(t - 0.12), a1 = route(t + 0.12), acc = ((a1.pos - R.pos) - (R.pos - a0.pos)) / (0.12 * 0.12), la = simd_clamp(R.rot3.transpose * acc / 9.8, F3(repeating: -0.5), F3(repeating: 0.5))
        // mid-stance of the left leg is at phase duty/2; the body is highest there when walking, lowest when running
        let c2 = cos(2 * (w - .pi * G.duty)), s1 = cos(w - .pi * G.duty), bob = -dip + L * (mix(0.020 * c2 * min(1, fr * 2.4), -0.038 * c2, run) * go - mix(0.022 * go, 0.075, run) - 0.012 - crouch), yaw = 0.13 * (0.5 + 0.9 * run) * sin(w - .pi * G.duty + .pi) * go
        p.off[hips] = F3(-L * mix(0.030, 0.012, run) * s1 * go, bob, 0); let lean = (0.03 + 0.05 * fr) * go + 0.10 * run - la.z * 0.7 + crouch * 0.5
        p.r[hips] = qy(yaw) * qz(0.055 * s1 * go + la.x * 0.5) * qx(-lean * 0.45); p.r[spine] = qy(-yaw * 0.9) * qz(-0.05 * s1 * go) * qx(-lean * 0.35 + 0.02 * sin(2 * w) * go); p.r[chest] = qy(-yaw * 1.1) * qx(-lean * 0.2 + 0.012 * sin(t * 1.7 + seed * 9) * (1 - run)); p.r[neck] = qy(yaw * 0.5) * qx(lean * 0.4); p.r[head] = qy(yaw * 0.6 + 0.12 * wob(t * 0.5, seed) * (1 - go * 0.6)) * qx(lean * 0.45 + 0.03 * wob(t * 0.4, seed + 3))
        if arms { for i in 0...1 { let sd: Float = i == 0 ? -1 : 1, sw = -sd * sin(w - .pi * G.duty + 0.35) * go, am = mix(0.10 + 0.42 * min(1, fr * 2.2), 0.85, run); p.r[arm[i].0] = qx(sw * am - 0.05 + 0.10 * run) * qz(-sd * (mix(0.24, 0.16, run) + 0.03 * wob(t * 0.6, seed + 7))) * qy(-sd * 0.25 * run); p.r[arm[i].1] = qx(mix(0.22, 1.45, run) + max(0, sw) * mix(0.35, 0.35, run)); p.r[arm[i].2] = qx(0.08) } }
        upper?(&p, run); p.solve(); let X = R * S(scale), I = X.inverse
        // Feet first: where each ankle has to be. A planted foot never moves, so a leg that runs short lifts its heel round the ball of the foot, then the hips come down.
        var goal: [(F3, simd_float3x3, simd_float3x3, Float)] = []; let Lm = L * 0.988
        for (i, l) in legs.enumerated() {
            let (F, h0, sw) = st.foot(i, t, lift: L * scale * mix(0.10, 0.30, run) * max(go, 0.5), roll: mix(0.55, 0.85, run) * go); let loc = I * F, fr3 = simd_float3x3(simd_normalize(loc.columns.0.v3), simd_normalize(loc.columns.1.v3), simd_normalize(loc.columns.2.v3)), bz = (l.toe.map { m.bind[$0].z } ?? l.ankle.z - 0.12) - l.ankle.z, H = p.g[l.a].pos, by = l.toe.map { m.bind[$0].y } ?? 0
            func ankle(_ h: Float) -> F3 { loc.pos + fr3 * (F3(0, by, bz) + simd_float3x3(qx(-h)) * F3(0, l.ankle.y - by, -bz)) }
            var heel = h0; let w = sw.map { smooth(0.55, 1, $0) + 1 - smooth(0, 0.4, $0) } ?? 1; if simd_length(ankle(h0) - H) > Lm && dot(H - loc.pos, fr3 * F3(0, 0, -1)) > 0 { var a = h0, b: Float = 1.15; for _ in 0..<12 { let c = (a + b) / 2; if simd_length(ankle(c) - H) > Lm { a = c } else { b = c } }; heel = mix(h0, b, min(1, w)) }
            let A = ankle(heel), d = H - A, hz = simd_length(F3(d.x, 0, d.z)); drop = max(drop, (d.y - max(0.05, Lm * Lm - hz * hz).squareRoot()) * min(1, w)); goal.append((A, fr3, fr3 * simd_float3x3(qx(-heel)), heel)) }
        for (i, l) in legs.enumerated() { let q = goal[i]; p.reach(l.a, l.b, l.c, q.0, q.1 * l.pole, end: q.2, poleRest: F3(0, 0, -1)); if let z = l.toe { p.r[z] = qx(max(0, q.3)); p.g[z] = p.g[l.c] * T(m.bind[z] - m.bind[l.c]) * M44(p.r[z]) } }
        return (p, X)
    }
    /// Puts a hand on a point (model space). side 0 left, 1 right.
    func hand(_ p: inout Pose, _ side: Int, _ to: F3, pole: F3? = nil, end: simd_float3x3? = nil) { let sd: Float = side == 0 ? -1 : 1, a = arm[side]; p.reach(a.0, a.1, a.2, to, pole ?? F3(sd * 0.8, -0.5, 0.5), end: end, poleRest: F3(0, 0, 1)) }
    /// Moves the hips just enough for the given feet and hands to reach (model space; before the limbs are placed, after solve)
    func settle(_ p: inout Pose, feet: [F3?] = [nil, nil], hands: [F3?] = [nil, nil]) { let al = armLen
        for _ in 0..<10 { var d = F3(); for i in 0...1 { if let f = feet[i] { let v = f - p.g[legs[i].a].pos, L = simd_length(v); if L > legLen * 0.985 { d += v / L * (L - legLen * 0.98) * 0.7 } }; if let h = hands[i] { let v = h - p.g[arm[i].0].pos, L = simd_length(v); if L > al * 0.975 { d += v / L * (L - al * 0.97) * 0.7 } } }; if simd_length(d) < 1e-4 { return }; p.off[hips] += d; p.solve() } }
    /// A free hand's target, pulled in so the elbow keeps some bend
    func ease(_ p: Pose, _ side: Int, _ to: F3) -> F3 { let a = p.g[arm[side].0].pos, v = to - a, L = simd_length(v); return L > armLen * 0.94 ? a + v / L * armLen * 0.94 : to }
    var armLen: Float { simd_length(m.bind[arm[0].1] - m.bind[arm[0].0]) + simd_length(m.bind[arm[0].2] - m.bind[arm[0].1]) }
    func foot(_ p: inout Pose, _ side: Int, _ to: F3, pole: F3? = nil, end: simd_float3x3? = nil) { let l = legs[side]; p.reach(l.a, l.b, l.c, to, pole ?? l.pole, end: end, poleRest: F3(0, 0, -1)); if let q = l.toe { p.g[q] = p.g[l.c] * T(m.bind[q] - m.bind[l.c]) } }
}

/// A vehicle on springs. Its line over the ground is given; height, pitch, roll and wheel travel come from a 240 Hz spring simulation, so jumps, landings and squat are real.
final class Ride {
    struct Spec { var base: Float, track: Float, wheel: Float, travel: Float, k: Float, c: Float, air: Float = 0.6, height: Float, inertia: F2 = F2(0.42, 0.36) }   // wheelbase, track (0: bike), tyre radius, k: spring rate per unit mass, height of the frame above the axles at rest
    struct St { var y: Float, pitch: Float, roll: Float, vy: Float, w: SIMD4<Float>, air: Float, spin: Float, load: SIMD4<Float> }
    let S: Spec, st: [St], dur: Float, line: (Float) -> (F3, Float)                                     // position on the plan (y ignored) and heading
    static let hz: Float = 120
    init(_ s: Spec, dur: Float, line: @escaping (Float) -> (F3, Float), ground: (Float, Float) -> Float, kick: ((Float, inout Float, inout Float) -> Void)? = nil) {
        S = s; self.dur = dur; self.line = line; var out: [St] = []; let n = Int(dur * Ride.hz) + 2, h: Float = 1 / (Ride.hz * 4), off = Ride.pads(s); var y: Float = 0, vy: Float = 0, pi: Float = 0, vp: Float = 0, ro: Float = 0, vr: Float = 0, air: Float = 0, spin: Float = 0, w = SIMD4<Float>(repeating: 0), wv = w
        func gr(_ t: Float) -> (SIMD4<Float>, F3, Float) { let (p, a) = line(t), f = F3(-sin(a), 0, -cos(a)), r = F3(cos(a), 0, -sin(a)); var q = SIMD4<Float>(); for i in 0..<4 { let c = p + r * off[i].x + f * off[i].y; var m = ground(c.x, c.z); for e in [-0.6, 0.6] as [Float] { let d = c + f * e * s.wheel; m = max(m, ground(d.x, d.z) - s.wheel * 0.2) }; q[i] = m }; return (q, p, a) }
        let g0 = gr(0).0; y = g0.sum() / 4; pi = atan2((g0[0] + g0[1] - g0[2] - g0[3]) / 2, s.base); if s.track > 0 { ro = atan2((g0[1] + g0[3] - g0[0] - g0[2]) / 2, s.track) }
        do { let g1 = gr(h * 8).0; vy = (g1.sum() / 4 - y) / (h * 8) }
        for i in 0..<n { let t0 = Float(i) / Ride.hz; let (ga, pa, _) = gr(t0), (gb, pb, _) = gr(t0 + 1 / Ride.hz); let v = simd_length(F3(pb.x - pa.x, 0, pb.z - pa.z)) * Ride.hz, (pc, _) = line(t0 + 0.1), (pd, _) = line(max(0, t0 - 0.1)); let vn = simd_length(pc - pa) / 0.1, vo = t0 > 0.1 ? simd_length(pa - pd) / 0.1 : vn, ax = (vn - vo) / 0.1; let lat = Ride.lateral(line, t0)
            for k in 0..<4 { let gnd = ga + (gb - ga) * (Float(k) + 0.5) / 4; var F: Float = -9.8, tp: Float = 0, tr: Float = 0, on: Float = 0
                for j in 0..<4 { let hy = y + sin(pi) * off[j].y + ro * off[j].x, rate = vy + vp * off[j].y + vr * off[j].x, gv = (gb[j] - ga[j]) * Ride.hz; let rest = hy - s.travel * 0.45; let x = gnd[j] - rest; if x > 0 { let cmp = min(x, s.travel * 1.25), f = max(0, s.k * cmp * (cmp > s.travel ? 2.6 : 1) + s.c * max(-6, min(6, gv - rate))) / 4; F += f; tp += f * off[j].y; tr += f * off[j].x; on += 1; w[j] = min(x, s.travel * 1.1); wv[j] = 0 } else { wv[j] += (-w[j] * 90 - wv[j] * 14) * h; w[j] += wv[j] * h } }
                let Ip = s.inertia.x * s.base * s.base, Ir = s.inertia.y * max(s.track * s.track, 0.3); if on > 0 { tp += ax * s.height * 0.55; tr += lat * s.height * 0.35; air = max(0, air - h * 6) } else { air = min(1, air + h * 5); let up = gr(t0 + 0.55).0, tgt = atan2((up[0] + up[1] - up[2] - up[3]) / 2, s.base); tp += ((tgt - pi) * 9 - vp * 3.2) * Ip * s.air; tr += (-ro * 14 - vr * 5) * Ir }
                vy += F * h; vp += tp / Ip * h; vr += tr / Ir * h; if s.track == 0 { ro = 0; vr = 0 }; if on > 0 { vp *= 1 - 1.5 * h; vr *= 1 - 2.5 * h }; y += vy * h; pi += vp * h; ro += vr * h }
            kick?(t0, &pi, &vy); spin += v / s.wheel / Ride.hz; out.append(St(y: y, pitch: pi, roll: ro, vy: vy, w: w, air: air, spin: spin, load: w)) }
        st = out
    }
    static func pads(_ s: Spec) -> [F2] { let b = s.base / 2, t = s.track / 2; return [F2(-t, b), F2(t, b), F2(-t, -b), F2(t, -b)] }         // front left, front right, rear left, rear right: (right, ahead)
    static func lateral(_ l: (Float) -> (F3, Float), _ t: Float) -> Float { let e: Float = 0.12, a = l(max(0, t - e)).0, b = l(t), c = l(t + e).0, ac = (c - b.0 * 2 + a) / (e * e); return dot(F3(ac.x, 0, ac.z), F3(cos(b.1), 0, -sin(b.1))) }
    func at(_ t: Float) -> St { let x = min(max(t * Ride.hz, 0), Float(st.count - 2)), i = Int(x), k = x - Float(i), a = st[i], b = st[i + 1]; return St(y: mix(a.y, b.y, k), pitch: mix(a.pitch, b.pitch, k), roll: mix(a.roll, b.roll, k), vy: mix(a.vy, b.vy, k), w: a.w + (b.w - a.w) * k, air: mix(a.air, b.air, k), spin: mix(a.spin, b.spin, k), load: a.load) }
    /// Frame of the chassis: origin on the axle plane at the middle of the wheelbase, -z ahead
    func body(_ t: Float) -> (M44, St) { let s = at(t), (p, a) = line(t); return (T(p.x, s.y + S.wheel, p.z) * RY(a) * RX(s.pitch) * RZ(s.roll), s) }
    /// Vertical place of wheel i in the chassis frame
    func hub(_ s: St, _ i: Int) -> Float { s.w[i] - S.travel * 0.45 }
    func steer(_ t: Float) -> Float { let e: Float = 0.1, a = line(max(0, t - e)), b = line(t + e), v = simd_length(b.0 - a.0); var d = b.1 - a.1; while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }; return v < 0.02 ? 0 : max(-0.6, min(0.6, atan(d / v * S.base))) }
}
/// Turns a curve on the plan into (position, heading) by time, with an even speed profile. pts loop when `closed`.
final class Line2 {
    let p: [F3], cum: [Float], closed: Bool; var length: Float { cum.last! }
    init(_ pts: [F3], closed: Bool, res: Int = 40) { self.closed = closed; let n = pts.count; var o: [F3] = []; for i in 0..<(closed ? n : n - 1) { func q(_ j: Int) -> F3 { closed ? pts[((j % n) + n) % n] : pts[min(max(j, 0), n - 1)] }; let a = q(i - 1), b = q(i), c = q(i + 1), d = q(i + 2); for k in 0..<res { let t = Float(k) / Float(res), t2 = t * t, t3 = t2 * t; let e = (b * 2 + (c - a) * t); let g = (a * 2 - b * 5 + c * 4 - d) * t2, h = (b * 3 - a - c * 3 + d) * t3; o.append((e + g + h) * 0.5) } }; o.append(closed ? o[0] : pts[n - 1]); p = o; var c: [Float] = [0]; for i in 1..<o.count { c.append(c[i - 1] + simd_length(o[i] - o[i - 1])) }; cum = c }
    func at(_ s0: Float) -> F3 { var s = s0; if closed { s = s.truncatingRemainder(dividingBy: length); if s < 0 { s += length } } else if s <= 0 { return p[0] + simd_normalize(p[1] - p[0]) * s } else if s >= length { let n = p.count; return p[n - 1] + simd_normalize(p[n - 1] - p[n - 2]) * (s - length) }; var a = 0, b = cum.count - 1; while b - a > 1 { let m = (a + b) / 2; if cum[m] <= s { a = m } else { b = m } }; return mix(p[a], p[b], (s - cum[a]) / max(1e-6, cum[b] - cum[a])) }
    func dir(_ s: Float, _ e: Float = 0.6) -> F3 { let d = at(s + e) - at(s - e); return simd_length(d) > 1e-6 ? simd_normalize(d) : F3(0, 0, -1) }
    func side(_ s: Float) -> F3 { let d = dir(s, 1.2); return simd_normalize(F3(-d.z, 0, d.x)) }
    func head(_ s: Float, _ e: Float = 0.6) -> Float { let d = dir(s, e); return atan2(-d.x, -d.z) }
}
/// Any motion remembered at 120 Hz and read back smoothly
final class Tape<V> { let v: [V]; init(_ dur: Float, _ f: (Float) -> V) { v = (0...Int(dur * 120) + 1).map { f(Float($0) / 120) } }; func at(_ t: Float) -> V { v[min(max(Int(t * 120 + 0.5), 0), v.count - 1)] } }
// Small helpers the story kit also has (that file isn't part of these savers)
func fract(_ x: Float) -> Float { x - floor(x) }
func pick<T>(_ a: [T], _ x: Float) -> T { a[min(a.count - 1, max(0, Int(x * Float(a.count))))] }
/// 0 outside [a, d], 1 inside [b, c]
func window(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float { smooth(a, b, t) * (1 - smooth(c, d, t)) }
