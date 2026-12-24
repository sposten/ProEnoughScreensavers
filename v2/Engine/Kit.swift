// Kit: re-detailed creatures and props (Models/*.kit), jointed people, trees, buildings and weather shared by the round-four savers.
// Convention: everything faces -z, so facing(position, velocity) always travels nose first.
import Foundation
import Metal
import simd

func V(_ m: M44, _ x: Float, _ y: Float, _ z: Float) -> F3 { (m * F4(x, y, z, 1)).v3 }
func fract(_ x: Float) -> Float { x - floor(x) }
func pick<T>(_ a: [T], _ x: Float) -> T { a[min(a.count - 1, max(0, Int(x * Float(a.count))))] }
/// 0 outside [a, d], 1 inside [b, c]
func window(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float { smooth(a, b, t) * (1 - smooth(c, d, t)) }

final class Model {
    let near: Group, far: Group, size: F3, reach: Float; var shells: Group?, layers = 0, shellAt: Float = 0; unowned let kit: Kit
    init(_ k: Kit, _ n: Group, _ f: Group, _ s: F3, _ r: Float) { kit = k; near = n; far = f; size = s; reach = r }
    var rig: Rig?, lift: Float = 0                         // lift: how much the legs were lengthened, for things worn or carried
    /// phase: radians of the stride, from `walk`. run: 0 walk, 0.5 trot, 1 gallop. go: 0 stands still (the default when phase is 0).
    func put(_ m: M44, seed: Float = 0, phase: Float = 0, morph: Float = 0, run: Float = 0, go: Float? = nil) {
        var y = phase; if rig != nil { let g = go ?? (phase == 0 ? 0 : 1), c = phase / (2 * .pi); y = min(0.9999, c - floor(c)) + (min(1, max(0, run)) * 31).rounded() + 64 * (min(1, max(0, g)) * 16).rounded() }
        near.inst.append(Inst(m, F4(seed, y, morph, 0)))
        if let s = shells { let d = simd_length(m.columns.3.v3 - kit.eye) / simd_length(m.columns.1.v3); if d < shellAt { let n = d < shellAt * 0.45 ? layers : layers / 2; for i in 1...n { s.inst.append(Inst(m, F4(seed, y, morph, Float(i) / Float(n)))) } } }
    }
    /// Length of one stride of a model drawn at `scale`
    func stride(_ run: Float, scale: Float) -> Float { 2 * .pi / walk(1, scale: scale, run: run) }
    /// Turns distance travelled into phase so planted feet stay planted. `run` must be steady: it sets the length of the stride.
    func walk(_ dist: Float, scale: Float, run: Float = 0) -> Float { let r = (min(1, max(0, run)) * 31).rounded() / 31, L = rig.map { $0.g.x * mix(1.7, $0.g.z > 0.5 ? 3.7 : 4.1, r) } ?? 4 * reach; return dist / max(L * scale, 1e-3) * 2 * .pi }
    func clear() { near.inst.removeAll(keepingCapacity: true); shells?.inst.removeAll(keepingCapacity: true) }
}

/// Joints of a walking animal, fitted to its mesh when it loads. Layout matches kit.metal.
struct Rig { var A = [F4](repeating: F4(), count: 4), B = [F4](repeating: F4(), count: 4), C = [F4](repeating: F4(), count: 4), g = F4(), b = F4(), h = F4()
    var flat: [F4] { A + B + C + [g, b, h] }
    struct Spec { var biped = false, hip: Float? = nil, knee: Float = 0.52, ankle: Float = 0.17, spring: Float = 1, bend: (Float, Float) = (1, -1), lift: Float = 1, long: Float = 1, thigh: Float = 1 }          // hip: legs are everything below this height (for models without leg flags)
    static let specs: [String: Spec] = ["trex": Spec(biped: true, knee: 0.55, ankle: 0.22, bend: (-1, -1), long: 1.45, thigh: 1.7), "turkey": Spec(biped: true, hip: 0.44, knee: 0.55, ankle: 0.14, bend: (-1, -1), lift: 1.2, long: 1.7), "brachio": Spec(spring: 0.25, bend: (1, 1), lift: 0.7), "trike": Spec(spring: 0.5, lift: 0.8, long: 1.15), "stego": Spec(spring: 0.4, lift: 0.8),
        "bear": Spec(spring: 0.8, bend: (1, 1), long: 1.12), "fox": Spec(spring: 1.3, long: 1.28), "wolf": Spec(spring: 1.2, long: 1.25, thigh: 1.15), "caribou": Spec(spring: 0.8), "goat": Spec(spring: 0.9), "leprechaun": Spec(biped: true, hip: 0.37, knee: 0.55, ankle: 0.24, bend: (1, 1), lift: 1.1, long: 1.5), "reindeer": Spec(hip: 0.52, spring: 0.8)]
    /// Fits the rig to `m` and rewrites the leg vertices of every mesh in `all` as (leg, weight).
    static func fit(_ name: String, _ m: Mesh, _ all: [Mesh], _ size: F3) -> Rig? {
        guard var sp = specs[name] else { return nil }; func flag(_ v: Vtx) -> Bool { if let h = sp.hip { return v.p.y < h * 0.78 }; let f = Int(v.c.w.bitPattern >> 27) & 3; return f == 1 || f == 2 }
        if sp.long != 1 || sp.thigh != 1 {      // longer legs under the same body, with muscle at the top
            let t0 = m.v.filter(flag).map { $0.p.y }.max()!, z = m.v.filter { flag($0) && $0.p.y < t0 * 0.45 }.map { $0.p.z }, zm = (z.min()! + z.max()!) / 2; func mean(_ q: [Vtx]) -> F2 { q.reduce(F2()) { $0 + F2($1.p.x, $1.p.z) } / Float(max(1, q.count)) }
            let ax = (0..<4).map { i in mean(m.v.filter { flag($0) && $0.p.y > t0 * 0.35 && $0.p.y < t0 * 0.7 && ($0.p.x < 0) == (i % 2 == 0) && (sp.biped || ($0.p.z > zm) == (i < 2)) }) }
            for q in all { for k in q.v.indices { let y = q.v[k].p.y; if sp.thigh != 1 && flag(q.v[k]) { let i = (q.v[k].p.x < 0 ? 0 : 1) + (sp.biped || q.v[k].p.z > zm ? 0 : 2), g = 1 + (sp.thigh - 1) * smooth(0.22, 0.62, y / t0) * (1 - smooth(0.85, 1, y / t0)); q.v[k].p.x = ax[i].x + (q.v[k].p.x - ax[i].x) * (1 + (g - 1) * 0.6); q.v[k].p.z = ax[i].y + (q.v[k].p.z - ax[i].y) * g }; let up = smooth(0.75, 1.05, y / t0); q.v[k].p.y = y < t0 ? mix(y * sp.long, y + t0 * (sp.long - 1), up) : y + t0 * (sp.long - 1) } }; if let h = sp.hip { sp.hip = h + t0 * (sp.long - 1) }
        }
        let leg = m.v.filter { sp.hip == nil ? flag($0) : $0.p.y < sp.hip! * 0.86 }; if leg.count < 12 { return nil }
        let top = sp.hip ?? leg.map { $0.p.y }.max()!, low = leg.filter { $0.p.y < top * 0.45 }, zlo = low.map { $0.p.z }.min()!, zhi = low.map { $0.p.z }.max()!, mid = (zlo + zhi) / 2; var r = Rig(), rad = [Float](repeating: 0, count: 4); let L = top * 0.94
        // legs: 0 left hind, 1 right hind, 2 left fore, 3 right fore (bipeds use 0 and 1)
        func slice(_ i: Int, _ y: Float, _ e: Float) -> (Float, Float, Float) { let q = leg.filter { v in (v.p.x < 0) == (i % 2 == 0) && (sp.biped || (v.p.z > mid) == (i < 2)) && abs(v.p.y - y) < e }; if q.isEmpty { return e > top ? (0, 0, 0) : slice(i, y, e * 1.5) }; let a = q.map { $0.p.z }.min()!, b = q.map { $0.p.z }.max()!; return ((a + b) / 2, (b - a) / 2, q.reduce(0) { $0 + $1.p.x } / Float(q.count)) }
        for i in 0..<(sp.biped ? 2 : 4) { let kn = slice(i, L * sp.knee, top * 0.06), an = slice(i, L * sp.ankle, top * 0.05), hp = slice(i, L * 0.70, top * 0.07); rad[i] = max(kn.1, top * 0.05); r.A[i] = F4(sp.biped ? hp.0 : mix(kn.0, hp.0, 0.4), L, kn.0, L * sp.knee); r.B[i] = F4(an.0, L * sp.ankle, kn.2, i < 2 && !sp.biped ? sp.bend.1 : sp.bend.0)
            r.C[i] = sp.biped ? F4(i == 0 ? 0 : 0.5, i == 0 ? 0 : 0.5, i == 0 ? 0 : 0.5, sp.lift) : [F4(0, 0, 0, sp.lift), F4(0.5, 0.5, 0.12, sp.lift), F4(0.25, 0.5, 0.42, sp.lift * 0.85), F4(0.75, 1.0, 0.55, sp.lift * 0.85)][i] }
        let zs = m.v.map { $0.p.z }, H = max(0.05, (zs.max()! - zs.min()!) / 2), zc = sp.biped ? r.A[0].x : (r.A[0].x + r.A[2].x) / 2, fore = sp.biped ? r.A[0].x - 0.45 * H : r.A[2].x - 0.02
        r.g = F4(L, sp.biped ? 2 : 4, sp.biped ? 1 : 0, zc); r.b = F4(H, sp.spring, sp.spring, 0.6); r.h = F4(fore - zc, (sp.biped ? r.A[0].x + 0.3 * H : r.A[0].x + 0.02) - zc, 1, top * 1.15)
        for q in all { for k in q.v.indices { let v = q.v[k], y = v.p.y; let isLeg = sp.hip == nil ? flag(v) : y < sp.hip!; if !isLeg { if sp.hip == nil && flag(v) { q.v[k].c.w = 0 }; continue }
            var bi = 0, bd: Float = 1e9; for i in 0..<(sp.biped ? 2 : 4) where (v.p.x < 0) == (i % 2 == 0) { let z = y > L * sp.knee ? mix(r.A[i].z, r.A[i].x, min(1, (y / L - sp.knee) / (1 - sp.knee))) : r.A[i].z, d = abs(v.p.z - z); if d < bd { bd = d; bi = i } }
            var w = 1 - smooth(0.66 * top, 0.99 * top, y); if y > 0.45 * top { w *= 1 - smooth(rad[bi] * 1.35, rad[bi] * 3.2, bd); if sp.hip != nil { w *= 1 - smooth(rad[bi] * 1.4, rad[bi] * 2.2, abs(v.p.x - r.B[bi].z)) } }
            let bits = UInt32((max(0, min(1, w)) * 510).rounded()) | UInt32(bi) << 9 | 1 << 27; q.v[k].c.w = Float(bitPattern: bits) } }
        return r
    }
}

final class Kit {
    let g: Gfx, st: Stage; var eye = F3(), models: [Model] = [], actors: [Actor] = []
    init(_ g: Gfx, _ st: Stage) { self.g = g; self.st = st }
    static func mesh(_ url: URL) throws -> (Mesh, F3, Float) {
        let z = try (Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data, m = Mesh(); var size = F3(), sc: Float = 1
        z.withUnsafeBytes { b in
            func U(_ o: Int) -> Int { Int(b.loadUnaligned(fromByteOffset: o, as: UInt32.self)) }; func F(_ o: Int) -> Float { b.loadUnaligned(fromByteOffset: o, as: Float.self) }
            let nv = U(4), nt = U(8); sc = F(12); let lo = F3(F(16), F(20), F(24)); size = F3(F(28), F(32), F(36)); let v0 = 40, i0 = v0 + nv * 20; var vs: [Vtx] = []; vs.reserveCapacity(nv)
            for i in 0..<nv { let o = v0 + i * 20; func u(_ k: Int) -> Float { Float(b.loadUnaligned(fromByteOffset: o + k * 2, as: UInt16.self)) / 65535 }; func s(_ k: Int) -> Float { Float(b.loadUnaligned(fromByteOffset: o + 6 + k, as: Int8.self)) / 127 }; func c(_ k: Int) -> Float { let q = Float(b[o + 10 + k]) / 255; return q * q }; func a(_ k: Int) -> Float { Float(b.loadUnaligned(fromByteOffset: o + 14 + k * 2, as: Int16.self)) / 32767 }
                let fl = UInt32(b[o + 13]); func q(_ x: Float) -> UInt32 { UInt32(max(0, min(510, (x * 255 + 255).rounded()))) }
                vs.append(Vtx(p: F4(lo + size * F3(u(0), u(1), u(2)), Float(b[o + 9])), n: F4(s(0), s(1), s(2), fl == 3 ? a(0) * sc : sc), c: F4(c(0), c(1), c(2), Float(bitPattern: q(a(0)) | q(a(1)) << 9 | q(a(2)) << 18 | fl << 27)))) }
            m.v.reserveCapacity(nt * 3); for i in 0..<nt * 3 { m.v.append(vs[nv < 65536 ? Int(b.loadUnaligned(fromByteOffset: i0 + i * 2, as: UInt16.self)) : U(i0 + i * 4)]) }
        }
        return (m, size, sc)
    }
    /// `edit` may repaint or add to the mesh before it goes to the GPU.
    func model(_ n: String, lowAt: Float = 22, far: Float = 1e9, shells: Int = 0, shellAt: Float = 14, shadow: Bool = true, edit: ((Mesh) -> Void)? = nil) throws -> Model {
        let (a, s, r) = try Self.mesh(g.resources.appendingPathComponent(n + ".kit")), (b, _, _) = try Self.mesh(g.resources.appendingPathComponent(n + ".far.kit")); edit?(a); edit?(b); let y0 = a.v.map { $0.p.y }.max() ?? 0; let rig = Rig.fit(n, a, [a, b], s)
        let q = st.add(a, [], far: far, shadow: shadow), l = st.add(b, [], far: far, shadow: shadow); q.low = l; q.lowAt = lowAt; let m = Model(self, q, l, s, r); m.rig = rig; m.lift = (a.v.map { $0.p.y }.max() ?? 0) - y0; if let q0 = rig?.flat { let buf = g.device.makeBuffer(bytes: q0, length: 16 * q0.count, options: .storageModeShared)!; q.rig = buf; l.rig = buf }
        if shells > 0 && !g.weak { let k = Group(sharing: q, far: far); st.groups.append(k); m.shells = k; m.layers = shells; m.shellAt = shellAt }
        models.append(m); return m
    }
    /// n points spread over a model's surface, for drawing it out of lights
    func points(_ n: String, _ count: Int, seed: UInt64 = 3) throws -> [F3] { return Self.sample(try Self.mesh(g.resources.appendingPathComponent(n + ".far.kit")).0, count, seed: seed) }
    static func sample(_ m: Mesh, _ count: Int, seed: UInt64 = 3) -> [F3] { var r = Rng(seed), cum: [Float] = [], tot: Float = 0; let N = m.v.count / 3; for i in 0..<N { let a = m.v[i * 3].p.v3, b = m.v[i * 3 + 1].p.v3, c = m.v[i * 3 + 2].p.v3; tot += simd_length(simd_cross(b - a, c - a)); cum.append(tot) }
        return (0..<count).map { k in let x = (Float(k) + r.f()) / Float(count) * tot; var lo = 0, hi = N - 1; while lo < hi { let q = (lo + hi) / 2; if cum[q] < x { lo = q + 1 } else { hi = q } }; let a = sqrt(r.f()), b = r.f(), A = m.v[lo * 3].p.v3, B = m.v[lo * 3 + 1].p.v3, C = m.v[lo * 3 + 2].p.v3; return A * (1 - a) + B * (a * (1 - b)) + C * (a * b) } }
    func begin(_ e: F3) { eye = e; for m in models { m.clear() }; for a in actors { a.clear() } }

    // ---------------------------------------------------------------- weather and sparks
    func box(_ q: Float, _ size: Float, _ v: F3, _ t: Float) -> F3 {                      // endless field of drifting points around the camera
        func w(_ h: Float, _ e: Float, _ v: Float) -> Float { let x = h * size + v * t - e; return e + (x - floor(x / size) * size) - size / 2 }
        return F3(w(hash1(q), eye.x, v.x), w(hash1(q + 0.37), eye.y, v.y), w(hash1(q + 0.71), eye.z, v.z))
    }
    func snow(_ t: Float, _ n: Int, size: Float = 34, wind: F3 = F3(0.6, -1.3, 0.2), color: F3 = F3(0.55, 0.62, 0.8), r: Float = 0.030, floor y0: Float = -1e9) {
        for i in 0..<n { let q = Float(i) * 1.7, p = box(q, size, wind * (0.7 + 0.6 * hash1(q + 5)), t) + F3(0.35 * sin(t * 0.9 + q), 0, 0.35 * cos(t * 0.8 + q * 2)), d = simd_length(p - eye); if d < 0.8 || p.y < y0 { continue }; st.glow(p, r * (0.7 + 0.8 * hash1(q + 3)), color * smooth(0.8, 2.5, d) * smooth(size * 0.5, size * 0.36, d)) }
    }
    func fireflies(_ t: Float, _ n: Int, _ c: F3, _ r: F3, _ ground: (Float, Float) -> Float, color: F3 = F3(1.6, 2.6, 0.35), size: Float = 0.09) {
        for i in 0..<n { let q = Float(i) * 1.31, x = c.x + r.x * (hash1(q) * 2 - 1) + 1.2 * sin(t * 0.31 + q), z = c.z + r.z * (hash1(q + 1) * 2 - 1) + 1.2 * cos(t * 0.27 + q * 2), y = ground(x, z) + 0.3 + r.y * hash1(q + 2) + 0.35 * sin(t * 0.6 + q), k = pow(max(0, sin(t * (0.8 + 0.7 * hash1(q + 4)) + q * 5)), 3); if k > 0.02 { let p = F3(x, y, z), nr = simd_length(p - eye); if nr < 1.6 { continue }; let k = k * smooth(1.6, 5, nr); st.glow(p, size, color * 3.2 * k); st.glow(p, size * 5, color * 0.13 * k) } }
    }
    func embers(_ p: F3, _ t: Float, _ n: Int, h: Float = 6, spread: Float = 0.5, color: F3 = F3(9, 3.6, 0.7), r: Float = 0.03) { for i in 0..<n { let q = Float(i) + p.x, a = fract(t * (0.16 + 0.16 * hash1(q)) + hash1(q + 1)); st.glow(p + F3((hash1(q + 2) - 0.5) * spread + h * 0.18 * a * sin(q * 5 + t * 0.9), h * a, (hash1(q + 3) - 0.5) * spread + h * 0.18 * a * cos(q * 7 + t)), r, color * (1 - a)) } }
    func fire(_ p: F3, _ t: Float, _ k: Float = 1, color: F3 = F3(1, 1, 1)) { for i in 0..<Int(26 + 34 * min(k, 1.6)) { let q = Float(i) + p.x * 3, a = fract(t * (0.8 + 0.5 * hash1(q)) + hash1(q + 1)), w = (1 - a) * 0.8 * k; st.glow(p + F3((hash1(q + 2) - 0.5) * w + 0.06 * k * sin(t * 5 + q), (1.5 * a * a + 0.6 * a) * k, (hash1(q + 3) - 0.5) * w), 0.36 * k * (1 - 0.6 * a), mix(F3(5.2, 2.3, 0.45), F3(3.2, 0.6, 0.05), a) * color * 0.75 * (1 - a) * min(1, a * 9)) }; st.glow(p + F3(0, 0.6 * k, 0), 2.6 * k, F3(1.1, 0.42, 0.07) * color * (0.55 + 0.08 * sin(t * 13))) }
    func smoke(_ p: F3, _ t: Float, _ n: Int, h: Float, r: Float, color: F3, drift: F3 = F3(0.4, 0, 0), rate: Float = 0.12) { for i in 0..<n { let q = Float(i) * 3.1 + p.x, a = fract(t * rate + Float(i) / Float(n)); st.glow(p + F3(0.25 * r * sin(q + t * 0.4) * (1 + 2 * a), h * a, 0.25 * r * cos(q * 2 + t * 0.3) * (1 + 2 * a)) + drift * h * a * a, r * (0.35 + 1.6 * a), color * min(1, a * 8) * (1 - a) * (1 - a)) } }
    /// One firework shell. k: seconds since launch; bursts after 1.4 s. style 0 peony, 1 willow, 2 ring, 3 crackle
    func shell(_ base: F3, _ top: F3, _ k: Float, _ c: F3, _ c2: F3, seed: Float, style: Int = 0, size: Float = 9, n: Int = 130) {
        if k < 0 || k > 5 { return }; if k < 1.4 { let u = k / 1.4, e = 1 - (1 - u) * (1 - u); for i in 0..<9 { let q = max(0, e - Float(i) * 0.018); st.glow(mix(base, top, q), 0.20 * (1 - Float(i) / 10), F3(5, 3, 1.2) * (1 - Float(i) / 9)) }; return }
        let a = k - 1.4, life: Float = style == 1 ? 3.4 : 2.3; if a > life { return }; st.glow(top, size * 0.55, (c + F3(1, 1, 1)) * 1.3 * exp(-a * 9)); let fade = pow(1 - a / life, 1.4)
        for i in 0..<n { let q = Float(i), u = (q + 0.5) / Float(n) * 2 - 1, h = q * 2.39996 + seed, s = sqrt(1 - u * u); var d = style == 2 ? F3(cos(h * 2.618), 0.25 * sin(h * 2.618), sin(h * 2.618)) : F3(cos(h) * s, u, sin(h) * s); d *= 0.86 + 0.2 * hash1(q + seed); func at(_ a: Float) -> F3 { top + d * size * (1 - exp(-a * (style == 1 ? 1.5 : 2.2))) - F3(0, (style == 1 ? 1.15 : 0.7) * a * a, 0) }
            var col = mix(c, c2, smooth(0.3, 0.9, a / life)) * 5 * fade; if style == 3 { col *= hash1(q + floor(a * 22)) > 0.55 ? 2.2 : 0.12 }; let zz = size / 9; st.bolt(at(max(0, a - (style == 1 ? 0.34 : 0.14))), at(a), 0.095 * zz, col * 1.0); if i % 2 == 0 { st.glow(at(a), 0.26 * zz, col * 1.2) } }
    }
    // ---------------------------------------------------------------- plants, rocks, houses (meshes)
    static func rock(_ s: UInt64, _ c: F3 = F3(0.30, 0.29, 0.28), seg: Int = 14, rough: Float = 0.45, cls: Float = 107) -> Mesh { let m = Mesh(); m.paint(c.x, c.y, c.z, cls); let o = Float(s) * 7.3
        func p(_ i: Int, _ j: Int) -> F3 { let a = Float(i % seg) / Float(seg) * 2 * .pi, b = (Float(j) / Float(seg / 2) - 0.5) * .pi, d = F3(cos(a) * cos(b), sin(b), -sin(a) * cos(b)), k = 1 - rough * 0.5 + rough * (fb2(d.x * 1.7 + o + d.y * 2.3, d.z * 1.7 - d.y * 1.1 + o, 3) * 1.6 - 0.3); return d * k * F3(1, 0.75, 0.9) }
        for j in 0..<seg / 2 { for i in 0..<seg { m.quad(p(i, j), p(i + 1, j), p(i + 1, j + 1), p(i, j + 1)) } }; return m }
    static func grass(_ s: UInt64, _ c: F3, blades: Int = 14, h: Float = 0.42, spread: Float = 0.30, w: Float = 0.018) -> Mesh { let m = Mesh(); var r = Rng(s); for _ in 0..<blades { let a = r.f(0, 6.28), q = spread * sqrt(r.f()), b = F3(cos(a) * q, 0, sin(a) * q), l = h * r.f(0.55, 1.15), e = r.f(0, 6.28), d = F3(cos(e), 0, sin(e)), n = F3(-d.z, 0, d.x), k = r.f(0.10, 0.45) * l; let c2 = c * r.f(0.7, 1.3); func v(_ p: F3, _ y: Float) { m.paint(c2.x, c2.y, c2.z, 121, ex: y); m.add(p, n) }
            let m1 = b + d * k * 0.3 + F3(0, l * 0.55, 0), t = b + d * k + F3(0, l, 0); v(b - n * w, 0); v(b + n * w, 0); v(m1 + n * w * 0.8, 0.55); v(b - n * w, 0); v(m1 + n * w * 0.8, 0.55); v(m1 - n * w * 0.8, 0.55); v(m1 - n * w * 0.8, 0.55); v(m1 + n * w * 0.8, 0.55); v(t, 1) }; return m }
    /// Leafy tree about 6 units tall. leaf: colour; cls 120 leaves or 115 blossom; density 0 leaves it bare.
    static func tree(_ s: UInt64, leaf: F3, bark: F3 = F3(0.12, 0.075, 0.05), cls: Float = 120, far: Bool = false, density: Float = 1, height: Float = 1, droop: Float = 0) -> Mesh {
        let m = Mesh(); var r = Rng(s), tips: [(F3, Float)] = []; m.paint(bark.x, bark.y, bark.z, 106)
        func grow(_ p: F3, _ d: F3, _ L: Float, _ R: Float, _ n: Int) { var q = p, e = d; let seg = 3; for i in 0..<seg { let t = Float(i) / Float(seg); e = simd_normalize(e + F3(r.f(-0.22, 0.22), r.f(-0.06, 0.16) - droop * Float(3 - n) * 0.12, r.f(-0.22, 0.22))); let w = q + e * L / Float(seg); m.rod(q, w, R * (1 - 0.4 * t), R * (1 - 0.4 * (t + 0.33)), far ? 3 : (n > 1 ? 7 : 4)); q = w }
            if n <= 1 { tips.append((q, 0.75 + 0.25 * Float(n))) }; if n == 0 { return }; for i in 0..<(n > 2 ? 4 : 3) { let a = Float(i) * 2.1 + r.f(0, 1.5); grow(q, simd_normalize(e * 0.65 + F3(cos(a), r.f(0.05, 0.55), sin(a)) * 0.95), L * r.f(0.58, 0.78), R * 0.58, n - 1) } }
        grow(F3(0, -0.2, 0), F3(0.05, 1, 0.03), 2.1 * height, 0.24, far ? 2 : 3); if density <= 0 { return m }
        for (p, k) in tips { let n = Int((far ? 16 : 74) * density), R: Float = (far ? 1.05 : 0.62) * k; for _ in 0..<n { let d = simd_normalize(F3(r.f(-1, 1), r.f(-0.7, 1), r.f(-1, 1)) + 0.001), q = p + d * R * pow(r.f(), 0.35) * F3(1.15, 0.8, 1.15) - F3(0, droop * r.f(0, 0.8), 0), a = simd_normalize(simd_cross(d, F3(r.f(-1, 1), r.f(-1, 1), r.f(-1, 1)) + 0.01)), b = simd_cross(d, a), z: Float = (far ? 0.30 : 0.088) * r.f(0.7, 1.3), c = leaf * r.f(0.65, 1.3) * (0.7 + 0.3 * d.y); m.paint(c.x, c.y, c.z, cls); let A = q - a * z, B = q + b * z * 0.62, C = q + a * z, D = q - b * z * 0.62; for v in [A, B, C, A, C, D] { m.add(v, d) } } }
        return m }
    static func pine(_ s: UInt64, _ c: F3 = F3(0.035, 0.10, 0.055), snow: Float = 0, far: Bool = false, h: Float = 6) -> Mesh { let m = Mesh(); var r = Rng(s); m.paint(0.11, 0.07, 0.05, 106); m.rod(F3(0, -0.3, 0), F3(0, h * 0.96, 0), 0.16, 0.02, far ? 4 : 7); let L = far ? 7 : 13
        for j in 0..<L { let v = Float(j) / Float(L), y = h * (0.12 + 0.84 * v), R = h * 0.27 * pow(1 - v, 0.85) + 0.10, n = far ? 7 : 13; for i in 0..<n { let a = (Float(i) + r.f(-0.3, 0.3)) / Float(n) * 6.283 + Float(j) * 0.7, q = R * r.f(0.82, 1.12), o = F3(cos(a), 0, sin(a)), t = F3(-o.z, 0, o.x), top = F3(0, y + 0.10 * h * 0.5, 0), tip = o * q + F3(0, y - q * 0.42, 0), w = q * (far ? 0.62 : 0.34), mid = o * q * 0.62 + F3(0, y - q * 0.13, 0), c2 = c * r.f(0.7, 1.4); let N = simd_normalize(o * 0.6 + F3(0, 0.8, 0)); func face(_ c: F3, _ k: Float, _ dy: Float, _ cls: Float) { m.paint(c.x, c.y, c.z, cls); let u = F3(0, dy, 0); for v in [top, mid - t * w * k, mid + t * w * k, mid - t * w * k, tip * F3(k, 1, k) , mid + t * w * k] { m.add(v + u, N) } }
                face(c2, 1, 0, 120); if snow > 0 && r.f() < snow { face(F3(0.86, 0.90, 0.96), 0.80, 0.035, 110) } } }; return m }
    /// Gabled cottage facing -z, base at y = 0. lit: window glow colour
    static func house(_ m: Mesh, _ w: Float, _ d: Float, _ h: Float, wall: F3, roof: F3, lit: F3, wallCls: Float = 124, snow: Bool = false, chimney: Bool = true, floors: Int = 1, trim: F3 = F3(0.16, 0.10, 0.07)) {
        let e: Float = 0.28, rh = w * 0.52; m.paint(wall.x, wall.y, wall.z, wallCls); m.box(F3(w, h, d), at: F3(0, h / 2, 0)); for z in [-d / 2, d / 2] { let a = F3(-w / 2, h, z), b = F3(w / 2, h, z), c = F3(0, h + rh, z); if z > 0 { m.tri(a, b, c) } else { m.tri(b, a, c) } }
        for s in [Float(-1), 1] { let a = F3(s * (w / 2 + e), h - e * rh / (w / 2), 0), b = F3(0, h + rh, 0), n = simd_normalize(F3(s * rh, w / 2, 0)), dir = simd_normalize(b - a), L = simd_length(b - a); m.with(M44(columns: (F4(dir, 0), F4(n, 0), F4(simd_cross(dir, n), 0), F4((a + b) / 2, 1)))) { m.paint(roof.x, roof.y, roof.z, 125); m.box(F3(L + 0.05, 0.12, d + 2 * e)); if snow { m.paint(0.88, 0.91, 0.97, 110); m.box(F3(L + 0.02, 0.14, d + 2 * e + 0.06), at: F3(0, 0.12, 0)) } } }
        m.paint(trim.x, trim.y, trim.z, 106); for x in [-w / 2, w / 2] { for z in [-d / 2, d / 2] { m.box(F3(0.13, h, 0.13), at: F3(x, h / 2, z)) } }; m.box(F3(0.95, 1.75, 0.10), at: F3(0, 0.87, -d / 2 - 0.03)); m.paint(roof.x * 1.6 + 0.05, roof.y * 1.2, roof.z, 127); m.box(F3(0.78, 1.6, 0.12), at: F3(0, 0.82, -d / 2 - 0.05)); m.paint(0.9, 0.65, 0.25, 101); m.ball(0.05, at: F3(0.27, 0.8, -d / 2 - 0.14), 8)
        func win(_ x: Float, _ y: Float, _ z: Float, _ ry: Float) { m.with(T(x, y, z) * RY(ry)) { m.paint(trim.x, trim.y, trim.z, 106); m.box(F3(0.86, 0.96, 0.08)); m.paint(lit.x, lit.y, lit.z, 123); m.box(F3(0.70, 0.80, 0.10)); m.paint(trim.x, trim.y, trim.z, 106); m.box(F3(0.05, 0.8, 0.13)); m.box(F3(0.7, 0.05, 0.13)); m.box(F3(1.0, 0.07, 0.2), at: F3(0, -0.5, -0.05)); if snow { m.paint(0.88, 0.91, 0.97, 110); m.box(F3(0.98, 0.07, 0.18), at: F3(0, -0.43, -0.07)) } } }
        for f in 0..<floors { let y = h * (Float(f) + 0.55) / Float(floors); for s in [Float(-1), 1] { win(s * w * 0.31, y, -d / 2 - 0.02, 0); win(s * w * 0.27, y, d / 2 + 0.02, .pi); win(w / 2 + 0.02, y, s * d * 0.25, -.pi / 2); win(-w / 2 - 0.02, y, s * d * 0.25, .pi / 2) } }; if rh > 1.2 { win(0, h + rh * 0.32, -d / 2 - 0.02, 0) }
        if chimney { m.paint(0.34, 0.13, 0.09, 126); m.box(F3(0.55, rh + 0.9, 0.55), at: F3(w * 0.27, h + rh * 0.55, d * 0.2)); if snow { m.paint(0.88, 0.91, 0.97, 110); m.box(F3(0.62, 0.12, 0.62), at: F3(w * 0.27, h + rh * 1.05 + 0.5, d * 0.2)) } } }
    /// Tiered pagoda or temple hall, base at y = 0, facing -z
    static func pagoda(_ m: Mesh, _ tiers: Int, _ w: Float, wall: F3 = F3(0.62, 0.56, 0.46), wood: F3 = F3(0.42, 0.05, 0.03), roof: F3 = F3(0.055, 0.075, 0.085), lit: F3 = F3(3.4, 1.7, 0.5)) { var y: Float = 0.5, k = w; m.paint(0.34, 0.33, 0.32, 107); m.box(F3(w * 1.35, 1.0, w * 1.35), at: F3(0, 0, 0))
        for i in 0..<tiers { let h = w * (i == 0 ? 0.46 : 0.34); m.paint(wall.x, wall.y, wall.z, 124); m.box(F3(k * 0.80, h, k * 0.80), at: F3(0, y + h / 2, 0)); for r in 0..<4 { m.with(RY(Float(r) * .pi / 2)) { m.paint(wood.x, wood.y, wood.z, 100); for j in -2...2 { m.rod(F3(Float(j) * k * 0.215, y, -k * 0.43), F3(Float(j) * k * 0.215, y + h, -k * 0.43), k * 0.022, nil, 8) }; m.box(F3(k * 0.92, h * 0.08, k * 0.05), at: F3(0, y + h * 0.96, -k * 0.43)); m.box(F3(k * 1.0, h * 0.05, k * 0.03), at: F3(0, y + h * 0.26, -k * 0.47)); m.paint(lit.x, lit.y, lit.z, 123); for j in -1...1 where !(i == 0 && r == 0 && j == 0) { m.box(F3(k * 0.15, h * 0.52, 0.03), at: F3(Float(j) * k * 0.215 + k * 0.0, y + h * 0.52, -k * 0.405)) }
                    let R = k * 0.80, rh = k * 0.24, n = 10; m.paint(roof.x, roof.y, roof.z, 125); func p(_ u: Float, _ v: Float) -> F3 { let r = mix(k * 0.30, R, v), c = pow(abs(u), 2.6) * v * v; return F3(u * r, y + h + rh * pow(1 - v, 1.7) + c * k * 0.16 + (i == tiers - 1 ? rh * 0.3 * (1 - v) : 0), -r) }; for a in 0..<n { for b in 0..<5 { let u0 = Float(a) / Float(n) * 2 - 1, u1 = Float(a + 1) / Float(n) * 2 - 1, v0 = Float(b) / 5, v1 = Float(b + 1) / 5; m.quad(p(u1, v0), p(u0, v0), p(u0, v1), p(u1, v1)); m.quad(p(u0, v0) - F3(0, 0.09, 0), p(u1, v0) - F3(0, 0.09, 0), p(u1, v1) - F3(0, 0.09, 0), p(u0, v1) - F3(0, 0.09, 0)) } }; m.paint(wood.x, wood.y, wood.z, 100); for a in 0..<n { let u0 = Float(a) / Float(n) * 2 - 1, u1 = Float(a + 1) / Float(n) * 2 - 1; m.rod(p(u0, 1) - F3(0, 0.05, 0), p(u1, 1) - F3(0, 0.05, 0), 0.07, nil, 5) } } }
            m.paint(roof.x, roof.y, roof.z, 125); m.box(F3(k * 0.62, 0.12, k * 0.62), at: F3(0, y + h + k * 0.26, 0)); y += h + k * 0.24; k *= 0.80 }
        m.paint(0.95, 0.66, 0.22, 101); m.with(T(0, y, 0)) { m.lathe([F2(k * 0.10, 0), F2(k * 0.14, 0.15), F2(k * 0.04, 0.35), F2(k * 0.10, 0.6), F2(k * 0.03, 0.8), F2(k * 0.07, 1.0), F2(0.01, 1.9)], 12) } }
    /// Office block or tower with a procedural window grid; lit: share of windows that are on
    static func block(_ m: Mesh, _ w: Float, _ d: Float, _ h: Float, _ c: F3, lit: Float = 0.45, crown: Int = 0) { m.paint(c.x, c.y, c.z, 142, ex: lit); m.box(F3(w, h, d), at: F3(0, h / 2, 0)); m.paint(c.x * 1.3, c.y * 1.3, c.z * 1.3, 107); m.box(F3(w + 0.5, 0.7, d + 0.5), at: F3(0, h, 0)); m.box(F3(w + 0.4, 0.5, d + 0.4), at: F3(0, 4.6, 0)); switch crown { case 1: m.paint(c.x, c.y, c.z, 142, ex: lit); m.box(F3(w * 0.7, h * 0.18, d * 0.7), at: F3(0, h * 1.09, 0)); m.box(F3(w * 0.42, h * 0.14, d * 0.42), at: F3(0, h * 1.24, 0)); m.paint(0.5, 0.5, 0.55, 101); m.lathe([F2(w * 0.12, h * 1.31), F2(w * 0.03, h * 1.5), F2(0, h * 1.62)], 8); case 2: m.paint(0.16, 0.10, 0.06, 127); m.with(T(w * 0.2, h + 0.3, 0)) { m.lathe([F2(1.3, 1.4), F2(1.3, 3.6), F2(0, 4.7)], 14); for x in [Float(-0.9), 0.9] { for z in [Float(-0.9), 0.9] { m.rod(F3(x, 0, z), F3(x, 1.5, z), 0.07, nil, 5) } } }; case 3: m.paint(0.35, 0.36, 0.38, 101); m.box(F3(w * 0.3, 1.8, d * 0.3), at: F3(-w * 0.2, h + 1.1, 0)); m.rod(F3(w * 0.25, h, 0), F3(w * 0.25, h + 6, 0), 0.08, 0.03, 6); default: break } }
    /// A city car facing -z, about 4.4 long
    static func car(_ c: F3, taxi: Bool = false) -> Mesh { let m = Mesh(); func p(_ z: Float, _ y: Float) -> F2 { F2(z, y) }; m.paint(c.x, c.y, c.z, 100); m.box(F3(1.75, 0.52, 4.3), at: F3(0, 0.62, 0)); m.with(T(0, 0.86, 0)) { let a: [F3] = [F3(-0.80, 0, -1.0), F3(0.80, 0, -1.0), F3(0.80, 0, 1.6), F3(-0.80, 0, 1.6)], b: [F3] = [F3(-0.64, 0.56, -0.35), F3(0.64, 0.56, -0.35), F3(0.64, 0.56, 1.05), F3(-0.64, 0.56, 1.05)]; m.paint(0.03, 0.04, 0.055, 111); for i in 0..<4 { let j = (i + 1) % 4; m.quad(a[j], a[i], b[i], b[j]) }; m.paint(c.x, c.y, c.z, 100); m.box(F3(1.34, 0.07, 1.46), at: F3(0, 0.57, 0.35)) }; for s in [Float(-1), 1] { m.paint(8, 7, 5, 105); m.box(F3(0.34, 0.16, 0.06), at: F3(s * 0.62, 0.70, -2.15)); m.paint(6, 0.25, 0.12, 105); m.box(F3(0.34, 0.14, 0.06), at: F3(s * 0.62, 0.72, 2.15)); for z in [Float(-1.35), 1.35] { m.paint(0.02, 0.02, 0.02, 100); m.with(T(s * 0.80, 0.34, z) * RZ(.pi / 2)) { m.lathe([F2(0, -0.11), F2(0.34, -0.11), F2(0.34, 0.11), F2(0, 0.11)], 18) }; m.paint(0.6, 0.6, 0.65, 101); m.with(T(s * 0.80, 0.34, z) * RZ(.pi / 2)) { m.lathe([F2(0, -0.12), F2(0.19, -0.12), F2(0.19, 0.12), F2(0, 0.12)], 12) } } }; m.paint(0.5, 0.5, 0.55, 101); for z in [Float(-2.18), 2.18] { m.box(F3(1.7, 0.12, 0.08), at: F3(0, 0.45, z)) }; if taxi { m.paint(5, 4.2, 2.4, 105); m.box(F3(0.55, 0.18, 0.2), at: F3(0, 1.55, 0.3)) }; return m }
    /// Spoked gear in the xy plane, 12 teeth per unit of radius; a meshing pair keeps r1 + r2 apart
    static func gear(_ m: Mesh, _ r: Float, _ th: Float, _ c: F3, spokes: Int = 6) { let n = max(8, Int(r * 12 + 0.5)); m.paint(c.x, c.y, c.z, 101); let d = 0.11 as Float, ri = r * 0.74; for i in 0..<n { let a0 = (Float(i) - 0.5) / Float(n) * 6.28318, w = 6.28318 / Float(n), cut: [(Float, Float)] = [(0, r - d), (0.28, r - d), (0.38, r + d), (0.62, r + d), (0.72, r - d), (1, r - d)]; for k in 0..<5 { let a = a0 + w * cut[k].0, b = a0 + w * cut[k + 1].0, p = F3(cos(a) * cut[k].1, sin(a) * cut[k].1, 0), q = F3(cos(b) * cut[k + 1].1, sin(b) * cut[k + 1].1, 0), pi = F3(cos(a) * ri, sin(a) * ri, 0), qi = F3(cos(b) * ri, sin(b) * ri, 0), z = F3(0, 0, th / 2); m.quad(pi + z, p + z, q + z, qi + z); m.quad(qi - z, q - z, p - z, pi - z); m.quad(p + z, p - z, q - z, q + z); m.quad(pi - z, pi + z, qi + z, qi - z) } }; m.with(RX(.pi / 2)) { m.lathe([F2(0, -th * 0.8), F2(r * 0.20, -th * 0.8), F2(r * 0.24, -th * 0.5), F2(r * 0.24, th * 0.5), F2(r * 0.20, th * 0.8), F2(0, th * 0.8)], 20) }; for i in 0..<spokes { let a = Float(i) / Float(spokes) * 6.28318; m.with(RZ(a)) { m.box(F3(r * 0.58, r * 0.13, th * 0.6), at: F3(r * 0.48, 0, 0)) } } }
    /// Numbered die from its corners: every flat face gets a number (the first face is n). Returns the first face's normal and up direction.
    @discardableResult static func die(_ m: Mesh, _ v: [F3], _ c: F3, _ ink: F3, cls: Float = 111, text: Float = 0.5) -> (F3, F3) { let e = v.dropFirst().map { simd_length($0 - v[0]) }.min()! * 1.02; var k = 0, first = (F3(0, 1, 0), F3(0, 0, 1)), faces: [(F3, F3, F3)] = []; for i in 0..<v.count { for j in (i + 1)..<v.count where simd_length(v[i] - v[j]) < e { for l in (j + 1)..<v.count where simd_length(v[i] - v[l]) < e && simd_length(v[j] - v[l]) < e { faces.append((v[i], v[j], v[l])) } } }; for q in faces { var (a, b, d) = q; var n = simd_normalize(simd_cross(b - a, d - a)); if simd_dot(n, a) < 0 { swap(&b, &d); n = -n }; let mid = (a + b + d) / 3; m.paint(c.x, c.y, c.z, cls); m.tri(a, b, d); let up = simd_normalize(a - mid); if k == 0 { first = (n, up) }; m.paint(ink.x, ink.y, ink.z, 105); m.with(facing(mid + n * 0.004, n, up)) { textInto(m, "\(faces.count - k)", text, depth: 0.02, font: "Futura-Bold", res: 110) }; k += 1 }; return first }
    static let ico: [F3] = { let p: Float = 1.618034; var v: [F3] = []; for a in [Float(-1), 1] { for b in [-p, p] { v += [F3(0, a, b), F3(a, b, 0), F3(b, 0, a)] } }; return v.map { simd_normalize($0) } }()
    static let octa: [F3] = [F3(1, 0, 0), F3(-1, 0, 0), F3(0, 1, 0), F3(0, -1, 0), F3(0, 0, 1), F3(0, 0, -1)], tetra: [F3] = [F3(1, 1, 1), F3(1, -1, -1), F3(-1, 1, -1), F3(-1, -1, 1)].map { simd_normalize($0) }
    /// Round stone tower with battlements or a cone roof
    static func tower(_ m: Mesh, _ r: Float, _ h: Float, stone: F3, roof: F3?, lit: F3, seg: Int = 20, seed: UInt64 = 1) { m.paint(stone.x, stone.y, stone.z, 126); m.lathe([F2(r * 1.18, -1), F2(r * 1.08, h * 0.06), F2(r, h * 0.12), F2(r, h), F2(r * 1.16, h + r * 0.16), F2(r * 1.16, h + r * 0.40), F2(r * 0.98, h + r * 0.40), F2(r * 0.98, h + r * 0.2), F2(0, h + r * 0.2)], seg); for i in 0..<10 { m.with(RY(Float(i) * 0.6283)) { m.box(F3(r * 0.34, r * 0.30, r * 0.20), at: F3(0, h + r * 0.53, r * 1.07)) } }; if let c = roof { m.paint(c.x, c.y, c.z, 125); m.lathe([F2(r * 1.02, h + r * 0.4), F2(r * 0.62, h + r * 1.4), F2(r * 0.28, h + r * 2.6), F2(0.01, h + r * 3.5)], seg); m.paint(0.9, 0.65, 0.25, 101); m.ball(r * 0.09, at: F3(0, h + r * 3.5, 0), 8) }; var q = Rng(seed); for i in 0..<Int(h / r * 1.1) { let a = q.f(0, 6.28), y = h * 0.2 + Float(i) * r * 0.85; if y > h * 0.93 { break }; m.with(RY(a) * T(0, y, -r - 0.01)) { m.paint(0.10, 0.09, 0.09, 107); m.cutout([F2(-r * 0.17, 0), F2(r * 0.17, 0), F2(r * 0.17, r * 0.42), F2(0, r * 0.62), F2(-r * 0.17, r * 0.42)], 0.10); m.paint(lit.x, lit.y, lit.z, 123); m.cutout([F2(-r * 0.11, r * 0.05), F2(r * 0.11, r * 0.05), F2(r * 0.11, r * 0.38), F2(0, r * 0.53), F2(-r * 0.11, r * 0.38)], 0.16) } } }
}

// ------------------------------------------------------------------ people
struct Costume { var skin = F3(0.78, 0.50, 0.36), top = F3(0.5, 0.08, 0.06), sleeve: F3? = nil, legs = F3(0.08, 0.10, 0.20), shoe = F3(0.05, 0.035, 0.03), hair = F3(0.10, 0.05, 0.03), hairStyle = 1   // 0 bald, 1 short, 2 long, 3 bun, 4 spiky, 5 curls
    var beard: F3? = nil, robe: F3? = nil, cape: F3? = nil, hat = 0, hatColor = F3(0.5, 0.08, 0.06), topCls: Float = 108, armor = false, mask: F3? = nil, belt: F3? = F3(0.10, 0.06, 0.03), ears = false, scale: Float = 1, mono: F3? = nil, monoCls: Float = 107 }     // mono: carve the whole figure from one material      // hat: 1 beanie, 2 wide brim, 3 pointed, 4 crown, 5 helmet, 6 top hat, 7 hood
struct Pose { var hip: Float = 0.80, lean: Float = 0, tilt: Float = 0, twist: Float = 0, yaw: Float = 0, nod: Float = 0, hop: Float = 0, r = F3(0.30, 0.02, -0.04), l = F3(-0.30, 0.02, -0.04), fr = F3(0.10, 0, 0), fl = F3(-0.10, 0, 0), knee: Float = 1
    var pr: Float? = nil, pl: Float? = nil, elbow: Float = 0                                // foot pitch (toes down, radians; nil works it out), and how far elbows are held back
    /// Body lengths covered by one full stride (two steps)
    static func stride(_ run: Float) -> Float { mix(1.30, 2.55, run) }
    /// Ankle path for one leg over a stride. u: 0 at foot strike. Returns foot (z, height) under the hip and its pitch.
    static func foot(_ u: Float, _ run: Float) -> (Float, Float, Float) {
        let duty: Float = mix(0.61, 0.35, run), ex = stride(run) * duty, z0 = -mix(0.46, 0.38, run) * ex, z1 = z0 + ex
        if u < duty { let k = u / duty, strike: Float = mix(-0.30, -0.10, run) * (1 - smooth(0, 0.22, k)), off = mix(0.62, 0.85, run) * pow(smooth(0.50, 1.04, k), 1.4); return (mix(z0, z1, k), 0, strike + off) }
        let v = (u - duty) / (1 - duty)                                                 // swing: push off, heel up behind, knee drives through, reach, settle
        let W: [(Float, Float, Float)] = [(z1, 0, 0.62), (0.20, 0.17, 0.80), (-0.06, 0.115, 0.30), (-0.36, 0.085, -0.18), (z0, 0, -0.30)], K: [(Float, Float, Float)] = [(z1, 0, 0.85), (0.44, 0.42, 1.35), (0.06, 0.40, 1.00), (-0.40, 0.20, 0.15), (z0, 0, -0.10)]
        let at: [Float] = [0, 0.27, 0.55, 0.84, 1]; var i = 0; while i < 3 && v > at[i + 1] { i += 1 }; let h = at[i + 1] - at[i], x = (v - at[i]) / h
        func q(_ g: ((Float, Float, Float)) -> Float, _ slope: (Float, Float)) -> Float { func P(_ k: Int) -> Float { mix(g(W[k]), g(K[k]), run) }; func m(_ k: Int) -> Float { k == 0 ? slope.0 : (k == 4 ? slope.1 : (P(k + 1) - P(k - 1)) / (at[k + 1] - at[k - 1])) }; let a = x * x, b = a * x; return (2 * b - 3 * a + 1) * P(i) + (b - 2 * a + x) * h * m(i) + (3 * a - 2 * b) * P(i + 1) + (b - a) * h * m(i + 1) }
        let sl = ex / duty * (1 - duty); return (q({ $0.0 }, (sl, sl)), max(0, q({ $0.1 }, (mix(0.7, 1.6, run), mix(-0.4, -1.0, run)))), q({ $0.2 }, (0.8, 0)))
    }
    /// p: distance covered in body units (scale 1), so the planted foot does not slide. run: 0 walk ... 1 sprint; keep it steady for one character, it sets the stride.
    static func walk(_ p: Float, run: Float = 0) -> Pose { var q = Pose(); let run = min(1, max(0, run)), c = p / stride(run), duty: Float = mix(0.61, 0.35, run), w = c * 2 * Float.pi, a = foot(fract(c), run), b = foot(fract(c + 0.5), run)
        q.fr = F3(mix(0.075, 0.050, run), a.1, a.0); q.fl = F3(-mix(0.075, 0.050, run), b.1, b.0); q.pr = a.2; q.pl = b.2
        q.hip = mix(0.782, 0.765, run) - mix(-0.016, 0.042, smooth(0.05, 0.5, run)) * cos(2 * (w - duty * .pi))
        let s = cos(w - 0.25), f = 0.5 + 0.5 * s, sh = f * f * (3 - 2 * f)                   // right arm back while the right leg reaches
        func arm(_ k: Float) -> F3 { mix(mix(F3(0.235, 0.02, -0.25), F3(0.250, -0.05, 0.17), k), mix(F3(0.10, 0.37, -0.33), F3(0.25, 0.12, 0.10), k), smooth(0.1, 0.8, run)) }
        q.r = arm(sh); q.l = arm(1 - sh) * F3(-1, 1, 1); q.elbow = smooth(0.1, 0.7, run); q.lean = -0.03 - 0.15 * run; q.nod = 0.02 + 0.10 * run; q.twist = -mix(0.09, 0.20, run) * s; q.tilt = mix(0.025, 0.035, run) * sin(w - duty * .pi + 1.57); return q }
    static func dance(_ t: Float, _ id: Float, _ energy: Float = 1) -> Pose { var q = Pose(); let b = t * .pi, s = sin(b + id * 2), w = sin(b * 0.5 + id); q.hip = 0.77 - 0.05 * abs(s) * energy; q.hop = 0.10 * energy * max(0, sin(b * 2 + id)); q.tilt = 0.14 * s * energy; q.twist = 0.35 * w; q.r = F3(0.42, 0.42 + 0.34 * s, -0.16 - 0.10 * w); q.l = F3(-0.42, 0.42 - 0.34 * s, -0.16 + 0.10 * w); q.fr = F3(0.15, 0.14 * max(0, s) * energy, -0.06 * w); q.fl = F3(-0.15, 0.14 * max(0, -s) * energy, 0.06 * w); q.nod = 0.12 * sin(b * 2); return q }
    static func cheer(_ t: Float, _ id: Float) -> Pose { var q = Pose(); let s = sin(t * 6 + id * 5); q.r = F3(0.32, 0.86 + 0.10 * s, -0.08); q.l = F3(-0.32, 0.86 - 0.06 * s, -0.08); q.hop = 0.08 * max(0, s); q.nod = 0.18; return q }
    static func wave(_ t: Float, _ id: Float) -> Pose { var q = Pose(); q.r = F3(0.36 + 0.12 * sin(t * 6 + id), 0.80, -0.10); q.tilt = 0.05 * sin(t * 1.4 + id); q.yaw = 0.2 * sin(t * 0.6 + id); return q }
    static func sit(_ h: Float = 0.42) -> Pose { var q = Pose(); q.hip = h; q.fr = F3(0.11, 0, -0.42); q.fl = F3(-0.11, 0, -0.40); q.r = F3(0.18, 0.10, -0.32); q.l = F3(-0.18, 0.10, -0.32); return q } }

extension Mesh {
    /// Tube with the radius as a function of 0...1 along it
    func vine(_ pts: [F3], _ r: (Float) -> Float, _ seg: Int = 8) { let n = Float(pts.count - 1); tube(pts, { r(Float($0) / n) }, seg) }
    /// Adds a copy of another mesh through the current transform
    func append(_ o: Mesh) { for q in o.v { paint(q.c.x, q.c.y, q.c.z, q.p.w); add(q.p.v3, q.n.v3) } }
}
extension Costume {
    /// A varied passer-by. winter: beanies, scarves' colours and coats; kid: smaller with a bigger head
    static func folk(_ i: Int, winter: Bool = false, kid: Bool = false) -> Costume { let h = Float(i) * 1.618 + 0.3, skins = [F3(0.84, 0.58, 0.44), F3(0.56, 0.32, 0.19), F3(0.70, 0.44, 0.28), F3(0.30, 0.16, 0.10), F3(0.90, 0.66, 0.54)], tops = [F3(0.62, 0.07, 0.05), F3(0.06, 0.20, 0.55), F3(0.80, 0.42, 0.05), F3(0.08, 0.36, 0.30), F3(0.42, 0.10, 0.48), F3(0.82, 0.74, 0.60), F3(0.10, 0.45, 0.68), F3(0.72, 0.16, 0.30)], hairs = [F3(0.05, 0.03, 0.025), F3(0.22, 0.10, 0.04), F3(0.62, 0.38, 0.12), F3(0.42, 0.12, 0.03), F3(0.45, 0.43, 0.42)]
        var c = Costume(skin: skins[i % 5], top: tops[(i * 3 + 1) % 8], legs: [F3(0.05, 0.08, 0.20), F3(0.16, 0.11, 0.07), F3(0.07, 0.07, 0.08), F3(0.20, 0.22, 0.26)][i % 4], hair: hairs[(i * 2 + i / 5) % 5], hairStyle: 1 + (i * 7 + i / 3) % 5); if winter { c.hat = 1; c.hatColor = tops[(i * 5 + 4) % 8]; if c.hairStyle > 2 { c.hairStyle = 1 + i % 2 } }; c.scale = kid ? 0.66 + 0.08 * hash1(h) : 0.96 + 0.12 * hash1(h); return c }
}
extension Pose {
    /// Long gliding strokes on ice
    static func skate(_ t: Float, _ id: Float) -> Pose { var q = Pose(); let s = sin(t * 2.2 + id), a = max(0, s), b = max(0, -s); q.hip = 0.74; q.lean = -0.22; q.fr = F3(0.10 + 0.22 * a, 0.16 * a, 0.36 * a - 0.08); q.fl = F3(-0.10 - 0.22 * b, 0.16 * b, 0.36 * b - 0.08); q.r = F3(0.40, 0.16 + 0.1 * s, -0.10 - 0.26 * s); q.l = F3(-0.40, 0.16 - 0.1 * s, -0.10 + 0.26 * s); q.tilt = 0.10 * s; q.twist = 0.18 * s; return q }
    /// Overarm throw, k 0...1
    static func toss(_ k: Float) -> Pose { var q = Pose(); let w = smooth(0, 0.45, k), g = smooth(0.45, 0.6, k), e = smooth(0.7, 1, k); q.r = mix(mix(mix(F3(0.28, 0.10, -0.16), F3(0.34, 0.62, 0.22), w), F3(0.14, 0.42, -0.46), g), F3(0.28, 0.10, -0.16), e); q.l = F3(-0.30, 0.30 * w * (1 - e), -0.26 * w); q.twist = -0.45 * w * (1 - g) + 0.35 * g * (1 - e); q.lean = 0.10 * w * (1 - g) - 0.16 * g * (1 - e); q.fl = F3(-0.10, 0, -0.18 * w * (1 - e)); q.fr = F3(0.10, 0, 0.10 * w * (1 - e)); return q }
}

final class Actor {
    let kit: Kit, c: Costume; private let head: Group, body: Group, ua: Group, fa: Group, th: Group, sh: Group, ft: Group; private var cape: Group?
    init(_ k: Kit, _ c: Costume, far: Float = 1e9) {
        kit = k; self.c = c; let st = k.st; func mk(_ f: (Mesh) -> Void) -> Group { let m = Mesh(); f(m); if let q = c.mono { for i in m.v.indices { let l = 0.72 + 0.5 * min(1, simd_dot(m.v[i].c.v3, F3(0.3, 0.6, 0.1)) * 2.4); m.v[i].c.x = q.x * l; m.v[i].c.y = q.y * l; m.v[i].c.z = q.z * l; m.v[i].p.w = c.monoCls } }; return st.add(m, [], far: far) }; func P(_ m: Mesh, _ q: F3, _ cl: Float) { m.paint(q.x, q.y, q.z, cl) }
        let metal = F3(0.50, 0.53, 0.60), sl = c.sleeve ?? c.top
        head = mk { m in
            P(m, c.skin, 119); m.with(T(0, 0.17, 0) * S(0.92, 1.06, 0.98)) { m.ball(0.165, 22) }; m.with(T(0, 0.10, -0.045) * S(0.80, 0.70, 0.80)) { m.ball(0.145, 16) }; m.rod(F3(0, -0.05, 0.015), F3(0, 0.08, 0.01), 0.055, 0.06, 10); m.ball(0.024, at: F3(0, 0.145, -0.170), 10)
            for s in [Float(-1), 1] { P(m, c.skin, 119); if c.ears { m.with(T(s * 0.15, 0.17, 0.0) * RZ(-s * 1.1)) { m.lathe([F2(0.035, 0), F2(0.03, 0.05), F2(0, 0.16)], 8) } } else { m.with(T(s * 0.152, 0.165, 0.005) * S(0.5, 1.1, 0.8)) { m.ball(0.036, 8) } }; P(m, F3(0.9, 0.9, 0.88), 100); m.with(T(s * 0.058, 0.185, -0.138) * S(1, 1.15, 0.6)) { m.ball(0.034, 12) }; P(m, F3(0.03, 0.02, 0.018), 100); m.with(T(s * 0.056, 0.184, -0.152) * S(1, 1.2, 0.6)) { m.ball(0.021, 10) }; P(m, F3(3, 3, 3), 100); m.ball(0.0055, at: F3(s * 0.056 + 0.008, 0.195, -0.166), 6)
                P(m, c.hair * 0.8, 118); m.with(T(s * 0.060, 0.238, -0.146) * RZ(-s * 0.15)) { m.box(F3(0.058, 0.012, 0.016)) }; P(m, c.skin * F3(1.05, 0.62, 0.58), 119); m.with(T(s * 0.092, 0.115, -0.128) * S(1, 0.7, 0.35)) { m.ball(0.026, 8) } }
            if c.beard == nil { P(m, F3(0.28, 0.05, 0.05), 100); m.tube((0...8).map { let a = Float($0) / 8 * 2 - 1; return F3(a * 0.045, 0.082 + 0.014 * a * a, -0.157 + 0.018 * a * a) }, { _ in 0.0065 }, 5) }
            if let b = c.beard { P(m, b, 103); m.with(T(0, 0.02, -0.075) * RX(0.12)) { m.lathe([F2(0.0, -0.20), F2(0.07, -0.13), F2(0.12, -0.02), F2(0.13, 0.05), F2(0.09, 0.085), F2(0, 0.075)], 14) }; for s in [Float(-1), 1] { m.with(T(s * 0.045, 0.105, -0.162) * RZ(s * 0.35) * S(1.6, 0.6, 0.6)) { m.ball(0.030, 8) } } }
            if let q = c.mask { P(m, q, 100); for s in [Float(-1), 1] { m.with(T(s * 0.058, 0.185, -0.130) * S(1.5, 1.2, 0.55)) { m.ball(0.042, 12) } }; P(m, F3(2.2, 2.2, 2.3), 100); for s in [Float(-1), 1] { m.with(T(s * 0.058, 0.186, -0.150) * RZ(s * 0.25) * S(1.3, 0.75, 0.4)) { m.ball(0.024, 8) } } }
            P(m, c.hair, 118); let cap = { (lo: Float) in m.with(T(0, 0.185, 0.012) * S(0.97, 1.05, 1.0)) { m.lathe((0...8).map { let a = lo + (Float.pi / 2 - lo) * Float($0) / 8; return F2(max(0, cos(a)) * 0.178, sin(a) * 0.178) }, 22) } }
            switch c.hairStyle { case 1: cap(0.42); m.with(T(0, 0.17, 0.055) * S(0.98, 1.0, 0.75)) { m.ball(0.168, 14) }; case 2: cap(0.42); m.with(T(0, 0.06, 0.075) * S(1.0, 1.35, 0.62)) { m.ball(0.175, 16) }; case 3: cap(0.42); m.with(T(0, 0.17, 0.05) * S(0.98, 1, 0.75)) { m.ball(0.168, 14) }; m.ball(0.075, at: F3(0, 0.36, 0.06), 12); case 4: cap(0.35); for i in 0..<16 { let a = Float(i) * 2.4, q = 0.04 + 0.12 * Float(i) / 16; m.with(T(0, 0.17, 0.02) * RY(a) * RX(q * 7)) { m.lathe([F2(0.05, 0.14), F2(0.0, 0.27)], 6) } }; case 5: for i in 0..<46 { let u = 1 - Float(i) / 46 * 1.25, a = Float(i) * 2.4, s = sqrt(max(0, 1 - u * u)); let p = F3(cos(a) * s, u, sin(a) * s) * 0.175; if p.z < -0.08 && p.y < 0.07 { continue }; m.ball(0.048, at: p + F3(0, 0.185, 0.015), 7) }; default: break }
            let hc = c.hatColor; switch c.hat { case 1: P(m, hc, 108); m.with(T(0, 0.20, 0.01)) { m.lathe([F2(0.182, 0.015), F2(0.188, 0.06), F2(0.180, 0.075), F2(0.165, 0.13), F2(0.10, 0.20), F2(0, 0.225)], 20) }; P(m, F3(0.9, 0.9, 0.92), 103); m.ball(0.052, at: F3(0, 0.45, 0.01), 10)
            case 2: P(m, hc, 118); m.with(T(0, 0.25, 0.01) * RX(0.06)) { m.lathe([F2(0.16, 0), F2(0.34, 0.015), F2(0.35, 0.03), F2(0.165, 0.025), F2(0.155, 0.13), F2(0.10, 0.165), F2(0, 0.15)], 26) }; P(m, hc * 0.35, 100); m.with(T(0, 0.27, 0.01) * RX(0.06)) { m.lathe([F2(0.168, 0), F2(0.166, 0.04)], 24) }
            case 3: P(m, hc, 108); m.with(T(0, 0.23, 0.01) * RX(0.10)) { m.lathe([F2(0.15, 0), F2(0.36, -0.015), F2(0.37, 0.005), F2(0.170, 0.03), F2(0.13, 0.17), F2(0.075, 0.34)], 24); m.with(T(0, 0.34, 0) * RX(0.45)) { m.lathe([F2(0.075, 0), F2(0.035, 0.14), F2(0, 0.25)], 14) } }; P(m, F3(0.95, 0.66, 0.22), 101); m.with(T(0, 0.255, 0.01) * RX(0.10)) { m.lathe([F2(0.176, 0), F2(0.168, 0.035)], 24) }
            case 4: P(m, F3(1.0, 0.72, 0.26), 101); m.with(T(0, 0.27, 0.01)) { m.lathe([F2(0.150, 0), F2(0.158, 0.06)], 24); for i in 0..<8 { m.with(RY(Float(i) * 0.7854) * T(0, 0.05, 0.155)) { m.lathe([F2(0.035, 0), F2(0, 0.09)], 4); m.ball(0.014, at: F3(0, 0.095, 0), 6) } } }
            case 5: P(m, metal, 101); m.with(T(0, 0.185, 0.012)) { m.lathe([F2(0.186, -0.10), F2(0.190, 0.0), F2(0.180, 0.09), F2(0.12, 0.165), F2(0.0, 0.200)], 22, shape: { a, y in y < 0.04 && sin(a) > 0.55 ? 0.86 : 1 }); m.box(F3(0.022, 0.16, 0.05), at: F3(0, 0.02, -0.180)) }; P(m, hc, 104); m.with(T(0, 0.38, 0.03) * RX(0.5)) { m.with(S(0.3, 1, 1)) { m.ball(0.12, 12) } }
            case 6: P(m, hc, 118); m.with(T(0, 0.26, 0.01)) { m.lathe([F2(0.15, 0), F2(0.255, 0.0), F2(0.26, 0.02), F2(0.155, 0.02), F2(0.150, 0.28), F2(0.158, 0.29), F2(0, 0.29)], 26) }; P(m, F3(0.7, 0.5, 0.18), 101); m.with(T(0, 0.29, 0.01)) { m.lathe([F2(0.158, 0), F2(0.157, 0.04)], 24) }
            case 7: P(m, hc, 108); m.with(T(0, 0.16, 0.03) * S(1.05, 1.12, 1.05)) { m.lathe((0...10).map { let a = -0.9 + (Float.pi / 2 + 0.9) * Float($0) / 10; return F2(max(0, cos(a)) * 0.195, sin(a) * 0.20) }, 24, shape: { a, y in sin(a) > 0.35 && y < 0.12 ? 0.80 : 1 }) }; default: break } }
        body = mk { m in
            P(m, c.armor ? metal : c.top, c.armor ? 101 : c.topCls); m.with(S(1, 1, 0.68)) { m.lathe([F2(0, -0.05), F2(0.125, -0.045), F2(0.150, 0.02), F2(0.142, 0.12), F2(0.165, 0.27), F2(0.180, 0.36), F2(0.155, 0.43), F2(0.075, 0.475), F2(0.05, 0.50), F2(0, 0.50)], 24) }; for s in [Float(-1), 1] { m.ball(c.armor ? 0.088 : 0.066, at: F3(s * 0.175, 0.385, 0), 14) }
            P(m, c.robe ?? c.legs, c.robe == nil ? 108 : 108); if c.robe == nil { m.with(S(1, 1, 0.72)) { m.lathe([F2(0, -0.10), F2(0.10, -0.095), F2(0.145, -0.03), F2(0.151, 0.025)], 20) } } else { m.lathe([F2(0.02, -0.70), F2(0.285, -0.70), F2(0.275, -0.62), F2(0.205, -0.30), F2(0.155, -0.02), F2(0.150, 0.03)], 30, shape: { a, y in 1 + 0.055 * sin(a * 8) * smooth(0, -0.6, y) }) }
            if let b = c.belt { P(m, b, 100); m.with(T(0, 0.02, 0) * S(1, 1, 0.71)) { m.lathe([F2(0.156, -0.022), F2(0.158, 0.022)], 24) }; P(m, F3(0.95, 0.68, 0.25), 101); m.box(F3(0.055, 0.05, 0.02), at: F3(0, 0.02, -0.114)) } }
        func limb(_ a: Float, _ b: Float, _ q: F3, _ cl: Float) -> (Mesh) -> Void { { m in P(m, q, cl); m.lathe([F2(0, -a * 0.8), F2(a * 0.75, -a * 0.55), F2(a, 0), F2(mix(a, b, 0.5) * 1.02, 0.5), F2(b, 1), F2(b * 0.75, 1 + b * 0.55), F2(0, 1 + b * 0.8)], 12) } }
        ua = mk { m in m.with(S(1, 0.25, 1)) { P(m, c.armor ? metal : sl, c.armor ? 101 : c.topCls); m.lathe([F2(0, -0.2), F2(0.045, -0.14), F2(0.060, 0), F2(0.050, 0.5), F2(0.047, 1), F2(0.035, 1.12), F2(0, 1.17)], 12) } }
        fa = mk { m in P(m, c.armor ? metal : sl, c.armor ? 101 : c.topCls); m.lathe([F2(0.0, -0.03), F2(0.046, 0), F2(0.048, 0.06), F2(0.044, 0.19), F2(0.049, 0.20), F2(0.030, 0.205)], 12); P(m, c.armor ? F3(0.12, 0.08, 0.05) : c.skin, c.armor ? 100 : 119); m.with(T(0, 0.255, 0) * S(0.9, 1.15, 0.65)) { m.ball(0.052, 12) }; m.rod(F3(0, 0.24, -0.02), F3(0.0, 0.29, -0.058), 0.018, 0.015, 7) }
        let lg = c.robe ?? c.legs; th = mk { m in m.with(S(1, 0.36, 1)) { P(m, lg, 108); m.lathe([F2(0, -0.12), F2(0.06, -0.09), F2(0.082, 0), F2(0.072, 0.5), F2(0.060, 1), F2(0.042, 1.1), F2(0, 1.14)], 12) } }
        sh = mk { m in P(m, lg, 108); m.lathe([F2(0, -0.04), F2(0.056, 0), F2(0.063, 0.09), F2(0.053, 0.21), F2(0.046, 0.285), F2(0, 0.30)], 14, shape: { a, y in 1 + 0.10 * max(0, sin(a)) * smooth(0, 0.08, y) * smooth(0.26, 0.10, y) }) }
        // the foot turns at the ankle; its origin is the ankle joint, the sole 0.082 below, toes to -z
        ft = mk { m in P(m, c.shoe, 100); m.with(T(0, -0.025, 0.004)) { m.lathe([F2(0, -0.045), F2(0.050, -0.045), F2(0.052, 0.0), F2(0.049, 0.045), F2(0, 0.052)], 14) }; m.with(T(0, -0.044, -0.055) * S(0.76, 0.50, 1.52)) { m.ball(0.076, 14) }; m.with(T(0, -0.052, 0.030) * S(0.9, 0.62, 0.9)) { m.ball(0.052, 10) }; P(m, c.shoe * 0.45, 100); m.with(T(0, -0.076, -0.052) * S(0.74, 0.12, 1.50)) { m.ball(0.078, 12) } }
        if let q = c.cape { let m = Mesh(); P(m, q, 108); let W = 10, H = 12; func p(_ i: Int, _ j: Int) -> F3 { let u = Float(i) / Float(W) * 2 - 1, v = Float(j) / Float(H); return F3(u * (0.15 + 0.20 * v), 0.43 - 0.98 * v, 0.10 + 0.05 * v + 0.022 * sin(u * 9) * v - 0.06 * u * u * (1 - v)) }; for j in 0..<H { for i in 0..<W { let a = p(i, j), b = p(i + 1, j), e = p(i + 1, j + 1), d = p(i, j + 1), n = simd_normalize(simd_cross(d - a, b - a)); func at(_ x: F3, _ v: Int) { m.ex = Float(v) / Float(H); m.col.w = 0; m.mat = 129; m.add(x, -n) }; at(a, j); at(d, j + 1); at(e, j + 1); at(a, j); at(e, j + 1); at(b, j) } }; cape = st.add(m, [], far: far) }
        k.actors.append(self)
    }
    func clear() { for q in [head, body, ua, fa, th, sh, ft] { q.inst.removeAll(keepingCapacity: true) }; cape?.inst.removeAll(keepingCapacity: true) }
    private func ik(_ a: F3, _ b: F3, _ l1: Float, _ l2: Float, _ hint: F3) -> (F3, F3) { let v = b - a, d = min(max(simd_length(v), 0.06), (l1 + l2) * 0.999), n = simd_normalize(v), x = (l1 * l1 - l2 * l2 + d * d) / (2 * d), h = sqrt(max(0, l1 * l1 - x * x)); var p = hint - n * simd_dot(hint, n); p = simd_length(p) < 1e-4 ? F3(0, 0, 1) : simd_normalize(p); return (a + n * x + p * h, a + n * d) }
    private func along(_ a: F3, _ b: F3, _ fwd: F3) -> M44 { let y = simd_normalize(b - a); var z = -(fwd - y * simd_dot(fwd, y)); z = simd_length(z) < 1e-3 ? F3(0, 0, 1) : simd_normalize(z); let x = simd_cross(y, z); return M44(columns: (F4(x, 0), F4(y, 0), F4(z, 0), F4(a, 1))) }
    /// Draws one person standing at the origin of `M` facing its -z. Returns world matrices of the right hand, left hand and head (hand +y points out of the fist).
    @discardableResult func put(_ M: M44, _ q: Pose, seed: Float = 0) -> (r: M44, l: M44, head: M44) {
        let W = M * S(c.scale), a = F4(seed, 0, 0, 0), B = T(0, q.hip + q.hop, 0) * RY(q.twist) * RZ(q.tilt) * RX(q.lean); body.inst.append(Inst(W * B, a)); cape?.inst.append(Inst(W * B, a))
        let H = B * T(0, 0.50, 0) * RY(q.yaw - q.twist) * RX(q.nod) * RZ(-q.tilt * 0.6); head.inst.append(Inst(W * H, a)); var out: [M44] = []
        for (s, h) in [(Float(1), q.r), (-1, q.l)] { let sho = V(B, s * 0.185, 0.385, 0), (e, w) = ik(sho, V(B, h.x, h.y, h.z), 0.25, 0.25, mix(F3(s * 0.6, -0.7, 0.55), F3(s * 0.32, -0.25, 1), q.elbow)); ua.inst.append(Inst(W * along(sho, e, F3(0, 0, -1)), a)); let F = along(e, w, F3(0, 0.4, -1)); fa.inst.append(Inst(W * F, a)); out.append(W * F * T(0, 0.255, 0)) }
        for (s, f, pp) in [(Float(1), q.fr, q.pr), (-1, q.fl, q.pl)] { let f = c.robe != nil && pp != nil ? f * F3(1, 0.30, 0.52) : f; let hp = V(B, s * 0.080, -0.03, 0), th0 = pp ?? min(0.9, max(0, f.y - 0.02) * 1.5), pv: Float = th0 > 0 ? -0.10 : 0.055, up = th0, ct = cos(up), sn = sin(up)      // the heel lifts round the ball of the foot, the toes round the heel
            let ank = f + F3(0, q.hop + 0.082 * ct - pv * sn * 1, pv - pv * ct - 0.082 * sn), (e, w) = ik(hp, ank, 0.36, 0.335, F3(s * 0.12 * q.knee, 0, -1)); th.inst.append(Inst(W * along(hp, e, F3(0, 0, -1)), a)); sh.inst.append(Inst(W * along(e, w, F3(0, 0, -1)), a))
            var F = T(w.x, w.y, w.z) * RY(-s * 0.09) * RX(-up); if pp == nil { let d = simd_normalize(w - e); if d.y > -0.35 { F = along(e, w, F3(0, 0, -1)); F.columns.3 = F4(w, 1); F = F * RX(.pi) * RY(.pi) } }; ft.inst.append(Inst(W * F, a)) }
        return (out[0], out[1], W * H)
    }
}

// ------------------------------------------------------------------ story scenes
import CoreText
import CoreGraphics
extension Kit {
    /// Raised lettering facing -z, centred, h tall: rasterised and merged into boxes, so any font works.
    static func text(_ s: String, _ h: Float, depth: Float = 0.08, font: String = "Impact") -> Mesh { let m = Mesh(); return textInto(m, s, h, depth: depth, font: font) }
    @discardableResult static func textInto(_ m: Mesh, _ s: String, _ h: Float, depth: Float = 0.08, font: String = "Impact", res: CGFloat = 72) -> Mesh {
        let px = res, f = CTFontCreateWithName(font as CFString, px, nil), line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])), b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds), W = Int(b.width) + 4, H = Int(b.height) + 4; if W < 5 || H < 5 { return m }
        var d = [UInt8](repeating: 0, count: W * H); guard let c = CGContext(data: &d, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return m }; c.textPosition = CGPoint(x: 2 - b.minX, y: 2 - b.minY); CTLineDraw(line, c)
        let k = h / Float(b.height); func on(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < W && y < H && d[(H - 1 - y) * W + x] > 110 }; var used = [Bool](repeating: false, count: W * H)
        for y in 0..<H { var x = 0; while x < W { if !on(x, y) || used[y * W + x] { x += 1; continue }; var e = x; while e < W && on(e, y) && !used[y * W + e] { e += 1 }; var r = y + 1; grow: while r < H { for q in x..<e where !on(q, r) || used[r * W + q] { break grow }; r += 1 }; for j in y..<r { for q in x..<e { used[j * W + q] = true } }; let cx = (Float(x + e) / 2 - Float(W) / 2) * k, cy = (Float(y + r) / 2 - Float(H) / 2) * k; m.box(F3(Float(e - x) * k, Float(r - y) * k, depth), at: F3(-cx, cy, 0)); x = e } }
        return m
    }
}

class StoryScene: Scene {
    static let usesStage = true, usesKit = true
    let g: Gfx, st: Stage, kit: Kit; private var dyns: [Group] = []
    var look = Look(exposure: 1.1, bloom: 0.13, saturation: 1.12, vignette: 0.42, aberration: 0.0008, grain: 0.012)
    var maxPixels: Int { g.weak ? 1_000_000 : 3_200_000 }
    var u = StageU(), f = FrameU(), eye = F3(), lookAt = F3(), up = F3(0, 1, 0), fov: Float = 1, minEye: Float = 0.7
    var cycle: Float { 150 }
    var keys: [[Float]] { [] }                       // (time, eye, look, field of view); the last row closes the loop
    required init(_ g: Gfx) throws { self.g = g; st = try Stage(g); try st.useGlass(); kit = Kit(g, st); u.fog = F4(0.006, 0.06, 0, 0.35); u.misc = F4(0, -1000, 1.1, 0); try build() }
    func build() throws {}
    func ground(_ x: Float, _ z: Float) -> Float { 0 }
    func story(_ s: Float, _ t: Float) {}
    func camera(_ s: Float, _ t: Float) { let c = spline(keys, t); eye = F3(c[0], c[1], c[2]); lookAt = F3(c[3], c[4], c[5]); fov = c[6] }
    func G(_ x: Float, _ z: Float) -> F3 { F3(x, ground(x, z), z) }
    /// Worlds with several far-apart places: call `placed(i)` after building each one, then `visit(i)` every frame so only that place is drawn.
    private var sets: [[(Group, [Inst])]] = [], setFrom = 0, shown: [Int] = []
    func placed() { sets.append(st.groups[setFrom...].map { ($0, $0.inst) }); setFrom = st.groups.count }
    func visit(_ i: Int) { visit([i]) }
    func visit(_ i: [Int]) { if i == shown { return }; shown = i; for (k, q) in sets.enumerated() { for (g, v) in q { g.inst = i.contains(k) ? v : [] } } }
    /// A group whose instances are set every frame.
    func dyn(_ m: Mesh, far: Float = 1e9, shadow: Bool = true, glass: Bool = false) -> Group { let q = st.add(m, [], far: far, shadow: shadow && !glass); q.glass = glass; dyns.append(q); return q }
    func scatter(_ n: Int, _ r: inout Rng, _ x: (Float, Float), _ z: (Float, Float), _ scale: (Float, Float), sink: Float = 0, _ ok: (Float, Float) -> Bool) -> [Inst] { var q: [Inst] = [], k = 0; while q.count < n && k < n * 12 { k += 1; let a = r.f(x.0, x.1), b = r.f(z.0, z.1); if !ok(a, b) { continue }; q.append(Inst(T(a, ground(a, b) - sink, b) * RY(r.f(0, 6.28)) * S(r.f(scale.0, scale.1)), F4(r.f(), 0, 0, 0))) }; return q }
    /// Mirror water or ice at height y over a big square; cls 136 water (chop), 137 ice
    func water(_ y: Float, _ c: F3, chop: Float = 0.7, cls: Float = 136, _ r: Float = 260, at p: F3 = F3()) { let m = Mesh(); m.paint(c.x, c.y, c.z, cls, ex: chop); m.with(T(p.x, y, p.z)) { m.quad(F3(-r, 0, r), F3(r, 0, r), F3(r, 0, -r), F3(-r, 0, -r)) }; st.add(m, shadow: false, mirror: false); st.useMirror = true; st.mirrorFX = true; u.misc.y = y }
    /// Near and far version of the same thing with automatic switching
    @discardableResult func lod(_ n: Mesh, _ f: Mesh, _ i: [Inst], at d: Float, far: Float = 1e9, shadow: Bool = true) -> Group { let q = st.add(n, i, far: far, shadow: shadow); q.low = st.add(f, [], far: far, shadow: shadow); q.lowAt = d; return q }
    /// Small tumbling things (petals, leaves, confetti) carried by the wind around the camera
    func drift(_ q: Group, _ t: Float, _ n: Int, _ size: Float, _ v: F3, scale: Float, hue: (Float) -> F4 = { F4($0, 0, 0, 0) }) { for i in 0..<n { let h = Float(i) * 1.37, p = kit.box(h, size, v * (0.7 + 0.6 * hash1(h + 4)), t) + F3(0.4 * sin(t * 1.1 + h), 0, 0.4 * cos(t * 0.9 + h * 2)), d = simd_length(p - eye); if d < 0.9 || p.y < ground(p.x, p.z) + 0.02 { continue }; q.inst.append(Inst(T(p) * R(t * (1.2 + 2 * hash1(h + 2)) + h, F3(sin(h), cos(h * 1.7), sin(h * 2.3) + 0.01)) * S(scale * (0.7 + 0.6 * hash1(h + 7)) * smooth(0.9, 2.2, d) * smooth(size * 0.5, size * 0.42, d)), hue(hash1(h + 1)))) } }
    /// Sets light and air in one go. Colours are linear, 1 = paper white in daylight.
    func light(sun: F3, _ sc: F3, sky: F3, horizon: F3, ground gc: F3, fog: Float, fogColor: F3, shafts: Float = 0.35, fogFall: Float = 0.06) { u.sun = F4(simd_normalize(sun), 1); u.sunCol = F4(sc, 0); u.skyT = F4(sky, 0); u.skyH = F4(horizon, 0); u.gnd = F4(gc, 0); u.fog = F4(fog, fogFall, 0, shafts); u.fogCol = F4(fogColor, 110) }
    /// Slides the camera around something round instead of through it.
    func avoid(_ c: F3, _ r: Float) { let d = F2(eye.x - c.x, eye.z - c.z), l = simd_length(d); if l < r { let k = l > 0.01 ? d / l : F2(1, 0), q = mix(l, r * (0.90 + 0.10 * l / r), 1 - smooth(r * 1.1, r * 2.4, eye.y - c.y)); eye.x = c.x + k.x * q; eye.z = c.z + k.y * q } }
    /// Position and heading a fraction of a second later, for anything that follows a path.
    func track(_ p: (Float) -> F3, _ s: Float, up q: F3 = F3(0, 1, 0), roll: Float = 0) -> M44 { let a = p(s), b = p(s + 0.05); return facing(a, simd_length(b - a) > 1e-5 ? b - a : F3(0, 0, -1), q, roll: roll) }
    /// Distance walked along a path by time s (for planted feet)
    /// Camera rail in a separate place: rows as in keys, positions relative to o
    func rail(_ s: Float, _ o: F3, _ rows: [[Float]]) { let c = spline(rows, s); eye = o + F3(c[0], c[1], c[2]); lookAt = o + F3(c[3], c[4], c[5]); fov = c[6] }
    /// 1, dipping to 0 at every cut
    func cuts(_ s: Float, _ c: [Float], _ w: Float = 0.8) -> Float { var k: Float = 1; for x in c { k = min(k, smooth(0.05, w, abs(s - x))) }; return k }
    /// Fixed steps, so the total never shimmers as s moves. Start `a` at a fixed moment, never at a sliding one, or feet lose their grip.
    func run(_ p: (Float) -> F3, _ s: Float, from a: Float = 0, steps: Int = 40) -> Float { var d: Float = 0, q = p(a), x = a; let e: Float = max(0.2, (s - a) / 400 < 0.2 ? 0.2 : 0.4); while x < s { x = min(s, x + e); let w = p(x); d += simd_length(w - q); q = w }; return d }
    /// Strides taken along a path when the gait itself changes on the way: `per` gives the stride length at each moment. Times 2 pi for Model.put, times Pose.stride(run) for Pose.walk.
    func strides(_ p: (Float) -> F3, _ s: Float, from a: Float, per: (Float) -> Float) -> Float { var d: Float = 0, q = p(a), x = a; while x < s { x = min(s, x + 0.2); let w = p(x); d += simd_length(w - q) / per(x); q = w }; return d }
    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let s = t.truncatingRemainder(dividingBy: cycle); camera(s, t); eye.y = max(eye.y, ground(eye.x, eye.z) + minEye); f = FrameU(); f.t = t; f.dt = dt; f.res = F2(Float(out.width), Float(out.height)); kit.begin(eye); for q in dyns { q.inst.removeAll(keepingCapacity: true) }
        st.focus = eye + simd_normalize(lookAt - eye) * 13; st.shadowR = (18, 100); st.shadowDepth = 500; story(s, t)
        f.camera(eye: eye, look: lookAt, up: up, fovY: fov, aspect: f.res.x / f.res.y, near: 0.06); st.u = u; st.render(cmd, out, f)
    }
}
