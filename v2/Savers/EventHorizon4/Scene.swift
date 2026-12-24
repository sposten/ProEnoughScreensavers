// Event Horizon V3: one long voyage. A working station and its shuttles by the hole; down the barrel of a space telescope into the deep
// field it is looking at; through a galaxy, a stellar nursery and the rings of a giant; then back in time to see a star torn apart, the
// skim, the plunge, the lattice inside, and out through a wormhole to the station again. The hole bends every galaxy behind it.
import Foundation
import Metal
import simd
import CoreGraphics
import CoreText

typealias SceneType = VoyageScene
struct SVt { var x: Float = 0, y: Float = 0, z: Float = 0, m: Float = 0, nx: Float = 0, ny: Float = 0, nz: Float = 0, ao: Float = 1, u = F2(), id = F2() }
struct ObjU { var m = matrix_identity_float4x4, k = F4() }
struct LitU { var sm = matrix_identity_float4x4, L = F4(), Lc = F4(), B = F4(), Bc = F4(), m = F4(), p0 = F4(), p1 = F4(), p2 = F4(), p3 = F4(), c0 = F4(), c1 = F4(), c2 = F4(), c3 = F4() }
struct GIn { var a = F4(), b = F4() }
struct DIn { var a = F4(), n = F4(), h = F4() }
struct AoU { var s = matrix_identity_float4x4, d = F4(); var n: UInt32 = 0, last: UInt32 = 0, p0: UInt32 = 0, p1: UInt32 = 0 }
private extension SIMD4 where Scalar == Float { var xyz: F3 { F3(x, y, z) } }
func basis(_ y: F3, _ hint: F3 = F3(0.3, 0.2, 1)) -> (F3, F3, F3) { let b = simd_normalize(y), a = simd_normalize(simd_cross(b, simd_normalize(hint))); return (a, b, simd_cross(a, b)) }
func place(_ p: F3, x: F3, y: F3, z: F3, s: Float = 1) -> M44 { M44(columns: (F4(x * s, 0), F4(y * s, 0), F4(z * s, 0), F4(p, 1))) }
func turn(_ a: Float, _ ax: F3) -> M44 { M44(simd_quatf(angle: a, axis: simd_normalize(ax))) }
func move(_ p: F3) -> M44 { var m = matrix_identity_float4x4; m.columns.3 = F4(p, 1); return m }

/// Builds hardware out of machined parts. Units: 1 = the station's ring radius, about a hundred metres.
final class HB {
    var v: [SVt] = [], M = matrix_identity_float4x4, s: UInt64
    init(_ seed: Int) { s = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 77 }
    func r() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s % 100003) / 100003 }
    func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * r() }
    func at(_ m: M44, _ f: () -> Void) { let o = M; M = M * m; f(); M = o }
    func at(_ p: F3, _ f: () -> Void) { at(move(p), f) }
    func up(_ p: F3, _ d: F3, _ f: () -> Void) { let b = basis(d, abs(d.z) > 0.9 ? F3(1, 0.1, 0) : F3(0, 0, 1)); at(place(p, x: b.0, y: b.1, z: b.2), f) }     // local +y along d
    func add(_ p: F3, _ n: F3, _ m: Float, _ u: F2, _ id: F2) { let q = M * F4(p, 1), k = simd_normalize((M * F4(n, 0)).xyz); v.append(SVt(x: q.x, y: q.y, z: q.z, m: m, nx: k.x, ny: k.y, nz: k.z, ao: 1, u: u, id: id)) }
    func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: F3, _ m: Float, _ uv: [F2], _ id: F2) { let q = [a, b, c, d]; for i in [0, 1, 2, 0, 2, 3] { add(q[i], n, m, uv[i], id) } }
    /// Box with chamfered edges, so every corner catches the light.
    func box(_ c: F3, _ h: F3, _ m: Float, b: Float = 0.12, pw: Float = 0, id: F2? = nil) {
        let e = min(h.x, h.y, h.z) * b, k = h - e, sd = id ?? F2(r() * 60, pw)
        for a in 0..<3 { let u = (a + 1) % 3, w = (a + 2) % 3
            for s in [-1, 1] as [Float] { var n = F3(); n[a] = s; func P(_ i: Float, _ j: Float) -> F3 { var p = F3(); p[a] = s * h[a]; p[u] = i * k[u]; p[w] = j * k[w]; return c + p }
                quad(P(-1, -1), P(1, -1), P(1, 1), P(-1, 1), n, m, [F2(-k[u], -k[w]), F2(k[u], -k[w]), F2(k[u], k[w]), F2(-k[u], k[w])], sd)
                for t in [-1, 1] as [Float] { var n2 = F3(); n2[a] = s; n2[u] = t; func Q(_ i: Int, _ j: Float) -> F3 { var p = F3(); p[a] = s * (i == 0 ? h[a] : k[a]); p[u] = t * (i == 0 ? k[u] : h[u]); p[w] = j * k[w]; return c + p }; quad(Q(0, -1), Q(1, -1), Q(1, 1), Q(0, 1), n2, m, [F2(), F2(), F2(), F2()], sd)
                    if a == 0 { for z in [-1, 1] as [Float] { let g = F3(s, t, z); add(c + F3(s * h.x, t * k.y, z * k.z), g, m, F2(), sd); add(c + F3(s * k.x, t * h.y, z * k.z), g, m, F2(), sd); add(c + F3(s * k.x, t * k.y, z * h.z), g, m, F2(), sd) } } } } }
    }
    /// Turned part about local y. prof: (y, r). Hard edges where the profile bends sharply.
    func lathe(_ prof: [(Float, Float)], _ m: Float, sides: Int = 28, id: F2? = nil, a0: Float = 0, a1: Float = 2 * .pi, sq: Float = 1) {
        let sd = id ?? F2(r() * 60, 0); var l: Float = 0
        for j in 0..<prof.count - 1 { let (y0, r0) = prof[j], (y1, r1) = prof[j + 1], dl = hypot(y1 - y0, r1 - r0); if dl < 1e-7 { continue }; let ny = (r0 - r1) / dl, nr = (y1 - y0) / dl, R = max(r0, r1), n = max(1, Int(dl / 0.10))
            for q in 0..<n { let k0 = Float(q) / Float(n), k1 = Float(q + 1) / Float(n)
                for i in 0..<sides { let a = a0 + (a1 - a0) * Float(i) / Float(sides), b = a0 + (a1 - a0) * Float(i + 1) / Float(sides)
                    func P(_ t: Float, _ k: Float) -> F3 { let rr = mix(r0, r1, k); return F3(cos(t) * rr, mix(y0, y1, k), sin(t) * rr * sq) }
                    func Nn(_ t: Float) -> F3 { F3(cos(t) * nr, ny, sin(t) * nr / sq) }
                    let p = [P(a, k0), P(b, k0), P(b, k1), P(a, k1)], n = [Nn(a), Nn(b), Nn(b), Nn(a)], u = [F2(a * R, l + dl * k0), F2(b * R, l + dl * k0), F2(b * R, l + dl * k1), F2(a * R, l + dl * k1)]; for x in [0, 1, 2, 0, 2, 3] { add(p[x], n[x], m, u[x], sd) } } }
            l += dl }
    }
    func ball(_ c: F3, _ rr: Float, _ m: Float, sides: Int = 22, id: F2? = nil, sq: F3 = F3(1, 1, 1)) { let sd = id ?? F2(r() * 60, 0), n = sides / 2
        for j in 0..<n { for i in 0..<sides { func P(_ i: Int, _ j: Int) -> F3 { let a = Float(i) / Float(sides) * 2 * .pi, b = (Float(j) / Float(n) - 0.5) * .pi; return F3(cos(a) * cos(b), sin(b), sin(a) * cos(b)) }; for (x, y) in [(i, j), (i + 1, j), (i + 1, j + 1), (i, j), (i + 1, j + 1), (i, j + 1)] { let p = P(x, y); add(c + p * rr * sq, simd_normalize(p / sq), m, F2(Float(x) / Float(sides) * 6.28 * rr, Float(y) / Float(n) * 3.14 * rr), sd) } } } }
    func tube(_ a: F3, _ b: F3, _ rr: Float, _ m: Float, sides: Int = 6) { let d = b - a, l = simd_length(d); if l < 1e-6 { return }; up(a, d / l) { lathe([(0, rr), (l, rr)], m, sides: sides) } }
    func path(_ p: [F3], _ rr: Float, _ m: Float, sides: Int = 5) { for i in 0..<p.count - 1 { tube(p[i], p[i + 1], rr, m, sides: sides) } }
    /// Square lattice girder with diagonals and node fittings.
    func truss(_ a: F3, _ b: F3, _ w: Float, bays: Int, _ rr: Float = 0.0022) { let l = simd_length(b - a); up(a, b - a) { let c = [F3(-w, 0, -w), F3(w, 0, -w), F3(w, 0, w), F3(-w, 0, w)]; for q in c { tube(q, q + F3(0, l, 0), rr * 1.3, 3) }
        for i in 0...bays { let y = l * Float(i) / Float(bays), y1 = l * Float(i + 1) / Float(bays); for k in 0..<4 { let p = c[k] + F3(0, y, 0), q = c[(k + 1) % 4] + F3(0, y, 0); tube(p, q, rr, 3, sides: 5); if i < bays { let e = (i + k) % 2 == 0; tube(e ? p : q, (e ? q : p) + F3(0, y1 - y, 0), rr * 0.8, 3, sides: 5) } } } } }
    func panel(_ c: F3, _ u: F3, _ w: F3, _ m: Float, n: Int = 1) { let nn = simd_normalize(simd_cross(u, w)), lu = simd_length(u), lw = simd_length(w), id = F2(r() * 60, 0)
        for i in 0..<n { let a = Float(i) / Float(n) * 2 - 1, b = Float(i + 1) / Float(n) * 2 - 1; quad(c + u * a - w, c + u * b - w, c + u * b + w, c + u * a + w, nn, m, [F2(a * lu, -lw), F2(b * lu, -lw), F2(b * lu, lw), F2(a * lu, lw)], id) } }
    func window(_ c: F3, _ u: F3, _ w: F3, _ n: F3, lit: Float? = nil) { let id = F2(0, lit ?? r()); quad(c - u - w, c + u - w, c + u + w, c - u + w, n, 7, [F2(-1, -1), F2(1, -1), F2(1, 1), F2(-1, 1)], id) }
    func lamp(_ p: F3, _ rr: Float, _ kind: Float, _ phase: Float) { ball(p, rr, 9, sides: 8, id: F2(kind, phase)) }
    func ringRail(_ y: Float, _ rr: Float, _ n: Int = 28) { path((0...n).map { let a = Float($0) / Float(n) * 2 * .pi; return F3(cos(a) * rr, y, sin(a) * rr) }, 0.0011, 3, sides: 4) }
    func dish(_ p: F3, _ d: F3, _ rr: Float) { up(p, d) { let k = (0...7).map { i -> (Float, Float) in let x = Float(i) / 7; return (x * x * rr * 0.42, max(0.0005, x * rr)) }; lathe(k, 16, sides: 30); lathe(k.reversed().map { ($0.0 - 0.0012, $0.1) }, 0, sides: 30); for i in 0..<3 { let a = Float(i) * 2.094; tube(F3(cos(a) * rr * 0.75, rr * 0.24, sin(a) * rr * 0.75), F3(0, rr * 0.72, 0), 0.0008, 3, sides: 4) }; lathe([(rr * 0.66, 0.001), (rr * 0.67, rr * 0.11), (rr * 0.76, rr * 0.08), (rr * 0.77, 0.0005)], 18, sides: 12); tube(F3(0, -rr * 0.5, 0), F3(), rr * 0.09, 3) } }
    /// Pressurised cylinder along +y, starting at 0: hull, end cones, blankets, handrails, boxes and pipes.
    func module(_ l: Float, _ R: Float, skin: Float = 0, blanket: Float = -1, ports: Bool = true) {
        let c = R * 0.32; lathe([(0, R * 0.55), (0.006, R * 0.62), (0.006 + c * 0.4, R * 0.70), (c, R * 0.985), (c + 0.003, R), (l - c - 0.003, R), (l - c, R * 0.985), (l - c * 0.4 - 0.006, R * 0.70), (l - 0.006, R * 0.62), (l, R * 0.55)], skin, sides: 40)
        for y in [c + 0.004, l * 0.5, l - c - 0.004] { lathe([(y - 0.004, R), (y - 0.003, R * 1.035), (y + 0.003, R * 1.035), (y + 0.004, R)], 16, sides: 40) }
        if blanket > 0 { let y0 = l * 0.54, y1 = l - c - 0.012; lathe([(y0, R), (y0 + 0.002, R * 1.02), (y1 - 0.002, R * 1.02), (y1, R)], blanket, sides: 40) }
        for k in 0..<4 { let a = Float(k) * .pi / 2 + 0.4, e = F3(cos(a), 0, sin(a)) * R * 1.075; let y0 = c + 0.01, y1 = l - c - 0.01; tube(e + F3(0, y0, 0), e + F3(0, y1, 0), 0.0009, 3, sides: 4); var y = y0; while y < y1 { tube(e + F3(0, y, 0), e * 0.92 + F3(0, y, 0), 0.0008, 3, sides: 4); y += 0.022 } }
        for _ in 0..<Int(l * 46) { let a = r(0, 6.283), y = r(c + 0.012, l - c - 0.012), w = r(0.004, 0.013); at(turn(-a, F3(0, 1, 0))) { box(F3(R + 0.002, y, 0), F3(r(0.003, 0.007), w, r(0.004, 0.011)), [0, 16, 18, 2, 1, 16][Int(r() * 5.99)], pw: 0.02) } }
        for _ in 0..<3 { let a = r(0, 6.283), da = r(0.25, 0.8), y = r(c + 0.02, l * 0.5), q = R * 1.03; path([F3(cos(a) * q, y, sin(a) * q), F3(cos(a) * q, y + l * 0.22, sin(a) * q)] + (0...4).map { let b = a + da * Float($0) / 4; return F3(cos(b) * q, y + l * 0.24, sin(b) * q) }, 0.0017, 3) }
        if ports { for k in 0..<5 { let a = Float(k) * 1.2566 + 0.9; at(turn(-a, F3(0, 1, 0))) { up(F3(R - 0.001, l * 0.30, 0), F3(1, 0, 0)) { lathe([(0, 0.0085), (0.003, 0.0082), (0.003, 0.0060), (0.001, 0.0058)], 18, sides: 14); lathe([(0.0012, 0.006), (0.0013, 0.0002)], 7, sides: 14, id: F2(0, r())) } } } }
    }
    func port(_ l: Float, _ R: Float) { lathe([(0, R), (l * 0.6, R), (l * 0.62, R * 1.18), (l * 0.9, R * 1.18), (l * 0.92, R * 0.92), (l, R * 0.92), (l, R * 0.72), (l * 0.7, R * 0.70), (l * 0.7, 0.001)], 16, sides: 26); for i in 0..<3 { let a = Float(i) * 2.094; up(F3(cos(a) * R * 0.8, l, sin(a) * R * 0.8), F3(-cos(a) * 0.4, 1, -sin(a) * 0.4)) { box(F3(0, R * 0.12, 0), F3(R * 0.18, R * 0.14, R * 0.03), 3) } }; lathe([(l * 0.60, R * 1.19), (l * 0.66, R * 1.2), (l * 0.70, R * 1.19)], 10, sides: 26) }
    /// Deployable array wing: mast, blanket box, two blankets.
    func wing(_ l: Float, _ w: Float) { truss(F3(), F3(0, l, 0), 0.006, bays: 26, 0.0009); for s in [-1, 1] as [Float] { panel(F3(s * (w * 0.5 + 0.012), l * 0.5 + 0.012, 0), F3(0, l * 0.5 - 0.012, 0), F3(w * 0.5, 0, 0), 4, n: 8); for y in [0.008, l] { box(F3(s * (w * 0.5 + 0.012), y, 0), F3(w * 0.5, 0.004, 0.005), 16) }; for k in [0.012, w + 0.012] as [Float] { tube(F3(s * k, 0.01, 0), F3(s * k, l, 0), 0.0006, 3, sides: 4) } } }
    func radiator(_ l: Float, _ w: Float, n: Int) { for i in 0..<n { let y = (Float(i) + 0.5) * l / Float(n), z: Float = i % 2 == 0 ? 0.004 : -0.004; panel(F3(0, y, z), F3(0, l / Float(n) * 0.48, 0), F3(w, 0, 0), 5, n: 1); panel(F3(0, y, z - 0.0025), F3(0, l / Float(n) * 0.48, 0), F3(-w, 0, 0), 5, n: 1) }; for s in [-0.6, 0.6] as [Float] { tube(F3(s * w, 0, 0.007), F3(s * w, l, 0.007), 0.0018, 3) }; for i in 0...n { box(F3(0, Float(i) * l / Float(n), 0), F3(w, 0.0022, 0.0045), 3) } }
}

// MARK: - the hardware
enum Yard {
    static func core() -> HB { let b = HB(5)
        // the spine: modules stacked along y with nodes between
        b.at(F3(0, -0.24, 0)) { b.lathe([(0, 0.05), (0.01, 0.115), (0.04, 0.125), (0.44, 0.125), (0.47, 0.115), (0.48, 0.05)], 0, sides: 48); for y in [0.06, 0.15, 0.33, 0.42] as [Float] { b.lathe([(y - 0.008, 0.125), (y - 0.006, 0.131), (y + 0.006, 0.131), (y + 0.008, 0.125)], 16, sides: 48) }
            for i in 0..<40 { let a = Float(i) / 40 * 2 * .pi; b.at(turn(-a, F3(0, 1, 0))) { b.window(F3(0.1256, 0.105, 0), F3(0, 0, 0.0062), F3(0, 0.009, 0), F3(1, 0, 0)); if i % 2 == 0 { b.window(F3(0.1256, 0.375, 0), F3(0, 0, 0.0062), F3(0, 0.009, 0), F3(1, 0, 0)) } } } }
        b.at(F3(0, 0.24, 0)) { b.module(0.30, 0.070, blanket: 1) }; b.at(F3(0, 0.54, 0)) { b.module(0.20, 0.082, skin: 16) }; b.at(F3(0, 0.74, 0)) { b.module(0.26, 0.066, blanket: 2) }
        b.at(F3(0, 1.0, 0)) { b.ball(F3(0, 0.055, 0), 0.075, 0, sides: 34); for i in 0..<4 { let a = Float(i) * .pi / 2; b.up(F3(cos(a), 0, sin(a)) * 0.062 + F3(0, 0.055, 0), F3(cos(a), 0, sin(a))) { b.port(0.055, 0.034) } }; b.at(F3(0, 0.12, 0)) { b.port(0.05, 0.036) } }
        b.at(F3(0, -0.24, 0)) { b.at(turn(.pi, F3(1, 0, 0))) { b.module(0.28, 0.068, blanket: 2); b.at(F3(0, 0.28, 0)) { b.module(0.20, 0.078, skin: 16, blanket: 1) } } }
        // laboratory arms off the upper node, a cupola and a robot arm
        for (k, l, bl) in [(0.8, 0.26, 1), (3.94, 0.30, 2), (2.37, 0.20, -1)] as [(Float, Float, Float)] { b.up(F3(cos(k), 0, sin(k)) * 0.075 + F3(0, 0.64, 0), F3(cos(k), 0, sin(k))) { b.module(l, 0.052, blanket: bl); b.at(F3(0, l, 0)) { b.port(0.03, 0.03) } } }
        b.up(F3(cos(5.4) * 0.08, 0.64, sin(5.4) * 0.08), F3(cos(5.4), 0, sin(5.4))) { b.lathe([(0, 0.04), (0.02, 0.042), (0.026, 0.040), (0.05, 0.024), (0.052, 0.001)], 16, sides: 7); for i in 0..<7 { let a = (Float(i) + 0.5) / 7 * 2 * .pi; b.at(turn(-a, F3(0, 1, 0))) { b.window(F3(0.0312, 0.0385, 0), F3(0, 0, 0.010), simd_normalize(F3(-0.65, 1, 0)) * 0.011, simd_normalize(F3(1, 0.65, 0)), lit: 0.3) } } }
        do { let p = [F3(0.07, 0.86, 0), F3(0.16, 0.98, 0.05), F3(0.30, 0.96, 0.12), F3(0.40, 0.84, 0.15), F3(0.415, 0.80, 0.155)]; for i in 0..<4 { b.tube(p[i], p[i + 1], 0.0062, i == 1 || i == 2 ? 0 : 16, sides: 12); b.ball(p[i], 0.011, 16, sides: 14) }; b.box(p[4], F3(0.008, 0.012, 0.005), 18) }
        // the great beam with eight array wings and the radiators
        b.truss(F3(-1.55, 0.44, 0), F3(1.55, 0.44, 0), 0.030, bays: 44); for x in stride(from: Float(-1.4), through: 1.4, by: 0.1) where abs(x) > 0.12 { if b.r() < 0.75 { b.box(F3(x, 0.44 + b.r(-0.01, 0.02), b.r(-0.02, 0.02)), F3(b.r(0.012, 0.035), b.r(0.012, 0.03), b.r(0.012, 0.03)), [0, 1, 2, 16, 16, 18][Int(b.r() * 5.99)], pw: 0.03) } }
        for s in [-1, 1] as [Float] { for x in [0.77, 1.03, 1.29, 1.55] as [Float] { b.at(F3(s * x, 0.44, 0)) { b.lathe([(-0.034, 0.02), (-0.034, 0.024), (0.034, 0.024), (0.034, 0.02)], 16, sides: 18); let tilt = turn(.pi + 0.35, F3(0, 1, 0)); b.at(tilt) { b.at(F3(0, 0.04, 0)) { b.wing(0.80, 0.105) }; b.at(turn(.pi, F3(0, 0, 1))) { b.at(F3(0, 0.04, 0)) { b.wing(0.24, 0.105) } } } } }
            for z in [-1, 1] as [Float] { b.up(F3(s * 0.40, 0.44, z * 0.058), F3(0, 0.12, z)) { b.radiator(0.54, 0.10, n: 7); for k in [-0.06, 0.06] as [Float] { b.tube(F3(k, -0.030, 0), F3(k, 0.004, 0), 0.004, 3) } } } }
        // aft: reactor boom, propellant spheres, shadow shield, engines
        b.truss(F3(0, -0.72, 0), F3(0, -1.62, 0), 0.032, bays: 20); for i in 0..<6 { let a = Float(i) * 1.0472; let o = F3(cos(a) * 0.105, -0.86, sin(a) * 0.105); b.ball(o, 0.050, i % 2 == 0 ? 2 : 0, sides: 26); b.ball(o - F3(0, 0.115, 0), 0.050, i % 2 == 0 ? 0 : 1, sides: 26); b.tube(o, F3(cos(a) * 0.03, -0.92, sin(a) * 0.03), 0.003, 3) }; b.ringRail(-0.86, 0.157, 36); b.ringRail(-0.975, 0.157, 36)
        for i in 0..<4 { let a = Float(i) * .pi / 2 + 0.78; b.up(F3(cos(a), 0, sin(a)) * 0.095 + F3(0, -1.22, 0), F3(cos(a), -0.10, sin(a))) { b.radiator(0.38, 0.075, n: 6); for k in [-0.012, 0.012] as [Float] { b.tube(F3(k, -0.060, 0), F3(k, 0.004, 0), 0.0035, 3) } } }
        b.at(F3(0, -1.62, 0)) { b.lathe([(0, 0.02), (0.0, 0.10), (-0.02, 0.115), (-0.03, 0.115), (-0.03, 0.05)], 18, sides: 40); b.lathe([(-0.03, 0.05), (-0.18, 0.055), (-0.19, 0.03)].reversed(), 16, sides: 30); for i in 0..<3 { let a = Float(i) * 2.094, o = F3(cos(a) * 0.055, -0.19, sin(a) * 0.055); b.at(o) { let bell: [(Float, Float)] = [(-0.10, 0.044), (-0.075, 0.038), (-0.045, 0.028), (-0.02, 0.014), (0, 0.010), (0.03, 0.016), (0.04, 0.012)]; b.lathe(bell, 12, sides: 26, id: F2(0, 1)) } } }
        // aerials, dishes, lamps
        b.dish(F3(0.10, 0.90, -0.10), F3(0.4, 0.9, -0.5), 0.052); b.dish(F3(-0.56, 0.50, 0.03), F3(-0.2, 1, 0.5), 0.07); b.dish(F3(-0.11, -0.62, 0.05), F3(-1, -0.2, 0.5), 0.045); for _ in 0..<9 { let a = b.r(0, 6.283), y = b.r(-0.65, 0.95), o = F3(cos(a), 0, sin(a)); b.tube(o * 0.07 + F3(0, y, 0), o * b.r(0.13, 0.19) + F3(0, y + 0.02, 0), 0.0008, 3, sides: 4) }
        for (p, k, h) in [(F3(1.60, 0.44, 0), 0, 0.0), (F3(-1.60, 0.44, 0), 1, 0.5), (F3(0, 1.178, 0.03), 2, 0.2), (F3(0, -1.60, 0.12), 0, 0.7), (F3(0.0, 0.48, 0.036), 2, 0.4)] as [(F3, Float, Float)] { b.lamp(p, 0.006, k, h) }
        return b }
    static func ring() -> HB { let b = HB(9); let N = 24, R: Float = 1, q: Float = 0.062
        // habitat: 24 joined segments, two rows of windows, plates, collars
        for i in 0..<N { let a0 = Float(i) / Float(N) * 2 * .pi, a1 = Float(i + 1) / Float(N) * 2 * .pi, sd = F2(b.r() * 60, 0.05), dk = i % 6 == 3, nu = 8, nv = 28
            func P(_ a: Float, _ t: Float, _ rr: Float) -> (F3, F3) { let c = cos(t), s = sin(t), e: Float = 3.2, k = 1 / pow(pow(abs(c), e) + pow(abs(s), e), 1 / e); let x = c * k * rr, y = s * k * rr * 1.25; var nx = pow(abs(c), e - 1) * (c < 0 ? -1 : 1), ny = pow(abs(s), e - 1) * (s < 0 ? -1 : 1); let l = hypot(nx, ny); nx /= l; ny /= l; return (F3(cos(a) * (R + x), y, sin(a) * (R + x)), F3(cos(a) * nx, ny, sin(a) * nx)) }
            for u in 0..<nu { for v in 0..<nv { let aa = mix(a0, a1, Float(u) / Float(nu)), ab = mix(a0, a1, Float(u + 1) / Float(nu)), ta = Float(v) / Float(nv) * 2 * .pi, tb = Float(v + 1) / Float(nv) * 2 * .pi; let tm = (Float(v) + 0.5) / Float(nv), side = abs(tm - 0.25) < 0.10 || abs(tm - 0.75) < 0.10; _ = side
                let inner = tm > 0.36 && tm < 0.64, mt: Float = inner ? 20 : dk ? 16 : 0; func uv(_ a: Float, _ t: Float) -> F2 { inner ? F2(a, (t / (2 * .pi) - 0.36) / 0.28) : F2(a, t * q) }
                let ps = [(aa, ta), (ab, ta), (ab, tb), (aa, tb)]; for k in [0, 1, 2, 0, 2, 3] { let (p, n) = P(ps[k].0, ps[k].1, q); b.add(p, n, mt, uv(ps[k].0, ps[k].1), sd) } } }
            // collar between segments
            for v in 0..<nv { let ta = Float(v) / Float(nv) * 2 * .pi, tb = Float(v + 1) / Float(nv) * 2 * .pi, w: Float = 0.010; for (x0, x1, r0, r1) in [(-w, -w * 0.7, q, q * 1.10), (-w * 0.7, w * 0.7, q * 1.10, q * 1.10), (w * 0.7, w, q * 1.10, q)] as [(Float, Float, Float, Float)] { let ps = [(a0 + x0, ta, r0), (a0 + x1, ta, r1), (a0 + x1, tb, r1), (a0 + x0, tb, r0)]; let tilt = (r1 - r0) / (x1 - x0); for k in [0, 1, 2, 0, 2, 3] { let (p, n) = P(ps[k].0, ps[k].1, ps[k].2), tg = F3(-sin(ps[k].0), 0, cos(ps[k].0)); b.add(p, simd_normalize(n - tg * tilt), 18, F2(), sd) } } }
            // equipment on the outside and the flanks
            let am = (a0 + a1) / 2; b.at(turn(-am, F3(0, 1, 0))) {
                b.box(F3(R + q + 0.010, 0, 0), F3(0.012, 0.036, 0.058), i % 3 == 0 ? 2 : 16, pw: 0.03); for _ in 0..<7 { b.box(F3(R + q + 0.004, b.r(-0.062, 0.062), b.r(-0.11, 0.11)), F3(b.r(0.004, 0.013), b.r(0.004, 0.014), b.r(0.005, 0.02)), [0, 16, 18, 1, 2, 16][Int(b.r() * 5.99)], pw: 0.02) }
                for s in [-1, 1] as [Float] { for _ in 0..<6 { b.box(F3(R + b.r(-0.036, 0.036), s * (q * 1.25 + 0.001), b.r(-0.11, 0.11)), F3(b.r(0.004, 0.014), b.r(0.003, 0.009), b.r(0.005, 0.018)), [0, 16, 18, 16, 2, 3][Int(b.r() * 5.99)], pw: 0.02) }
                    for x in [-0.046, 0.046] as [Float] { b.tube(F3(R + x, s * (q * 1.25 + 0.005), -0.12), F3(R + x, s * (q * 1.25 + 0.005), 0.12), 0.0012, 3, sides: 4) } }
                if i % 2 == 0 { b.up(F3(R + q + 0.02, 0, 0), F3(1, 0, 0)) { b.radiator(0.17, 0.052, n: 3) } } else { b.up(F3(R + q + 0.02, 0, 0), F3(1, 0, 0)) { b.lathe([(0, 0.02), (0.012, 0.022), (0.03, 0.018), (0.032, 0.001)], 1, sides: 18) } }
                b.lamp(F3(R + q * 1.02, q * 1.22, 0.128), 0.0035, i % 2 == 0 ? 0 : 1, Float(i) / 24) } }
        // spokes: lift shafts inside girders, stayed by cables
        for i in 0..<4 { let a = Float(i) * .pi / 2 + 0.26, o = F3(cos(a), 0, sin(a)), side = F3(-sin(a), 0, cos(a)); b.up(o * 0.135, o) { b.lathe([(0, 0.026), (0.80, 0.026)], 0, sides: 20, id: F2(3, 0.03)); for y in stride(from: Float(0.06), to: 0.8, by: 0.105) { b.lathe([(y - 0.005, 0.026), (y - 0.004, 0.030), (y + 0.004, 0.030), (y + 0.005, 0.026)], 16, sides: 20) }; for k in 0..<13 { b.window(F3(0.0262, 0.05 + Float(k) * 0.058, 0), F3(0, 0, 0.0035), F3(0, 0.010, 0), F3(1, 0, 0)) } }; b.truss(o * 0.135, o * 0.94, 0.040, bays: 15, 0.0018)
            for s in [-1, 1] as [Float] { b.tube(o * 0.16 + side * s * 0.05, (o * cos(0.42) + side * s * sin(0.42)) * 0.945, 0.0013, 3, sides: 4); b.tube(o * 0.13 + F3(0, s * 0.10, 0), o * 0.94 + F3(0, s * 0.06, 0), 0.0013, 3, sides: 4) } }
        // hub bearing
        b.lathe([(-0.055, 0.128), (-0.055, 0.150), (-0.045, 0.158), (0.045, 0.158), (0.055, 0.150), (0.055, 0.128)], 16, sides: 56); b.lathe([(-0.020, 0.159), (-0.018, 0.162), (0.018, 0.162), (0.020, 0.159)], 10, sides: 56)
        // the name, large, on the rim
        for k in 0..<3 { let c = Float(k) * 2.094 + 0.65, n = 12; for i in 0..<n { let a = c + (Float(i) / Float(n) - 0.5) * 0.44, d: Float = 0.44 / Float(n), y: Float = q * 1.25 + 0.0016; func P(_ x: Float, _ rr: Float) -> F3 { F3(cos(x) * rr, y, sin(x) * rr) }; let u0 = Float(i) / Float(n), u1 = Float(i + 1) / Float(n); b.quad(P(a, 0.978), P(a + d, 0.978), P(a + d, 1.026), P(a, 1.026), F3(0, 1, 0), 22, [F2(1 - u0, 0.0), F2(1 - u1, 0.0), F2(1 - u1, 0.25), F2(1 - u0, 0.25)], F2()) } }
        return b }
    static func scope() -> HB { let b = HB(21) // telescope looks along +y; mirror at y = -0.16
        b.lathe([(-0.20, 0.108), (0.26, 0.108)], 2, sides: 56, id: F2(4, 0)); b.lathe([(-0.42, 0.03), (-0.42, 0.115), (-0.41, 0.128), (-0.22, 0.128), (-0.20, 0.108)], 2, sides: 48, id: F2(8, 0)); for y in [-0.10, 0.03, 0.16, 0.255] as [Float] { b.lathe([(y - 0.006, 0.108), (y - 0.004, 0.113), (y + 0.004, 0.113), (y + 0.006, 0.108)], 16, sides: 56) }; b.lathe([(-0.44, 0.02), (-0.42, 0.09), (-0.42, 0.03)], 18, sides: 40)
        b.lathe([(0.26, 0.108), (0.262, 0.106), (0.26, 0.103)], 3, sides: 56); b.lathe([(0.26, 0.103), (-0.17, 0.103)], 6, sides: 56); for i in 0..<9 { let y = 0.23 - Float(i) * 0.044; b.lathe([(y + 0.002, 0.103), (y, 0.094), (y - 0.001, 0.103)], 6, sides: 56) }
        do { let n = 56; for i in 0..<n { let a = Float(i) / Float(n) * 2 * .pi, c = Float(i + 1) / Float(n) * 2 * .pi; b.add(F3(0, -0.166, 0), F3(0, 1, 0), 11, F2(), F2()); b.add(F3(cos(a), 0, sin(a)) * 0.0995 + F3(0, -0.16, 0), simd_normalize(F3(-cos(a) * 0.12, 1, -sin(a) * 0.12)), 11, F2(cos(a), sin(a)), F2()); b.add(F3(cos(c), 0, sin(c)) * 0.0995 + F3(0, -0.16, 0), simd_normalize(F3(-cos(c) * 0.12, 1, -sin(c) * 0.12)), 11, F2(cos(c), sin(c)), F2()) } }
        // the open lid, arrays, aerials, bays
        b.at(F3(0.108, 0.262, 0)) { b.at(turn(-1.92, F3(0, 0, 1))) { b.at(F3(-0.108, 0, 0)) { b.lathe([(0, 0.001), (0, 0.106), (0.004, 0.110), (0.008, 0.106), (0.008, 0.001)], 2, sides: 44) } } }
        for s in [-1, 1] as [Float] { b.tube(F3(0, -0.02, s * 0.108), F3(0, -0.02, s * 0.20), 0.006, 3, sides: 10); b.box(F3(0, -0.02, s * 0.20), F3(0.012, 0.03, 0.01), 16); b.panel(F3(0, -0.02, s * 0.36), F3(0, 0, -0.145), F3(0.02, 0.17, 0), 4, n: 6); for y in [-0.19, 0.15] as [Float] { b.tube(F3(y * 0.118, y, s * 0.215), F3(y * 0.118, y, s * 0.505), 0.0022, 3) }; b.tube(F3(s * 0.108, 0.02, 0), F3(s * 0.19, 0.03, 0), 0.0025, 3); b.dish(F3(s * 0.20, 0.035, 0), F3(s, 0.3, 0.2), 0.030) }
        for i in 0..<12 { let a = Float(i) * 0.5236; b.at(turn(-a, F3(0, 1, 0))) { b.box(F3(0.128, -0.315, 0), F3(0.003, 0.08, 0.026), i % 4 == 0 ? 1 : 16, pw: 0.03); b.tube(F3(0.116, -0.19, 0.02), F3(0.116, 0.24, 0.02), 0.0009, i % 3 == 0 ? 10 : 3, sides: 4) } }
        b.lamp(F3(-0.115, 0.255, 0), 0.0035, 1, 0.3); return b }
    /// Winged crew shuttle, nose along +z.
    static func shuttle() -> HB { let b = HB(31)
        let st: [(Float, Float, Float, Float)] = [(-0.140, 0.026, -0.016, 0.034), (-0.10, 0.0275, -0.018, 0.036), (0.02, 0.0275, -0.019, 0.034), (0.065, 0.0265, -0.0185, 0.034), (0.085, 0.0245, -0.0175, 0.031), (0.105, 0.0205, -0.0155, 0.022), (0.125, 0.0135, -0.012, 0.010), (0.138, 0.0065, -0.0085, 0.002), (0.143, 0.001, -0.005, -0.003)], n = 28
        func P(_ i: Int, _ a: Float) -> F3 { let q = st[min(max(i, 0), st.count - 1)], c = cos(a), s = sin(a), e: Float = s < 0 ? 5 : 2.5, k = 1 / pow(pow(abs(c), e) + pow(abs(s), e), 1 / e), my = q.2 + (q.3 - q.2) * 0.38; return F3(c * k * q.1, my + s * k * (s > 0 ? q.3 - my : my - q.2), q.0) }
        for i in 0..<st.count - 1 { for j in 0..<n { let a = Float(j) / Float(n) * 2 * .pi, c = Float(j + 1) / Float(n) * 2 * .pi; func N(_ i: Int, _ a: Float) -> F3 { simd_normalize(simd_cross(P(i, a + 0.02) - P(i, a - 0.02), P(i + 1, a) - P(i - 1, a))) }; let q = [(i, a), (i, c), (i + 1, c), (i + 1, a)], low = sin((a + c) / 2) < -0.35 || i > 6; for k in [0, 1, 2, 0, 2, 3] { let p = P(q[k].0, q[k].1); b.add(p, N(q[k].0, q[k].1), low ? 15 : 0, F2(p.z, q[k].1 * 0.028), F2(7, 0.02)) } } }
        for j in 0..<n { let a = Float(j) / Float(n) * 2 * .pi, c = Float(j + 1) / Float(n) * 2 * .pi; for p in [F3(0, 0.008, -0.140), P(0, a), P(0, c)] { b.add(p, F3(0, 0, -1), 18, F2(p.x, p.y), F2()) } }
        for s in [-1, 1] as [Float] { func W(_ x: Float, _ z: Float, _ y: Float) -> F3 { F3(s * x, y, z) } // delta wing with thickness
            let top = [W(0.024, 0.055, -0.013), W(0.045, 0.0, -0.013), W(0.098, -0.085, -0.012), W(0.098, -0.118, -0.012), W(0.024, -0.128, -0.011)], bot = top.map { $0 - F3(0, 0.0055, 0) }; for k in 1..<4 { for p in [top[0], top[k], top[k + 1]] { b.add(p, F3(0, 1, 0), 0, F2(p.x, p.z), F2(2, 0.022)) }; for p in [bot[0], bot[k], bot[k + 1]] { b.add(p, F3(0, -1, 0), 15, F2(p.x, p.z), F2()) } }; for k in 0..<4 { b.quad(top[k], top[k + 1], bot[k + 1], bot[k], simd_normalize(F3(s * 0.8, 0, k < 2 ? 0.6 : -0.4)), 15, [F2(), F2(), F2(), F2()], F2()) }
            b.at(F3(s * 0.017, 0.034, -0.118)) { b.at(turn(.pi / 2, F3(1, 0, 0))) { b.lathe([(-0.03, 0.006), (-0.026, 0.0115), (0.012, 0.0115), (0.05, 0.006), (0.056, 0.001)], 0, sides: 18) } }
            for (x, y, rr) in [(s * 0.012, 0.0, 0.0105), (s * 0.017, 0.034, 0.006)] as [(Float, Float, Float)] { b.at(F3(x, y, -0.140)) { b.at(turn(-.pi / 2, F3(1, 0, 0))) { b.lathe([(0.026, rr), (0.014, rr * 0.8), (0, rr * 0.35)], 12, sides: 20, id: F2(0, 0.4)) } } }
            for k in 0..<3 { b.window(F3(s * 0.0268, 0.013, 0.045 - Float(k) * 0.012), F3(0, 0, 0.0035), F3(0, 0.003, 0), F3(s, 0, 0), lit: 0.4) } }
        b.at(F3(0, 0.020, -0.140)) { b.at(turn(-.pi / 2, F3(1, 0, 0))) { b.lathe([(0.026, 0.0105), (0.014, 0.0084), (0, 0.0037)], 12, sides: 20, id: F2(0, 0.4)) } }
        for x in [-0.0105, 0, 0.0105] as [Float] { let y: Float = 0.0265, z: Float = 0.0965; b.window(F3(x, y, z), F3(0.0044, 0, x == 0 ? 0 : -0.0016 * (x > 0 ? 1 : -1)), F3(0, 0.0032, -0.0042), simd_normalize(F3(x * 20, 0.75, 0.62)), lit: 0.35) }
        do { let f = [F3(0, 0.034, -0.085), F3(0, 0.090, -0.138), F3(0, 0.090, -0.156), F3(0, 0.034, -0.140)]; for s in [-1, 1] as [Float] { let o = F3(s * 0.0022, 0, 0); b.quad(f[0] + o, f[1] + o, f[2] + o, f[3] + o, F3(s, 0, 0), 0, f.map { F2($0.z, $0.y) }, F2(1, 0.02)) }; for k in 0..<4 { let p = f[k], q = f[(k + 1) % 4], w = F3(0.0022, 0, 0); b.quad(p - w, p + w, q + w, q - w, F3(0, 0.7, k == 0 ? 0.7 : -0.7), 15, [F2(), F2(), F2(), F2()], F2()) } }
        b.box(F3(0, 0.034, 0.02), F3(0.021, 0.003, 0.055), 16, pw: 0.018); b.lamp(F3(0.099, -0.013, -0.1), 0.0022, 1, -1); b.lamp(F3(-0.099, -0.013, -0.1), 0.0022, 0, -1); return b }
    /// A spacewalker, 0.018 tall in station units, built at 1 = that height. Facing +z.
    static func walker() -> HB { let b = HB(41); let s: Float = 0.018; b.at(M44(diagonal: F4(s, s, s, 1))) {
        b.ball(F3(0, 0.82, 0.01), 0.125, 13, sides: 26); b.ball(F3(0, 0.82, 0.045), 0.108, 14, sides: 26, sq: F3(1, 0.86, 0.95)); b.box(F3(0, 0.58, 0), F3(0.16, 0.15, 0.10), 13, b: 0.55); b.box(F3(0, 0.62, -0.17), F3(0.17, 0.21, 0.085), 0, b: 0.25, pw: 0.12); b.box(F3(0, 0.60, 0.125), F3(0.095, 0.06, 0.035), 16, b: 0.3, pw: 0.05); b.box(F3(0, 0.40, 0), F3(0.14, 0.07, 0.10), 13, b: 0.6)
        func limb(_ p: [F3], _ rr: [Float]) { for i in 0..<p.count - 1 { b.ball(p[i], rr[i] * 1.03, 13, sides: 16); let l = simd_length(p[i + 1] - p[i]); b.up(p[i], (p[i + 1] - p[i]) / l) { b.lathe([(0, rr[i]), (l * 0.42, rr[i] * 1.02), (l * 0.46, rr[i] * 0.93), (l * 0.5, rr[i] * 1.0), (l, rr[i + 1])], 13, sides: 16) } } }
        limb([F3(0.19, 0.68, 0), F3(0.29, 0.52, 0.08), F3(0.21, 0.44, 0.27)], [0.066, 0.056, 0.046]); limb([F3(-0.19, 0.68, 0), F3(-0.34, 0.60, 0.10), F3(-0.36, 0.72, 0.27)], [0.066, 0.056, 0.046]); limb([F3(0.085, 0.36, 0), F3(0.12, 0.16, 0.10), F3(0.12, -0.04, -0.02)], [0.080, 0.066, 0.055]); limb([F3(-0.085, 0.36, 0), F3(-0.10, 0.15, 0.04), F3(-0.12, -0.03, -0.12)], [0.080, 0.066, 0.055])
        for p in [F3(0.12, -0.075, 0.01), F3(-0.12, -0.065, -0.09)] { b.box(p, F3(0.05, 0.032, 0.085), 16, b: 0.4) }; for p in [F3(0.20, 0.43, 0.30), F3(-0.36, 0.74, 0.30)] { b.ball(p, 0.045, 16, sides: 12) }; b.lathe([(0.30, 0.0), (0.30, 0.081), (0.325, 0.081), (0.325, 0.0)], 10, sides: 14)
        for x in [-0.13, 0.13] as [Float] { b.box(F3(x, 0.90, 0.02), F3(0.022, 0.022, 0.05), 16); b.ball(F3(x, 0.90, 0.075), 0.014, 8, sides: 8) }; b.box(F3(-0.30, 0.80, 0.36), F3(0.05, 0.10, 0.02), 18, b: 0.2) }
        return b }
    /// Small robot tug, forward +z.
    static func tug() -> HB { let b = HB(51); b.box(F3(), F3(0.022, 0.016, 0.026), 0, b: 0.35, pw: 0.016); b.box(F3(0, 0.020, -0.004), F3(0.014, 0.005, 0.016), 16, pw: 0.01); for s in [-1, 1] as [Float] { b.ball(F3(s * 0.030, 0, -0.012), 0.013, 1, sides: 20); b.path([F3(s * 0.018, -0.008, 0.024), F3(s * 0.034, -0.012, 0.045), F3(s * 0.016, -0.006, 0.066)], 0.0026, 16, sides: 8); b.window(F3(s * 0.009, 0.004, 0.0262), F3(0.006, 0, 0), F3(0, 0.005, 0), F3(0, 0, 1), lit: 0.3); b.lamp(F3(s * 0.018, 0.014, 0.024), 0.0018, 2, -1); b.panel(F3(s * 0.062, 0.004, -0.004), F3(0.020, 0, 0), F3(0, 0, 0.018), 4) }; b.box(F3(0, 0.0, 0.10), F3(0.030, 0.030, 0.034), 2, b: 0.1); b.box(F3(0, 0, 0.10), F3(0.0315, 0.004, 0.0355), 10); b.at(F3(0, 0, -0.026)) { b.at(turn(-.pi / 2, F3(1, 0, 0))) { b.lathe([(0.016, 0.009), (0.006, 0.006), (0, 0.003)], 12, sides: 16, id: F2(0, 1)) } }; return b }
    /// Deep-space probe: big dish along +y, decagonal bus, booms and a nuclear generator.
    static func probe() -> HB { let b = HB(61); b.dish(F3(0, 0.12, 0), F3(0, 1, 0), 0.36); b.lathe([(-0.06, 0.001), (-0.06, 0.15), (0.05, 0.15), (0.05, 0.001)], 1, sides: 10); for i in 0..<10 { let a = (Float(i) + 0.5) * 0.6283; b.at(turn(-a, F3(0, 1, 0))) { b.box(F3(0.145, -0.005, 0), F3(0.006, 0.046, 0.036), i % 3 == 0 ? 0 : i % 3 == 1 ? 18 : 2, pw: 0.03) } }
        b.truss(F3(0.14, 0, 0), F3(1.5, 0.05, 0), 0.016, bays: 44, 0.0013); b.box(F3(1.5, 0.05, 0), F3(0.02, 0.03, 0.02), 1); b.truss(F3(-0.14, 0, 0), F3(-0.62, -0.06, 0.1), 0.022, bays: 14, 0.0018); b.up(F3(-0.60, -0.06, 0.1), simd_normalize(F3(-1, -0.1, 0.18))) { for k in 0..<3 { b.at(F3(0, Float(k) * 0.13, 0)) { b.lathe([(0, 0.03), (0.005, 0.036), (0.11, 0.036), (0.115, 0.03)], 18, sides: 18); for i in 0..<6 { let a = Float(i) * 1.047; b.at(turn(-a, F3(0, 1, 0))) { b.box(F3(0.05, 0.057, 0), F3(0.018, 0.05, 0.0016), 18) } } } } }
        b.truss(F3(0.02, 0, 0.14), F3(0.08, -0.08, 0.62), 0.018, bays: 14, 0.0015); b.at(F3(0.08, -0.08, 0.65)) { b.box(F3(), F3(0.06, 0.05, 0.045), 2, pw: 0.03); for (x, r) in [(-0.028, 0.022), (0.03, 0.015)] as [(Float, Float)] { b.at(F3(x, -0.05, 0)) { b.at(turn(.pi, F3(1, 0, 0))) { b.lathe([(0, r), (0.07, r), (0.07, r * 0.8), (0.01, r * 0.8)], 18, sides: 18); b.lathe([(0.03, r * 0.8), (0.0301, 0.0005)], 14, sides: 18) } } } }
        for s in [-1, 1] as [Float] { b.tube(F3(s * 0.05, -0.05, -0.12), F3(s * 0.8, -0.35, -0.9), 0.002, 3, sides: 5) }; b.box(F3(0.0, -0.005, 0.158), F3(0.03, 0.03, 0.002), 14, b: 0.05); b.at(F3(0, -0.06, 0)) { b.at(turn(.pi, F3(1, 0, 0))) { b.lathe([(0.05, 0.03), (0.02, 0.02), (0, 0.01)], 12, sides: 20) } }; return b }
    /// Rocks and ice for the rings.
    static func rock(_ seed: Int) -> HB { let b = HB(seed); let n = 20, m = 12, o = F3(b.r() * 90, b.r() * 90, b.r() * 90); func P(_ i: Int, _ j: Int) -> F3 { let a = Float(i % n) / Float(n) * 2 * .pi, c = (Float(j) / Float(m) - 0.5) * .pi, d = F3(cos(a) * cos(c), sin(c), sin(a) * cos(c)); let q = d * 2.1 + o; let k: Float = 0.80 + 0.15 * sin(q.x * 1.3 + sin(q.y * 1.1) * 1.2) + 0.09 * sin(q.z * 2.3 + q.x) + 0.035 * sin(q.y * 4.3 + q.z * 2); return d * k * F3(1, 0.72, 0.86) }
        for j in 0..<m { for i in 0..<n { let q = [P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1)]; func N(_ i: Int, _ j: Int) -> F3 { let a = P(i + 1, j) - P(i + n - 1, j), c = P(i, min(j + 1, m)) - P(i, max(j - 1, 0)), x = simd_cross(c, a), l = simd_length(x); return l > 1e-5 ? x / l : F3(0, j == 0 ? -1 : 1, 0) }; let k = [N(i, j), N(i + 1, j), N(i + 1, j + 1), N(i, j + 1)]; for t in [0, 1, 2, 0, 2, 3] { b.add(q[t], simd_dot(k[t], q[t]) < 0 ? -k[t] : k[t], 19, F2(), F2(Float(seed), Float(seed % 2))) } } }
        return b }
}

/// Smooth path through timed keys (centripetal enough for a camera): t, position, target.
struct Track { var k: [(Float, F3, F3)]
    func at(_ t: Float) -> (F3, F3) { let n = k.count; if t <= k[0].0 { return (k[0].1, k[0].2) }; if t >= k[n - 1].0 { return (k[n - 1].1, k[n - 1].2) }; var i = 0; while t > k[i + 1].0 { i += 1 }
        let a = k[max(i - 1, 0)], b = k[i], c = k[i + 1], d = k[min(i + 2, n - 1)], h = c.0 - b.0, u = (t - b.0) / h, u2 = u * u, u3 = u2 * u; func H(_ p0: F3, _ p1: F3, _ p2: F3, _ p3: F3) -> F3 { let m1 = i == 0 ? F3() : (p2 - p0) / (c.0 - a.0) * h, m2 = i + 2 >= n ? F3() : (p3 - p1) / (d.0 - b.0) * h; let e = p1 * (2 * u3 - 3 * u2 + 1) + m1 * (u3 - 2 * u2 + u); return e + p2 * (3 * u2 - 2 * u3) + m2 * (u3 - u2) }
        return (H(a.1, b.1, c.1, d.1), H(a.2, b.2, c.2, d.2)) } }

final class VoyageScene: Scene {
    static let back: Float = 300, cycle: Float = 428           // seconds: station 0, deep field 50, nursery 80, supernova 114, storms 154, rings 190, ringworld 226, merger 264, the hole again 300
    private static let white = F3(1.0, 0.86, 0.72) * 0.62
    let g: Gfx
    private struct Part { var buf: MTLBuffer, n: Int }
    private var parts: [Part] = [], rocks: [Part] = []
    private let ps, taa, taan, deep, dg, sun, neb, nebc, ringP, novaP, novaC, stormP, stormC, hoopP, mergeP: MTLRenderPipelineState, hw, hwbg, gl, shp: MTLRenderPipelineState
    private let ds, dsOff, dsRead, dsSh: MTLDepthStencilState, noise, sky, shadow, letters: MTLTexture, gals, suns: MTLBuffer
    private var hist: [MTLTexture] = [], nh: [MTLTexture] = [], flip = 0, cut = true, lastT: Float = -1, ms: MTLTexture!, dp: MTLTexture!, portal: MTLTexture!, size = (0, 0)
    private var f = FrameU(), stream = [F4](repeating: F4(), count: 20), flare: Float = 0, act = 0, glare: Float = 0
    var look: Look { act == 1 || act == 2 ? Look(exposure: 1.05, bloom: 0.10, saturation: 1.15, vignette: 0.35, aberration: 0.0010, grain: 0.010) : Look(exposure: 1.0, bloom: 0.10 + 0.04 * flare, saturation: 1.18, vignette: 0.42, aberration: 0.0014, grain: 0.012) }
    var maxPixels: Int { g.weak ? 1_300_000 : 4_200_000 }

    init(_ g: Gfx) throws {
        self.g = g
        ps = try g.render("fsq_vs", "v2_fs"); taa = try g.render("fsq_vs", "taa_fs"); taan = try g.render("fsq_vs", "taan_fs"); deep = try g.render("fsq_vs", "deep_fs"); dg = try g.render("dg_vs", "dg_fs", blend: .add); sun = try g.render("sun_vs", "sun_fs", blend: .add)
        neb = try g.render("fsq_vs", "neb_fs"); nebc = try g.render("fsq_vs", "nebc_fs"); ringP = try g.render("fsq_vs", "ring_fs"); novaP = try g.render("fsq_vs", "nova_fs"); novaC = try g.render("fsq_vs", "novac_fs"); stormP = try g.render("fsq_vs", "storm_fs"); stormC = try g.render("fsq_vs", "stormc_fs"); hoopP = try g.render("fsq_vs", "rw_fs"); mergeP = try g.render("fsq_vs", "merge_fs")
        hw = try g.render("hw_vs", "hw_fs", depth: true, samples: 4); hwbg = try g.render("fsq_vs", "bg_fs", depth: true, samples: 4); gl = try g.render("gl_vs", "gl_fs", depth: true, samples: 4, blend: .add)
        let sd = MTLRenderPipelineDescriptor(); sd.vertexFunction = try g.function("hwsh_vs"); sd.depthAttachmentPixelFormat = .depth32Float; shp = try g.device.makeRenderPipelineState(descriptor: sd)
        func dss(_ c: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = c; d.isDepthWriteEnabled = w; return g.device.makeDepthStencilState(descriptor: d)! }
        ds = dss(.greater, true); dsOff = dss(.always, false); dsRead = dss(.greater, false); dsSh = dss(.less, true)
        let d = MTLTextureDescriptor(); d.textureType = .type3D; d.pixelFormat = .rg16Float; d.width = 96; d.height = 96; d.depth = 96; d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
        noise = g.device.makeTexture(descriptor: d)!; sky = g.tex(g.weak ? 2048 : 4096, g.weak ? 1024 : 2048, .rgba16Float, [.shaderRead, .shaderWrite, .renderTarget], mips: true)
        let sz = g.weak ? 2048 : 4096, td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: sz, height: sz, mipmapped: false); td.usage = [.renderTarget, .shaderRead]; td.storageMode = .private; shadow = g.device.makeTexture(descriptor: td)!
        letters = Self.lettering(g.device)
        var rs = HB(99); // galaxies we fly past
        var gi: [DIn] = []; while gi.count < 1500 { let p = F3(rs.r(-34, 34), rs.r(-22, 22), rs.r(-116, 4)); if hypot(p.x, p.y) < 2.6 || simd_length(p - F3(0, 0, -104)) < 13 { continue }; let n = simd_normalize(F3(rs.r(-1, 1), rs.r(-1, 1), rs.r(-1, 1)) + 0.01), big = rs.r(); gi.append(DIn(a: F4(p, 0.25 + 1.5 * big * big * big), n: F4(n, rs.r(0.5, 1.3)), h: F4(rs.r(), rs.r(), rs.r(), rs.r()))) }
        gals = g.device.makeBuffer(bytes: gi, length: gi.count * MemoryLayout<DIn>.stride, options: .storageModeShared)!
        // the one we fly into: old suns in the bulge, young ones along two arms, dark dust between, pink nurseries
        rs = HB(123); var su: [GIn] = []; let N = g.weak ? 40_000 : 130_000; su.reserveCapacity(N)
        func gauss() -> Float { (rs.r() + rs.r() + rs.r() + rs.r() - 2) * 0.86 }
        while su.count < N { let i = su.count, k = rs.r(); let gas = i < 2600, bulge = k < 0.20 && !gas; var r: Float, th: Float, y: Float, c: F3, s: Float
            if bulge { r = abs(gauss()) * 0.16; th = rs.r(0, 6.283); y = gauss() * 0.10 * exp(-r * 3); c = F3(1.0, 0.70, 0.42) * 0.55; s = 0.0042 }
            else { r = 0.07 - log(max(rs.r(), 1e-4)) * 0.27; if r > 0.85 + 0.45 * rs.r() { continue }; let arm = rs.r() < (gas ? 0.95 : 0.60), off = gauss() * (gas ? 0.26 : 0.40), minor = rs.r() < 0.30; th = (arm ? log(r + 0.05) * 3.9 + (rs.r() < 0.5 ? 0 : .pi) + (minor ? 1.45 + 0.5 * r : 0) + off + (0.10 * sin(r * 31) + 0.06 * sin(r * 57 + 1)) * smooth(0.15, 0.5, r) : rs.r(0, 6.283)); y = gauss() * 0.018 * (gas ? 0.7 : 1); let young = arm && abs(off) < 0.16
                c = young ? mix(F3(0.45, 0.62, 1.25), F3(0.85, 0.9, 1.2), rs.r()) * 0.75 : F3(1.0, 0.78, 0.52) * 0.34; s = young && rs.r() < 0.02 ? 0.011 : rs.r(0.0030, 0.0050); if gas { let pink = rs.r() < 0.22 && r > 0.2; c = pink ? F3(1.3, 0.30, 0.50) * 0.055 : F3(0.35, 0.50, 1.0) * 0.020; s = pink ? rs.r(0.012, 0.03) : rs.r(0.05, 0.11) } }
            su.append(GIn(a: F4(r, th, y, s), b: F4(c, gas ? 1 : 0))) }
        suns = g.device.makeBuffer(bytes: su, length: su.count * MemoryLayout<GIn>.stride, options: .storageModeShared)!
        let c = g.queue.makeCommandBuffer()!
        g.run(c, try g.compute("bake_noise"), MTLSize(width: 96, height: 96, depth: 96)) { $0.setTexture(noise, index: 0) }
        g.run(c, try g.compute("bake_sky"), MTLSize(width: sky.width, height: sky.height, depth: 1)) { $0.setTexture(sky, index: 0) }
        if let b = c.makeBlitCommandEncoder() { b.generateMipmaps(for: sky); b.endEncoding() }; c.commit()
        let ao = try g.compute("ao_add"); func make(_ h: HB) throws -> Part { let p = Part(buf: g.device.makeBuffer(bytes: h.v, length: h.v.count * MemoryLayout<SVt>.stride, options: .storageModeShared)!, n: h.v.count); bake(p, h.v, ao); return p }
        parts = try [Yard.core(), Yard.ring(), Yard.scope(), Yard.shuttle(), Yard.walker(), Yard.tug(), Yard.probe()].map(make); rocks = try (0..<6).map { try make(Yard.rock(70 + $0)) }
    }
    /// How much open sky each vertex sees, from many shadow views at once.
    private func bake(_ p: Part, _ v: [SVt], _ ao: MTLComputePipelineState) {
        var lo = F3(repeating: 1e9), hi = F3(repeating: -1e9); for q in v { let k = F3(q.x, q.y, q.z); lo = simd_min(lo, k); hi = simd_max(hi, k) }; let c = (lo + hi) / 2, R = simd_length(hi - lo) / 2 * 1.01, N = g.weak ? 32 : 72
        let acc = g.device.makeBuffer(length: p.n * 8, options: .storageModeShared)!, cmd = g.queue.makeCommandBuffer()!
        for i in 0..<N { let y = 1 - (Float(i) + 0.5) / Float(N) * 2, a = Float(i) * 2.39996, d = F3(cos(a) * sqrt(1 - y * y), y, sin(a) * sqrt(1 - y * y)); let S = Self.ortho(d, c, R); shade(cmd, S, [(p, ObjU())])
            g.run(cmd, ao, MTLSize(width: p.n, height: 1, depth: 1)) { e in e.uni(AoU(s: S, d: F4(d, 0), n: UInt32(p.n), last: i == N - 1 ? 1 : 0)); e.setBuffer(p.buf, offset: 0, index: 1); e.setBuffer(acc, offset: 0, index: 2); e.setTexture(shadow, index: 0) } }
        cmd.commit()
    }
    private static func ortho(_ L: F3, _ c: F3, _ R: Float) -> M44 { let b = basis(L, abs(L.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0)); return M44(rows: [F4(b.0 / R, -simd_dot(b.0, c) / R), F4(b.2 / R, -simd_dot(b.2, c) / R), F4(-L / (2 * R), simd_dot(L, c) / (2 * R) + 0.5), F4(0, 0, 0, 1)]) }
    private func shade(_ cmd: MTLCommandBuffer, _ S: M44, _ o: [(Part, ObjU)]) {
        let d = MTLRenderPassDescriptor(); d.depthAttachment.texture = shadow; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .store
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }; e.setRenderPipelineState(shp); e.setDepthStencilState(dsSh); e.setDepthBias(0, slopeScale: 1.2, clamp: 0.01); var s = S; e.setVertexBytes(&s, length: 64, index: 0)
        for (p, u) in o { var q = u; e.setVertexBuffer(p.buf, offset: 0, index: 1); e.setVertexBytes(&q, length: MemoryLayout<ObjU>.stride, index: 2); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: p.n) }; e.endEncoding()
    }
    private static func lettering(_ dev: MTLDevice) -> MTLTexture { let W = 2048, H = 1024, c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!; c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let s = NSAttributedString(string: "HALCYON  STATION", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 190, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]), l = CTLineCreateWithAttributedString(s), w = CTLineGetTypographicBounds(l, nil, nil, nil); c.translateBy(x: 40, y: CGFloat(H) - 190); c.scaleBy(x: CGFloat(W - 80) / CGFloat(w), y: 1); c.textPosition = .zero; CTLineDraw(l, c)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: W, height: H, mipmapped: false), t = dev.makeTexture(descriptor: d)!; t.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: W); return t }

    /// Parabolic fall: time from closest approach -> point in the orbit plane (Barker's equation).
    private func orbit(_ tau: Float) -> F3 {
        let q: Float = 4.6, w = tau * 0.155, b = 1.5 * w, a = cbrt(b + sqrt(b * b + 1)), D = a - 1 / a
        let nu = 2 * atan(D), r = q * (1 + D * D)
        return F3(cos(nu + 2.4) * r, 0.10 * r * sin(nu + 0.6), sin(nu + 2.4) * r)
    }
    // ---- station act. Local axes: x along the orbit, y up, z towards the hole; 1 = ring radius.
    private let visit = Track(k: [(-16, F3(-7.5, 2.6, -8.5), F3(-9.2, 1.6, 1.5)), (-8.8, F3(-6.5, 2.22, -7.1), F3(-8.2, 1.2, 2.9)), (2, F3(-3.6, 1.35, -3.5), F3(-0.2, 0.15, 0.6)), (10, F3(-1.9, 0.62, -1.75), F3(-0.1, 0.15, 0.1)), (17, F3(-0.95, 0.24, -1.42), F3(0.35, 0.10, -0.55)), (24, F3(0.30, 0.90, -1.02), F3(0.02, 1.00, -0.1)), (31, F3(1.35, 1.66, -0.35), F3(-0.25, 0.68, 0.0)), (37, F3(2.55, 0.75, 1.15), F3(0.7, 0.35, 0.15)), (42, F3(3.02, 0.80, 0.95), F3(2.55, 0.62, 0.02)), (45.5, F3(2.93, 1.27, 0.42), F3(2.60, 0.60, 0.0)), (47.6, F3(2.631, 0.930, 0.031), F3(2.584, 0.462, -0.016)), (49, F3(2.606, 0.680, 0.006), F3(2.580, 0.422, -0.020)), (50, F3(2.593, 0.549, -0.007), F3(2.570, 0.322, -0.030)), (51, F3(2.590, 0.521, -0.010), F3(2.560, 0.222, -0.040))])
    private let scopeAt = F3(2.6, 0.62, 0), scopeAim = simd_normalize(F3(0.10, 1, 0.10))
    private let rings = Track(k: [(0, F3(1.75, 0.10, -4.2), F3(0.0, 0.1, 0)), (6, F3(0.95, 0.42, -4.05), F3(-0.45, 0.10, 0)), (12, F3(-1.7, 0.62, -3.1), F3(-0.3, 0.0, 0)), (17, F3(-2.55, 0.11, -1.35), F3(-1.0, 0.02, 0.9)), (21, F3(-2.12, 0.012, -0.05), F3(-1.45, 0.0, 1.8)), (25, F3(-1.75, -0.05, 1.15), F3(-0.9, 0.0, 3.0)), (30, F3(-0.9, 0.16, 2.75), F3(0.75, 0.12, 3.3)), (36, F3(0.9, 0.75, 4.1), F3(5.4, 1.5, 4.6))])

    func draw(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, t: Float, dt: Float) {
        let T = t.truncatingRemainder(dividingBy: Self.cycle), n = floor(t / Self.cycle)
        if size != (out_.width, out_.height) { size = (out_.width, out_.height); ms = g.tex(size.0, size.1, .rgba16Float, .renderTarget, samples: 4); dp = g.depth(size.0, size.1, samples: 4); portal = g.tex(size.0, size.1); hist = []; nh = [] }
        act = T < 50 ? 0 : T < 80 ? 1 : T < 114 ? 2 : T < 154 ? 5 : T < 190 ? 6 : T < 226 ? 3 : T < 264 ? 7 : T < Self.back ? 8 : 4
        let marks: [Float] = [50, 80, 114, 154, 190, 226, 264, Self.back, Self.back + 93.5, Self.back + 119.5]; cut = T < lastT || marks.contains { ($0 > lastT) != ($0 > T) } || lastT < 0; lastT = T
        f = FrameU(); f.t = t; f.dt = dt; f.res = F2(Float(size.0), Float(size.1)); flare = 0; let asp = f.res.x / f.res.y
        switch act {
        case 1: deepField(cmd, out_, T - 50, asp)
        case 2: nursery(cmd, out_, T - 80, asp)
        case 3: giant(cmd, out_, T - 190, asp)
        case 5: nova(cmd, out_, T - 114, asp)
        case 6: storm(cmd, out_, T - 154, asp)
        case 7: hoop(cmd, out_, T - 226, asp)
        case 8: merger(cmd, out_, T - 264, asp)
        default: hole(cmd, out_, T, n, asp)
        }
    }

    private func hole(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ T: Float, _ n: Float, _ asp: Float) {
        let t = f.t, s = act == 0 ? T : T - Self.back + 28, home = act == 0                                      // s: the clock of the hole's own story
        let tau = s - 58, shred = smooth(-7, 9, tau), gone = smooth(17, 31, tau), here = home ? 0 : smooth(-29, -24, tau)
        flare = home ? 0 : smooth(0, 9, tau) * (1 - smooth(24, 44, tau))
        for i in 0..<stream.count {
            let u = Float(i) / Float(stream.count - 1) * 2 - 1, spread = shred * (1.0 + max(0, tau) * 0.42)   // -1 leading, +1 trailing
            var p = orbit(tau - u * spread * 4.2); let sink = max(0, tau - 3) * 0.05 * (0.5 + 0.5 * u); p *= max(0.35, 1 - sink); p.y *= 1 - smooth(4, 16, tau)   // half the debris sinks into the disk
            stream[i] = F4(p, mix(0.62, 0.34, shred) * (1 - 0.45 * abs(u) * shred))
        }
        let late = !home && s > 140, u = late ? s - 156 : s, m = late ? n + 1 : n, dock = home || late                                   // after the wormhole the clock is already the next loop's
        var eye = F3(), aim = F3(), side = F3(), skim: Float = 0, fall: Float = 0, turnK: Float = 0, up = F3(0, 1, 0), W = F3(), C = F3(), fov: Float = 0.80; let k: Float = 0.30
        if dock { let a = u * 0.012 + m * 1.3, el: Float = 0.20 + 0.03 * sin(u * 0.05); W = F3(sin(a) * cos(el), sin(el), cos(a) * cos(el)) * 20.5; let h = -simd_normalize(F3(W.x, 0, W.z)), x = simd_cross(F3(0, 1, 0), h); side = x
            let (p, q) = visit.at(u); C = x * p.x + F3(0, p.y, 0) + h * p.z; let Q = x * q.x + F3(0, q.y, 0) + h * q.z; eye = W + C * k; aim = simd_normalize(Q - C); up = simd_normalize(F3(0, 1, 0) + x * (0.14 * sin(u * 0.13) * (1 - smooth(40, 46, u)))); if u > 43 { up = simd_normalize(mix(up, h, smooth(43, 49, u))) }; fov = mix(0.80, 0.92, smooth(8, 24, u)) }
        else {
            skim = smooth(88, 101, s); fall = smooth(103, 121.5, s); turnK = smooth(106, 115, s)
            let wide = 21.5 + 4.0 * sin(u * 0.052 + 0.6) - 3.5 * flare, d = 1.004 + (mix(wide, 7.4, skim) - 1.004) * pow(1 - fall, 1.5), el = mix(0.16 + 0.12 * sin(u * 0.083 + 0.4), 0.105, skim) + 0.50 * smooth(0, 0.6, fall)
            let a = u * 0.045 + m * 1.3 + 0.35 * sin(u * 0.07) + 2.4 * skim * smooth(88, 122, u); eye = F3(sin(a) * cos(el), sin(el), cos(a) * cos(el)) * d; side = F3(cos(a), 0, -sin(a)); let inward = -simd_normalize(eye)
            up = simd_normalize(F3(0, 1, 0) + side * (0.28 * sin(u * 0.041 + 0.5) * (1 - fall) + 0.35 * skim * (1 - fall)))
            let ahead = simd_normalize(side + inward * 0.95), aimWide = simd_normalize(side * 1.6 * sin(u * 0.06) + F3(0, 0.3, 0) - eye); aim = simd_normalize(mix(aimWide, ahead, skim)); let w0 = turnK * Float.pi * 0.72
            if turnK > 0 { aim = simd_normalize(side * cos(w0 - 0.72) - inward * sin(w0 - 0.72) + F3(0, 0.12 * turnK * (1 - fall), 0)); aim = simd_normalize(mix(aim, -inward + side * 0.10, smooth(0.6, 1, turnK))) }
            fov = mix(0.80, 1.15, max(skim, turnK))
        }
        f.camera(eye: eye, look: eye + aim, up: up, fovY: fov, aspect: asp)
        f.p0 = F4(flare, here * (1 - gone), shred, max(0, tau)); f.p1 = F4(g.weak ? 110 : 150, 0, 0, 0)
        if dock { let a = u * 0.012 + m * 1.3 + 0.62; f.p3 = F4(sin(a) * 27, 3.4, cos(a) * 27, 3.1) } else { let pa = u * 0.034 + m * 1.3 + 2.62; f.p3 = F4(sin(pa) * 14.5, 1.2, cos(pa) * 14.5, s < 90 ? 1.75 : 0) }
        let inside: Float = !home && s > 121.5 && s < 147.5 ? 1 : 0, flash = home ? 0 : 0.14 * exp(-abs(s - 121.5) * 3.2), warp = home ? 0 : 1 - smooth(28, 33.5, s)
        f.p5 = F4(inside, smooth(122, 140, s), !home && s > 139.5 ? 0.02 + 3.2 * pow(smooth(139.5, 147.5, s), 2.2) : 0, flash + 0.36 * exp(-max(0, home ? 99 : s - 28) * 2.6))
        f.p6 = F4(side * (0.50 * skim * (1 - turnK)) + aim * 0.90 * warp, 0)                                    // dropping out of light speed, and the skim
        // the hole itself is traced at a lower resolution than the hardware in front of it
        let cap: Float = g.weak ? 500_000 : 1_350_000, sc = min(1, (cap / (f.res.x * f.res.y)).squareRoot()), w = Int(f.res.x * sc), h = Int(f.res.y * sc)
        if hist.first?.width != w || hist.first?.height != h { hist = (0..<3).map { _ in g.tex(w, h) }; cut = true }
        var lf = f; lf.res = F2(Float(w), Float(h))
        g.full(cmd, ps, hist[2]) { e in e.uni(lf); e.setFragmentBytes(stream, length: MemoryLayout<F4>.stride * stream.count, index: 1); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1) }
        let o = 1 - flip; g.full(cmd, taa, hist[o]) { e in e.uni(Float(cut ? 0 : 0.72)); e.setFragmentTexture(hist[2], index: 0); e.setFragmentTexture(hist[flip], index: 1) }; flip = o
        // hardware
        var objs: [(Part, ObjU)] = [], gi: [GIn] = [], lit = LitU(); var hf = f
        if dock && inside < 0.5 { let hd = -simd_normalize(F3(W.x, 0, W.z)), X = side, A = M44(columns: (F4(X, 0), F4(0, 1, 0, 0), F4(hd, 0), F4(0, 0, 0, 1)))
            let L = simd_normalize(-W), pd = simd_normalize(f.p3.xyz - W), tilt = turn(0.10, F3(0, 0, 1)) * turn(-0.12, F3(1, 0, 0)), st = A * tilt; hf.camera(eye: C, look: C + aim, up: up, fovY: fov, aspect: asp, near: 0.004)
            func add(_ i: Int, _ mm: M44, _ glow: [(F3, Float, F3, Float)] = []) { objs.append((parts[i], ObjU(m: mm))); for q in glow { gi.append(GIn(a: F4((mm * F4(q.0, 1)).xyz, q.1), b: F4(q.2, q.3))) } }
            let blue = F3(0.25, 0.55, 1.6), warm = F3(1.6, 0.8, 0.3), pulse = pow(0.5 + 0.5 * sin(t * 2.6), 16)
            add(0, st, [(F3(1.60, 0.44, 0), 0.05, F3(1.8, 0.5, 0.1) * pulse * 2, 0), (F3(-1.60, 0.44, 0), 0.05, blue * pow(0.5 + 0.5 * sin(t * 2.6 + 3.14), 16) * 2, 0), (F3(0, -1.94, 0), 0.16, blue * 0.35, 0)])
            let sp = st * turn(t * 0.11, F3(0, 1, 0)); add(1, sp)
            let sb = basis(scopeAim, F3(0, 0, 1)); add(2, A * place(scopeAt, x: sb.0, y: sb.1, z: sb.2))
            // the shuttle comes in to the top port, slowing, nose thrusters puffing
            let dk = 1 - pow(1 - smooth(-10, 27, u), 1.0), away = pow(1 - dk, 1.4), sh = st * move(F3(0.0 + away * 2.6, 1.172 + 0.145 + away * 0.55, -away * 2.4)) * turn(-away * 0.8, F3(0, 1, 0)) * turn(.pi / 2 - away * 0.9, F3(1, 0, 0)); let puff = max(0, sin(t * 3.7) * sin(t * 1.3) - 0.35) * (u < 26 ? 1 : 0)
            add(3, sh, [(F3(0, 0.0, -0.17), 0.10, blue * 0.5 * (1 - smooth(-4, 10, u)), 0), (F3(0.03, 0.01, 0.12), 0.05, F3(0.8, 0.9, 1.1) * puff, 0), (F3(-0.03, 0.01, 0.12), 0.05, F3(0.8, 0.9, 1.1) * puff, 0), (F3(0.099, -0.013, -0.1), 0.018, blue, 0), (F3(-0.099, -0.013, -0.1), 0.018, warm, 0)])
            // spacewalkers near the node, one drifting on a tether; tugs moving cargo
            let wa = st * move(F3(0.165 + 0.006 * sin(t * 0.4), 0.868 + 0.004 * sin(t * 0.31), -0.300)) * turn(2.6 + 0.12 * sin(t * 0.23), F3(0, 1, 0)) * turn(-0.35 + 0.08 * sin(t * 0.37), F3(1, 0, 0)); add(4, wa, [(F3(0.0023, 0.0162, 0.0016), 0.004, F3(1.4, 1.3, 1.1), 0), (F3(-0.0023, 0.0162, 0.0016), 0.004, F3(1.4, 1.3, 1.1), 0)])
            add(4, st * move(F3(0.095, 0.985 + 0.003 * sin(t * 0.5), -0.115)) * turn(-0.6, F3(0, 1, 0)) * turn(0.5, F3(1, 0, 0)))
            for i in 0..<3 { let q = Float(i), a = t * (0.055 + q * 0.012) + q * 2.2, r = 1.55 + q * 0.32, y = -0.35 + q * 0.42 + 0.1 * sin(a * 2), p = F3(cos(a) * r, y, sin(a) * r), d = F3(-sin(a), 0.1 * cos(a * 2), cos(a)), b = basis(simd_normalize(d), F3(0, 1, 0)); add(5, st * place(p, x: b.0, y: -b.2, z: b.1), [(F3(0, 0, -0.045), 0.035, blue * 0.7, 0), (F3(0, 0.03, 0), 0.015, warm * pow(0.5 + 0.5 * sin(t * 4 + q * 2), 12) * 2, 0)]) }
            // key light is the disk, bounce is the ocean world; four work lamps
            lit.L = F4(L, 0); lit.Lc = F4(F3(1.0, 0.80, 0.60) * 3.0, 0); lit.B = F4(pd, 0.965); lit.Bc = F4(F3(0.24, 0.42, 0.70) * 0.55, 0); let S = Self.ortho(L, F3(0.45, 0.05, 0), 2.45); lit.sm = S; lit.m = F4(1, u > 38 ? 1 : 0, 0, 0)
            func lw(_ p: F3) -> F3 { (st * F4(p, 1)).xyz }; let lc = F3(1.0, 0.86, 0.66)
            lit.p0 = F4(lw(F3(0.20, 0.96, -0.22)), 0.55); lit.c0 = F4(lc * 0.016, 0); lit.p1 = F4(lw(F3(-0.22, 0.34, -0.20)), 0.6); lit.c1 = F4(lc * 0.020, 0); lit.p2 = F4(lw(F3(0.24, -0.62, -0.16)), 0.6); lit.c2 = F4(F3(0.6, 0.8, 1.1) * 0.016, 0); lit.p3 = F4(lw(F3(-0.16, 0.76, 0.26)), 0.55); lit.c3 = F4(lc * 0.014, 0)
            shade(cmd, S, objs)
            if home && u > 38 { var df = f; df.res = f.res; drawDeep(cmd, portal, u - 50, asp, &df) }
        }
        composite(cmd, out_, hf, hist[flip], objs, gi, lit)
    }
    private func composite(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ fr: FrameU, _ bg: MTLTexture, _ objs: [(Part, ObjU)], _ gi: [GIn], _ lit: LitU) {
        let d = MTLRenderPassDescriptor(), ca = d.colorAttachments[0]!; ca.texture = ms; ca.resolveTexture = out_; ca.loadAction = .dontCare; ca.storeAction = .multisampleResolve; d.depthAttachment.texture = dp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }; e.uni(fr); e.setRenderPipelineState(hwbg); e.setDepthStencilState(dsOff); e.setFragmentTexture(bg, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if !objs.isEmpty { e.setRenderPipelineState(hw); e.setDepthStencilState(ds); var l = lit; e.setFragmentBytes(&l, length: MemoryLayout<LitU>.stride, index: 3); for (i, x) in [noise, sky, shadow, letters, portal!].enumerated() { e.setFragmentTexture(x, index: i) }; for (p, u) in objs { e.setVertexBuffer(p.buf, offset: 0, index: 1); e.uni(u, 2); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: p.n) } }
        if !gi.isEmpty { e.setRenderPipelineState(gl); e.setDepthStencilState(dsRead); gi.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: min($0.count, 4096), index: 1) }; e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: min(gi.count, 128)) }
        e.endEncoding()
    }

    /// x: seconds since we passed through the mirror (negative while it is still only seen in it).
    private func drawDeep(_ cmd: MTLCommandBuffer, _ to: MTLTexture, _ x: Float, _ asp: Float, _ q: inout FrameU) {
        let v = max(0, x + 12), z = -2 - 0.42 * v - 85.5 * pow(smooth(8, 47, v), 1.25), hz: Float = -104, sway = F3(0.9 * sin(x * 0.16 + 1.0), 0.6 * sin(x * 0.13), 0) * (1 - smooth(16, 26, x)), eye = F3(0, 0, z) + sway
        q.camera(eye: eye, look: eye + simd_normalize(F3(0.05 * sin(x * 0.2) , 0.03 * sin(x * 0.17), -1)), up: F3(sin(0.10 * x * 0.4), 1, 0), fovY: 0.86, aspect: asp); q.p0 = F4(0.30, 0.13, -1, 1 - smooth(8, 20, x))
        g.full(cmd, deep, to) { e in e.uni(q) }
        g.pass(cmd, to, load: .load) { e in e.uni(q); e.setRenderPipelineState(dg); e.setVertexBuffer(gals, offset: 0, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1500)
            let near = smooth(34, 12, abs(z - hz)), b = basis(simd_normalize(F3(0.28, 0.62, 0.72)), F3(0, 0, 1)); e.setRenderPipelineState(sun); e.setVertexBuffer(suns, offset: 0, index: 1); e.uni(ObjU(m: place(F3(0, 0, hz), x: b.0, y: b.1, z: b.2, s: 8.5), k: F4(mix(0.50, 0.30, near), 8.5, 0, 0)), 2); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: suns.length / MemoryLayout<GIn>.stride) }
    }
    private func deepField(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        var q = f; drawDeep(cmd, portal, x, asp, &q); var w = q; w.p7 = F4(Self.white, pow(smooth(27.6, 30, x), 2)); veil(cmd, out_, w, portal)
    }
    private func veil(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ q: FrameU, _ a: MTLTexture) { composite(cmd, out_, q, a, [], q.p7.w > 0.001 ? [GIn(a: F4(q.eye.xyz + q.fwd.xyz * 1.0, 3.0), b: F4(Self.white * q.p7.w, 0))] : [], LitU()) }

    private func nursery(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let tr = Track(k: [(0, F3(-7.5, -2.6, 11.5), F3(-0.6, 0.4, 0)), (9, F3(-4.2, -1.5, 8.2), F3(-0.7, 0.8, 0)), (18, F3(0.7, 0.1, 5.6), F3(-0.6, 1.4, -0.6)), (25, F3(1.9, 2.0, 3.4), F3(-0.3, 2.9, -2.0)), (30, F3(1.2, 4.4, 1.2), F3(1.6, 8.0, -6.0)), (34, F3(1.5, 6.6, -2.4), F3(2.0, 9.0, -8.0))]); let (p, q) = tr.at(x), L = F3(2.0, 9.0, -8.0)
        f.camera(eye: p, look: q, up: simd_normalize(F3(0.12 * sin(x * 0.12), 1, 0)), fovY: 0.86, aspect: asp); f.p0 = F4(L, 0); f.p1 = F4(g.weak ? 44 : 78, 0, 0, 0)
        let k: Float = g.weak ? 0.4 : 0.5, w = Int(f.res.x * k), h = Int(f.res.y * k); if nh.first?.width != w { nh = (0..<3).map { _ in g.tex(w, h) }; cut = true }; var lf = f; lf.res = F2(Float(w), Float(h))
        g.full(cmd, neb, nh[2]) { e in e.uni(lf); e.setFragmentTexture(noise, index: 0) }; let o = 1 - flip; g.full(cmd, taan, nh[o]) { e in e.uni(Float(cut ? 0 : 0.80)); e.setFragmentTexture(nh[2], index: 0); e.setFragmentTexture(nh[flip], index: 1) }; flip = o
        let fin = pow(smooth(31, 34, x), 2); f.p7 = F4(Self.white, max(1 - smooth(0, 2.2, x), fin)); g.full(cmd, nebc, portal) { e in e.uni(f); e.setFragmentTexture(nh[flip], index: 0) }
        // the young cluster that is carving the pillars, and stars just switching on inside them
        var gi: [GIn] = []; for i in 0..<26 { let a = hash1(Float(i) * 1.7 + 2), b = hash1(Float(i) * 2.3 + 5), c = hash1(Float(i) * 3.1 + 8); let r: Float = i < 3 ? 0.35 : 2.8; gi.append(GIn(a: F4(L + F3(a - 0.5, b - 0.5, c - 0.5) * 2 * r, (i < 3 ? 2.6 : 0.5 + 1.0 * c * c)), b: F4(mix(F3(0.6, 0.78, 1.35), F3(1.2, 0.95, 0.75), i % 5 == 4 ? 1 : 0) * (i < 3 ? 1.5 : 0.8), 1))) }
        for (q, c) in [(F3(-1.75, 3.45, 0.1), F3(1.6, 0.6, 0.25)), (F3(1.35, 1.45, 1.35), F3(1.5, 0.7, 0.35)), (F3(3.6, 0.05, -0.5), F3(1.4, 0.5, 0.3))] { gi.append(GIn(a: F4(q, 0.55), b: F4(c * (0.55 + 0.12 * sin(f.t * 1.3 + q.x)), 1))) }
        if fin > 0 { gi.append(GIn(a: F4(p + f.fwd.xyz, 3), b: F4(Self.white * fin, 0))) }
        composite(cmd, out_, f, portal, [], gi, LitU())
    }

    /// Traces a cloud at reduced size and steadies it over time; the result is nh[flip].
    private func cloud(_ cmd: MTLCommandBuffer, _ p: MTLRenderPipelineState, _ k: Float, _ blend: Float, _ lights: [F4] = [], cap: Float = 1e9) {
        let k = min(k, (cap / (f.res.x * f.res.y)).squareRoot())
        let w = Int(f.res.x * k), h = Int(f.res.y * k); if nh.first?.width != w || nh.first?.height != h { nh = (0..<3).map { _ in g.tex(w, h) }; cut = true }; var lf = f; lf.res = F2(Float(w), Float(h))
        g.full(cmd, p, nh[2]) { e in e.uni(lf); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1); if !lights.isEmpty { e.setFragmentBytes(lights, length: MemoryLayout<F4>.stride * lights.count, index: 1) } }
        let o = 1 - flip; g.full(cmd, taan, nh[o]) { e in e.uni(Float(cut ? 0 : blend)); e.setFragmentTexture(nh[2], index: 0); e.setFragmentTexture(nh[flip], index: 1) }; flip = o
    }
    /// The life and death of the star we flew into: a red giant, its collapse, the wreck, and the lighthouse left inside.
    private func nova(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let tr = Track(k: [(0, F3(0.7, 0.25, 2.9), F3(-0.9, 0.2, 0)), (5, F3(3.0, 0.9, 5.2), F3(0.2, 0, 0)), (10, F3(5.4, 1.8, 10.2), F3(0, 0, 0)), (16, F3(6.8, 2.8, 14.8), F3(0, 0, 0)), (24, F3(4.6, 2.0, 9.6), F3(0.4, 0.2, 0)), (32, F3(1.5, 0.85, 3.5), F3(0.1, 0, 0)), (38, F3(0.62, 0.36, 1.55), F3(0, 0, 0)), (42, F3(0.3, 0.2, 0.9), F3(0, 0, 0))]), (p, q) = tr.at(x)
        f.camera(eye: p, look: q, up: simd_normalize(F3(0.16 * sin(x * 0.13), 1, 0)), fovY: 0.86, aspect: asp); let after = max(0, x - 10), beat = 1 + 0.02 * sin(x * 1.7) + 0.012 * sin(x * 4.1), a = x * 2.1, S = simd_normalize(F3(0.30, 1, 0.22)), b = basis(S, F3(1, 0, 0))
        f.p0 = F4(x > 10 ? 14 * (1 - exp(-after * 0.21)) + 0.05 : 0, smooth(0, 13, after), x < 10 ? 1.7 * beat * (1 - 0.93 * pow(smooth(9.0, 10.0, x), 2)) : 0, pow(smooth(8.4, 10, x), 2)); f.p1 = F4(g.weak ? 56 : 104, 0, 0, 0); f.p2 = F4(S, smooth(14, 22, x)); f.p3 = F4(simd_normalize(S * 0.72 + (b.0 * cos(a) + b.2 * sin(a)) * 0.70), 0)
        f.p4 = F4(x > 10 ? after * 5.5 : 0, x > 10 ? 2.6 * exp(-after * 0.75) : 0, 0, 0); let burst = x < 10 ? pow(smooth(9.7, 10, x), 2) : exp(-after * 2.4), fin = pow(smooth(37.6, 40, x), 2)
        cloud(cmd, novaP, g.weak ? 0.4 : 0.5, 0.87, cap: 640_000); g.full(cmd, novaC, portal) { e in e.uni(f); e.setFragmentTexture(nh[flip], index: 0); e.setFragmentTexture(noise, index: 1); e.setFragmentTexture(sky, index: 2) }
        f.p7 = F4(Self.white, min(1, max(max(1 - smooth(0, 1.8, x), fin), burst * 0.95))); veil(cmd, out_, f, portal)
    }
    /// Up through a giant planet's thunderheads, out of the night and into morning under its rings.
    private func storm(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let tr = Track(k: [(-6, F3(-4, 5.6, 22), F3(0, 0.02, -1)), (0, F3(0, 5.8, 0), F3(0.02, 0.05, -1)), (9, F3(5, 7.6, -32), F3(-0.10, 0.02, -1)), (17, F3(3, 11.6, -62), F3(0.05, 0.10, -1)), (25, F3(-3, 15.5, -90), F3(0.12, 0.10, -1)), (36, F3(-2, 23, -134), F3(0.10, 0.16, -1)), (44, F3(0, 30, -170), F3(0, 0.2, -1))]), (p, q) = tr.at(x)
        f.camera(eye: p, look: p + q, up: simd_normalize(F3(0.14 * sin(x * 0.27), 1, 0)), fovY: 0.98, aspect: asp); let el = mix(-0.09, 0.115, smooth(8, 36, x)); f.p0 = F4(simd_normalize(F3(0.30, el, -1)), smooth(8, 21, x)); f.p1 = F4(g.weak ? 64 : 112, 0, 0, 0)
        let L = (0..<4).map { k -> F4 in let per: Float = 3.7 + Float(k) * 0.83, y = x / per + Float(k) * 0.29, ev = floor(y), fr = (y - ev) * per, h = ev * 1.7 + Float(k) * 31, z0 = tr.at((ev - Float(k) * 0.29) * per).0; let I = smooth(0, 0.05, fr) * exp(-fr * 3.4) * (0.72 + 0.28 * sin(fr * 34)); return F4(z0.x + (hash1(h) - 0.5) * 44, 2 + 6 * hash1(h + 3), z0.z - 12 - 30 * hash1(h + 7), I * (0.5 + 0.8 * hash1(h + 11)) * (1 - 0.75 * f.p0.w)) }
        cloud(cmd, stormP, g.weak ? 0.36 : 0.5, 0.82, L, cap: 420_000); g.full(cmd, stormC, portal) { e in e.uni(f); e.setFragmentTexture(nh[flip], index: 0); e.setFragmentTexture(noise, index: 1) }
        f.p7 = F4(Self.white, max(1 - smooth(0, 1.8, x), pow(smooth(33.6, 36, x), 2))); veil(cmd, out_, f, portal)
    }
    private static func cyl(_ q: F3) -> F3 { F3(cos(q.x) * q.y, q.z, sin(q.x) * q.y) }
    /// A world built as a hoop round its sun, from far away down to its coastlines. Track points are angle, radius, height.
    private func hoop(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let tr = Track(k: [(-6, F3(-0.75, 300, 80), F3(0, 0, 0)), (0, F3(-0.62, 236, 60), F3(0, 0, 0)), (7, F3(-0.36, 146, 25), F3(0.02, 60, 0)), (12.5, F3(-0.17, 107, 12.8), F3(0.16, 92, 3)), (18, F3(-0.03, 96.6, 7.2), F3(0.30, 95, 0)), (25, F3(0.13, 98.3, 2.6), F3(0.34, 98.0, -0.8)), (32, F3(0.33, 98.2, -1.6), F3(0.66, 94, 0.6)), (38, F3(0.60, 92, 0), F3(1.2, 70, 0)), (44, F3(0.9, 80, 0), F3(1.6, 50, 0))]), (p, q) = tr.at(x), warp = max(1 - smooth(0, 2.6, x), pow(smooth(34, 38, x), 2))
        let C = Self.cyl(p), D = simd_normalize(Self.cyl(q) - C), inw = -simd_normalize(F3(C.x, 0, C.z)), up = simd_normalize(mix(F3(0, 1, 0), inw, smooth(9, 19, x)) + simd_cross(D, inw) * (0.16 * sin(x * 0.24) * smooth(16, 22, x))); let eye = C + D * pow(smooth(34, 38, x), 3) * 14
        f.camera(eye: eye, look: eye + D, up: up, fovY: mix(0.86, 1.25, pow(smooth(34, 38, x), 2)), aspect: asp, near: 0.004); f.p1 = F4(warp, g.weak ? 1 : 2, 0, 0); g.full(cmd, hoopP, portal) { e in e.uni(f); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1) }
        var l = LitU(), objs: [(Part, ObjU)] = [], gi: [GIn] = []; l.L = F4(-simd_normalize(eye), 0); l.Lc = F4(F3(1.0, 0.92, 0.80) * 3.0, 0); l.B = F4(-inw, 0.2); l.Bc = F4(F3(0.30, 0.45, 0.65) * 0.55, 0); l.p0 = F4(0, 999, 0, 0.01); l.p1 = l.p0; l.p2 = l.p0; l.p3 = l.p0
        // a port on the rim, and a shuttle that shows us the way down
        let port = Self.cyl(F3(0.045, 98.6, 9.5)), pn = simd_normalize(F3(port.x, 0, port.z)), pb = basis(F3(0, 1, 0), pn); if x > 6 && x < 24 { objs.append((parts[0], ObjU(m: place(port, x: pb.0, y: F3(0, 1, 0), z: pb.2, s: 0.95)))); objs.append((parts[1], ObjU(m: place(port, x: pb.0, y: F3(0, 1, 0), z: pb.2, s: 0.95) * turn(f.t * 0.11, F3(0, 1, 0))))) }
        let inn = smooth(9, 15, x), off = smooth(33, 36.5, x); if inn > 0.001 && off < 0.999 { let R = simd_normalize(simd_cross(D, up)), U = simd_cross(R, D), at = eye + D * (0.62 + 0.10 * sin(x * 0.4) + 5 * off * off) + R * (mix(1.1, 0.13, inn) + 0.05 * sin(x * 0.33)) - U * (0.085 + 0.025 * sin(x * 0.5)), hd = simd_normalize(D + R * 0.10 * cos(x * 0.33)), b = basis(hd, simd_normalize(U + R * 0.35 * sin(x * 0.33 + 1))); let mm = place(at, x: -b.0, y: b.2, z: b.1, s: 0.62); objs.append((parts[3], ObjU(m: mm))); for (v, r, c) in [(F3(0, 0.0, -0.175), 0.030, F3(0.25, 0.55, 1.6) * (0.30 + 2 * off)), (F3(0.099, -0.013, -0.1), 0.010, F3(0.25, 0.55, 1.6)), (F3(-0.099, -0.013, -0.1), 0.010, F3(1.6, 0.8, 0.3))] as [(F3, Float, F3)] { gi.append(GIn(a: F4((mm * F4(v, 1)).xyz, r), b: F4(c, 0))) } }
        f.p7 = F4(Self.white, max(0.9 * (1 - smooth(0, 1.2, x)), 0.9 * pow(smooth(37, 38, x), 3))); if f.p7.w > 0.001 { gi.append(GIn(a: F4(eye + f.fwd.xyz, 3), b: F4(Self.white * f.p7.w, 0))) }
        composite(cmd, out_, f, portal, objs, gi, l)
    }
    /// The last half minute of two black holes.
    private func merger(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let xm: Float = 27, u = max(0.0111, 1 - x / 27.3), age = max(0, x - xm), sep = 9.4 * pow(u, 0.34), ph = 0.52 * 54.6 * (1 - sqrt(u)) + 5 * age, a = 0.7 + x * 0.030, el = 0.27 + 0.14 * smooth(4, 24, x) + 0.05 * smooth(27, 34, x), r = mix(23.5, 14.5, smooth(0, 25, x)) + 5.5 * smooth(27, 33, x)
        let shake = 0.02 * exp(-age * 1.1) * (age > 0 ? 1 : 0), eye = F3(sin(a) * cos(el), sin(el) + shake * sin(x * 31), cos(a) * cos(el)) * r, side = simd_normalize(F3(cos(a), 0, -sin(a))); f.camera(eye: eye, look: side * (1.6 * sin(x * 0.12)), up: simd_normalize(F3(0, 1, 0) + side * (0.20 * sin(x * 0.10 + 0.6))), fovY: 0.80, aspect: asp, near: 0.004)
        let A = F3(cos(ph), 0, -sin(ph)) * sep * 0.5; if age > 0 { f.p0 = F4(0, 0, 0, 1.75 * (1 + 0.07 * sin(age * 9) * exp(-age * 1.3))); f.p2 = F4() } else { f.p0 = F4(A, 1); f.p2 = F4(-A, 1) }
        let w = age > 0 ? 1.9 * exp(-age * 0.55) : 0.12 + 1.7 * pow(smooth(4, 27, x), 3); f.p3 = F4(sep, ph, age, w); f.p1 = F4(g.weak ? 90 : 130, 0, 0, 0)
        let cap: Float = g.weak ? 450_000 : 1_250_000; cloud(cmd, mergeP, min(1, (cap / (f.res.x * f.res.y)).squareRoot()), 0.66)
        var l = LitU(), objs: [(Part, ObjU)] = [], gi: [GIn] = []; l.L = F4(-simd_normalize(eye), 0); l.Lc = F4(F3(1.0, 0.78, 0.56) * (2.4 + 5 * exp(-abs(x - xm) * 2)), 0); l.B = F4(F3(0, -1, 0), 0.9); l.Bc = F4(F3(0.1, 0.14, 0.25), 0); l.p0 = F4(0, 999, 0, 0.01); l.p1 = l.p0; l.p2 = l.p0; l.p3 = l.p0
        // a probe drifts by, listening
        let R = simd_normalize(simd_cross(f.fwd.xyz, F3(0, 1, 0))), U = simd_cross(R, simd_normalize(f.fwd.xyz)), pp = eye + simd_normalize(f.fwd.xyz) * 0.9 + R * (-0.62 + x * 0.036) - U * (0.22 - 0.004 * x + 0.02 * w * sin(x * 6) * smooth(20, 27, x)); let b = basis(simd_normalize(F3(0.2, 0.7, 0.3) - simd_normalize(eye)), R); objs.append((parts[6], ObjU(m: place(pp, x: b.0, y: b.1, z: b.2, s: 0.075) * turn(f.t * 0.06, F3(0, 1, 0)))))
        f.p7 = F4(Self.white, max(max(0.9 * (1 - smooth(0, 1.4, x)), 0.42 * exp(-abs(x - xm) * (x < xm ? 9 : 2.2))), 0.90 * pow(smooth(34.4, 36, x), 2))); if f.p7.w > 0.001 { gi.append(GIn(a: F4(eye + f.fwd.xyz, 3), b: F4(Self.white * f.p7.w, 0))) }
        composite(cmd, out_, f, nh[flip], objs, gi, l)
    }

    private func giant(_ cmd: MTLCommandBuffer, _ out_: MTLTexture, _ x: Float, _ asp: Float) {
        let (p, q) = rings.at(x), S = simd_normalize(F3(-0.42, 0.20, 0.88)), t = f.t; let warp = pow(smooth(31.5, 36, x), 2), eye = p + simd_normalize(q - p) * warp * 1.5
        f.camera(eye: eye, look: eye + (q - p), up: simd_normalize(F3(0.10 * sin(x * 0.2), 1, 0.0)), fovY: mix(0.80, 1.25, warp), aspect: asp, near: 0.0006); f.p0 = F4(S, 0); f.p1 = F4(warp, 0, 0, 0); f.p7 = F4(Self.white, 1 - smooth(0, 1.6, x) + 0.9 * pow(smooth(35, 36, x), 3))
        let mo: [F4] = [F4(-2.9, 0.16, 2.3, 0.10), F4(1.05, 0.13, 3.62, 0.115), F4(2.9, 0.55, 6.2, 0.30), F4(-4.6, 0.5, -0.6, 0.13), F4(3.4 - x * 0.012, 1.45, 5.2, 0)]
        g.full(cmd, ringP, portal) { e in e.uni(f); e.setFragmentTexture(noise, index: 0); e.setFragmentTexture(sky, index: 1); e.setFragmentBytes(mo, length: MemoryLayout<F4>.stride * mo.count, index: 1) }
        var objs: [(Part, ObjU)] = [], gi: [GIn] = [], l = LitU(); l.L = F4(S, 0); l.Lc = F4(F3(1.0, 0.95, 0.88) * 3.2, 0); let pd = simd_normalize(-eye); l.B = F4(pd, cos(asin(min(1, 1 / max(simd_length(eye), 1.01))))); l.Bc = F4(F3(0.60, 0.46, 0.30) * 0.35, 0); l.p0 = F4(0, 99, 0, 0.01); l.p1 = l.p0; l.p2 = l.p0; l.p3 = l.p0
        // a probe crosses our path after the ring plane
        let ps: Float = 0.055, pt = x - 27.5, pp = rings.at(28.0).0 + F3(0.21 + pt * 0.020, 0.012 + pt * 0.003, 0.20 + pt * 0.028), b = basis(simd_normalize(F3(0.35, 0.55, -0.62)), F3(1, 0, 0.2)); if x > 20 && x < 34.5 { objs.append((parts[6], ObjU(m: place(pp, x: b.0, y: b.1, z: b.2, s: ps) * turn(t * 0.05, F3(0, 1, 0))))) }
        // ring rubble streams by while we are in the plane
        if abs(eye.y) < 0.09 && warp < 0.01 { let B: Float = 0.30, n = g.weak ? 260 : 700; func w(_ a: Float, _ c: Float) -> Float { c + (a - c / B - floor(a - c / B) - 0.5) * B }; for i in 0..<n { let h = Float(i), a = hash1(h * 1.31), c = hash1(h * 2.17 + 3), e = hash1(h * 0.77 + 9), y = (hash1(h * 3.3 + 1) - 0.5) * 0.022, q = F3(w(a, eye.x), y, w(c, eye.z)), rr = hypot(q.x, q.z), d = simd_length(q - eye); if rr < 1.3 || rr > 2.4 || d > B * 0.5 || d < 0.022 || simd_dot(q - eye, f.fwd.xyz) < -0.01 { continue }; let s = (0.0007 + 0.0030 * e * e * e * e) * smooth(B * 0.5, B * 0.36, d) * smooth(0.09, 0.05, abs(eye.y)); objs.append((rocks[i % 6], ObjU(m: move(q) * turn(t * (0.2 + e) + h, F3(a - 0.5, c - 0.4, e - 0.6)) * M44(diagonal: F4(s, s, s, 1))))) } }
        if f.p7.w > 0.001 { gi.append(GIn(a: F4(eye + f.fwd.xyz, 3), b: F4(Self.white * f.p7.w, 0))) }
        composite(cmd, out_, f, portal, objs, gi, l)
    }
}
