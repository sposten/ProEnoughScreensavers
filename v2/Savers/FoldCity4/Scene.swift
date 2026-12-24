// Fold City V4: everything V3 had, plus a box of city with turning layers, canals, snow, a balloon parade, and the truth about where it all is.
import Foundation
import Metal
import simd
import CoreGraphics
import CoreText

typealias SceneType = CityScene
struct CVt { var p = F4(), n = F4(), u = F4() }
struct CIn { var a = F4(), b = F4() }
@inline(__always) func fr(_ x: Float) -> Float { x - floor(x) }
@inline(__always) func modp(_ a: Float, _ b: Float) -> Float { a - b * floor(a / b) }
@inline(__always) func h21(_ x: Float, _ y: Float) -> Float { var q = F3(fr(x * 0.1031), fr(y * 0.1031), fr(x * 0.1031)); q += simd_dot(q, F3(q.y, q.z, q.x) + 33.33); return fr((q.x + q.y) * q.z) }
@inline(__always) func cellHash(_ x: Float, _ y: Float, _ s: Float) -> Float { h21(x + 400 + s, modp(y, 7000) + s) }

/// Builds one mesh. `far` parts are always drawn, `near` parts only close up.
final class MB {
    var far: [CVt] = [], near: [CVt] = [], fine = false, spin: Float = 0, pivot = F3(), top: Float = 0, s: UInt64
    var H: Float = 0
    init(_ seed: Int) { s = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 77 }
    func r() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s % 100003) / 100003 }
    func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * r() }
    func add(_ p: F3, _ n: F3, _ m: Float, _ u: F4 = F4(0, 0, 0, -1), aux: Float? = nil) {
        var v = CVt(p: F4(p, m), n: F4(n, aux ?? top), u: u); if spin > 0 { v.p.w = spin; v.n.w = m; if spin > 61.5 { v.u = F4(pivot.x, pivot.z, 0, -1) } }
        if fine { near.append(v) } else { far.append(v) }; H = max(H, p.y)
    }
    func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ m: Float, n: F3? = nil, uv: [F2]? = nil, zw: F2 = F2(0, -1)) {
        let nn = n ?? simd_normalize(simd_cross(b - a, d - a)), q = [a, b, c, d]
        for i in [0, 1, 2, 0, 2, 3] { let t = uv?[i] ?? F2(); add(q[i], nn, m, F4(t.x, t.y, zw.x, zw.y)) }
    }
    /// Upright wall panel centred on `c`, outward normal n (horizontal), half width hw. Facade uvs are in city units.
    func wall(_ c: F3, _ n: F3, _ hw: Float, _ y0: Float, _ y1: Float, _ m: Float, style: Float = -1) {
        let t = F3(-n.z, 0, n.x) * hw, a = c - t, b = c + t
        quad(F3(a.x, y0, a.z), F3(b.x, y0, b.z), F3(b.x, y1, b.z), F3(a.x, y1, a.z), m, n: n, uv: [F2(-hw, y0), F2(hw, y0), F2(hw, y1), F2(-hw, y1)], zw: F2(hw, style))
    }
    /// A sign: art 0..1 across, reads correctly from outside. kind 0 wide, 1 blade, 2 shop, 3 ticker
    func sign(_ c: F3, _ n: F3, _ hw: Float, _ hh: Float, kind: Float, back: Bool = false) {
        let id = floor(r() * 90)
        for k in back ? [n, -n] : [n] { let t = F3(-k.z, 0, k.x) * hw, u = F3(0, hh, 0), o = c + k * 0.002; quad(o - t - u, o + t - u, o + t + u, o - t + u, 5, n: k, uv: [F2(0, 1), F2(1, 1), F2(1, 0), F2(0, 0)], zw: F2(kind, id)) }
    }
    func box(_ x: Float, _ z: Float, _ hx: Float, _ hz: Float, _ y0: Float, _ y1: Float, _ m: Float, roof: Float? = nil, style: Float = -1, yaw: Float = 0, floor: Bool = false) {
        let c = cos(yaw), sn = sin(yaw), o = F3(x, 0, z); func R(_ v: F3) -> F3 { F3(c * v.x + sn * v.z, v.y, -sn * v.x + c * v.z) }; let old = top; top = y1
        for (n, hw, d) in [(F3(1, 0, 0), hz, hx), (F3(-1, 0, 0), hz, hx), (F3(0, 0, 1), hx, hz), (F3(0, 0, -1), hx, hz)] { let k = R(n); wall(o + k * d, k, hw, y0, y1, m, style: style) }
        func cap(_ y: Float, _ n: Float, _ m: Float) { quad(o + R(F3(-hx, y, -hz)), o + R(F3(hx, y, -hz)), o + R(F3(hx, y, hz)), o + R(F3(-hx, y, hz)), m, n: F3(0, n, 0)) }
        cap(y1, 1, roof ?? (m == 0 || m == 4 || m == 13 ? 1 : m)); if floor { cap(y0, -1, m == 0 ? 2 : m) }; top = old
    }
    func beam(_ a: F3, _ b: F3, _ w: Float, _ m: Float) {
        let d = simd_normalize(b - a), s = simd_normalize(simd_cross(d, abs(d.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0))) * w, t = simd_normalize(simd_cross(d, s)) * w
        for (u, v) in [(s, t), (t, -s), (-s, -t), (-t, s)] { quad(a + u - v, a + u + v, b + u + v, b + u - v, m, n: simd_normalize(u)) }
    }
    /// Turned shape. prof: y, radius; `shape` maps (angle, t) to a unit outline.
    func lathe(_ x: Float, _ z: Float, _ prof: [(Float, Float)], _ m: Float, sides: Int = 12, sx: Float = 1, sz: Float = 1, ex: Float = 2, tw: Float = 0, style: Float = -1, cap: Float? = nil, flat: Bool = false, bone: Float? = nil, zw: F2? = nil, dz: [Float]? = nil) {
        let y0 = prof.first!.0, y1 = prof.last!.0, old = top; top = y1
        func P(_ i: Int, _ j: Int) -> F3 { let a = Float(i) / Float(sides) * 2 * .pi, t = (prof[j].0 - y0) / max(y1 - y0, 1e-5); var u = F2(cos(a), sin(a)); if ex != 2 { u /= pow(pow(abs(u.x), ex) + pow(abs(u.y), ex), 1 / ex) }; let w = tw * t, c = cos(w), s = sin(w); u = F2(c * u.x - s * u.y, s * u.x + c * u.y) * prof[j].1; return F3(x + u.x * sx, prof[j].0, z + u.y * sz + (dz?[j] ?? 0)) }
        func N(_ i: Int, _ j: Int) -> F3 { let a = P(i + 1, j) - P(i - 1, j), b = P(i, min(j + 1, prof.count - 1)) - P(i, max(j - 1, 0)); let n = simd_cross(b, a); let l = simd_length(n); return l > 1e-9 ? n / l : F3(0, b.y >= 0 ? 1 : -1, 0) }
        for j in 0..<prof.count - 1 { for i in 0..<sides {
            let q = [P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1)], w = 2 * Float.pi * max(prof[j].1, prof[j + 1].1) * sx / Float(sides), fn = simd_normalize(simd_cross(q[3] - q[0], q[1] - q[0]) + F3(0, 1e-7, 0))
            let n = flat ? [fn, fn, fn, fn] : [N(i, j), N(i + 1, j), N(i + 1, j + 1), N(i, j + 1)], uv = [F2(Float(i) * w, prof[j].0), F2(Float(i + 1) * w, prof[j].0), F2(Float(i + 1) * w, prof[j + 1].0), F2(Float(i) * w, prof[j + 1].0)]
            for k in [0, 1, 2, 0, 2, 3] { add(q[k], n[k], m, F4(uv[k].x, uv[k].y, zw?.x ?? 40, zw?.y ?? style), aux: bone) }
        } }
        if let cm = cap { let j = prof.count - 1; for i in 0..<sides { for q in [P(i, j), P(i + 1, j), F3(x, prof[j].0, z + (dz?[j] ?? 0))] { add(q, F3(0, 1, 0), cm, F4(0, 0, 0, zw?.y ?? -1), aux: bone) } } }; top = old
    }
    func detail(_ f: () -> Void) { let o = fine; fine = true; f(); fine = o }
    func tree(_ x: Float, _ z: Float, _ y: Float, _ s: Float) { lathe(x, z, [(y, 0.006 * s), (y + 0.05 * s, 0.005 * s)], 10, sides: 5); for i in 0..<3 { let a = Float(i) * 2.1 + r() * 2, d: Float = i == 0 ? 0 : 0.022 * s, h = y + (0.075 + 0.02 * r()) * s, q = 0.030 * s * r(0.8, 1.2); let o = F3(x + cos(a) * d, h, z + sin(a) * d); lathe(o.x, o.z, [(h - q * 0.9, 0.004 * s), (h - q * 0.5, q * 0.7), (h + q * 0.2, q * 0.82), (h + q * 0.8, 0.002)], 7, sides: 7); if s > 0.75 { let was = fine; fine = true; for _ in 0..<(s > 1 ? 80 : 26) { let e = r() * 6.283, y = r(-0.8, 1), g = sqrt(max(0, 1 - y * y)), nn = F3(cos(e) * g, y, sin(e) * g), c = o + nn * q * r(0.72, 1.12), k = q * r(0.10, 0.19), u = simd_normalize(simd_cross(nn, F3(r(-1, 1), r(-1, 1), r(-1, 1)) + 0.01)) * k, v = simd_normalize(simd_cross(nn, u) + nn * r(-0.7, 0.7)) * k; quad(c - u, c + v * 0.55, c + u, c - v * 0.55, 7, n: nn) }; fine = was } } }
    func waterTower(_ x: Float, _ z: Float, _ y: Float) { let s = r(0.8, 1.15); for (i, j) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { beam(F3(x + i * 0.03 * s, y, z + j * 0.03 * s), F3(x + i * 0.024 * s, y + 0.07 * s, z + j * 0.024 * s), 0.003, 3) }; lathe(x, z, [(y + 0.07 * s, 0.042 * s), (y + 0.16 * s, 0.040 * s), (y + 0.161 * s, 0.045 * s), (y + 0.20 * s, 0.001)], 10, sides: 10) }
    func billboard(_ x: Float, _ z: Float, _ y: Float, _ hw: Float, _ n: F3) {
        let hh = hw * 0.5, c = F3(x, y + 0.05 + hh, z), t = F3(-n.z, 0, n.x); sign(c, n, hw, hh, kind: 0)
        for k in stride(from: Float(-0.8), through: 0.8, by: 0.4) { beam(c + t * hw * k - F3(0, hh + 0.05, 0) - n * 0.02, c + t * hw * k + F3(0, hh, 0) - n * 0.02, 0.005, 3); detail { beam(c + t * hw * k - F3(0, hh + 0.05, 0) - n * 0.12, c + t * hw * k + F3(0, hh * 0.6, 0) - n * 0.02, 0.004, 3) } }
        quad(c - t * hw - F3(0, hh, 0) - n * 0.012, c + t * hw - F3(0, hh, 0) - n * 0.012, c + t * hw + F3(0, hh, 0) - n * 0.012, c - t * hw + F3(0, hh, 0) - n * 0.012, 3, n: -n)
        detail { for k in [-0.7, 0, 0.7] as [Float] { let q = c + t * hw * k - F3(0, hh + 0.02, 0); beam(q, q + n * 0.06, 0.003, 3); beam(q + n * 0.06, q + n * 0.065 + F3(0, 0.008, 0), 0.007, 12) } }
    }
    func roofStuff(_ x: Float, _ z: Float, _ hx: Float, _ hz: Float, _ y: Float, tower: Bool = false, board: Bool = true) {
        detail { for (n, a, d) in [(F3(1, 0, 0), hz, hx), (F3(-1, 0, 0), hz, hx), (F3(0, 0, 1), hx, hz), (F3(0, 0, -1), hx, hz)] { box(x + n.x * (d - 0.006), z + n.z * (d - 0.006), n.x != 0 ? 0.008 : a, n.z != 0 ? 0.008 : a, y, y + 0.022, 2) }
            for _ in 0..<5 { let w = r(0.012, 0.035), a = x + r(-0.7, 0.7) * hx, b = z + r(-0.7, 0.7) * hz; box(a, b, w, r(0.012, 0.03), y, y + r(0.015, 0.04), r() < 0.6 ? 22 : 3); if r() < 0.5 { let o = (spin, pivot); spin = 62; pivot = F3(a, 0, b); box(a, b, w * 0.8, 0.003, y + 0.041, y + 0.043, 3); (spin, pivot) = o } }
            for _ in 0..<2 { let a = x + r(-0.7, 0.7) * hx, b = z + r(-0.7, 0.7) * hz; lathe(a, b, [(y, 0.007), (y + 0.05, 0.007), (y + 0.052, 0.012), (y + 0.06, 0.012)], 47, sides: 6) } }
        if hx > 0.13 { box(x + r(-0.4, 0.4) * hx, z + r(-0.4, 0.4) * hz, hx * 0.28, hz * 0.22, y, y + 0.07, 2) }
        let k = r()
        if !tower && k < 0.35 { waterTower(x + hx * r(-0.5, 0.5), z + hz * r(-0.5, 0.5), y) } else if board && k < 0.68 && hx > 0.14 { let ns = [F3(0, 0, -1), F3(1, 0, 0), F3(-1, 0, 0)], n = ns[Int(r() * 2.99)]; billboard(x + n.x * hx * 0.7, z + n.z * hz * 0.7, y, min(0.34, (n.x != 0 ? hz : hx) * 0.95), n) }
        else if k < 0.82 { detail { for _ in 0..<9 { tree(x + r(-0.8, 0.8) * hx, z + r(-0.8, 0.8) * hz, y, r(0.5, 0.9)) } } } else { let h = r(0.15, 0.5); beam(F3(x, y, z), F3(x, y + h, z), 0.005, 3); lathe(x, z, [(y + h, 0.007), (y + h + 0.014, 0.007)], 9, sides: 5) }
    }
    /// Ground floor: glazed shops, awnings, name boards and hanging signs.
    func shops(_ x: Float, _ z: Float, _ hx: Float, _ hz: Float, blades: Bool = true) -> Float {
        let g: Float = 0.085; box(x, z, hx, hz, 0, g, 4)
        for (n, a, d) in [(F3(1, 0, 0), hz, hx), (F3(-1, 0, 0), hz, hx), (F3(0, 0, 1), hx, hz), (F3(0, 0, -1), hx, hz)] { let t = F3(-n.z, 0, n.x), c = F3(x, 0, z) + n * d
            box(c.x, c.z, n.x != 0 ? 0.008 : a + 0.008, n.z != 0 ? 0.008 : a + 0.008, g, g + 0.022, 2)
            let cnt = max(1, Int(a * 2 / 0.17)); for i in 0..<cnt { let q = (Float(i) + 0.5) / Float(cnt) * 2 - 1, w = a / Float(cnt)
                if r() < 0.8 { sign(c + t * a * q + n * 0.010 + F3(0, g + 0.008, 0), n, w * 0.82, 0.0115, kind: 2) }
                detail { if r() < 0.55 { let p = c + t * a * q, o = F3(0, g - 0.012, 0), e = n * 0.045 + F3(0, g - 0.030, 0), ww = t * w * 0.85; quad(p - ww + o, p + ww + o, p + ww + e, p - ww + e, 19, uv: [F2(0, 0), F2(1, 0), F2(1, 1), F2(0, 1)]) }; let p = c + t * (a * q + w * 0.97); box(p.x, p.z, 0.007, 0.007, 0, g, 2) } }
            if blades && r() < 0.75 { let hh = r(0.07, 0.15), q = c + t * a * r(-0.85, 0.85) + n * (hh * 0.25 + 0.012) + F3(0, g + 0.05 + hh, 0); sign(q, t, hh * 0.25, hh, kind: 1, back: true); detail { beam(q + F3(0, hh * 0.8, 0), q + F3(0, hh * 0.8, 0) - n * (hh * 0.25 + 0.012), 0.003, 3) } } }
        return g + 0.022
    }
}

// MARK: - the catalogue of buildings

enum CityKit {
    static let FH: Float = 0.062
    static func floors(_ y: Float, _ n: Int) -> Float { y + Float(n) * FH }
    /// 0 low, 1 middle, 2 tall
    static func small(_ k: Int) -> (MB, Int) {
        let m = MB(k * 7 + 3), a = k % 32; var cls = 1
        switch a {
        case 0: // office tower on a podium
            cls = 2; let y = m.shops(0, 0, 0.42, 0.42), p = floors(y, 4); m.box(0, 0, 0.42, 0.42, y, p, 0, style: 1); m.box(0, 0, 0.30, 0.32, p, floors(p, 44 + Int(m.r() * 40)), 0, style: 0); let t = m.H; m.detail { for i in 0..<8 { m.tree(m.r(-0.38, 0.38), i % 2 == 0 ? 0.38 : -0.38, p, 0.8) } }
            m.box(0, 0, 0.24, 0.26, t, t + 0.12, 0, style: 0); m.roofStuff(0, 0, 0.24, 0.26, t + 0.12, tower: true); if m.r() < 0.6 { m.sign(F3(0, t - 0.10, -0.32), F3(0, 0, -1), 0.24, 0.12, kind: 0); m.sign(F3(0.30, t - 0.10, 0), F3(1, 0, 0), 0.24, 0.12, kind: 0) }
        case 1, 13: // set-back stone skyscraper with a crown
            cls = 2; var y = m.shops(0, 0, 0.42, 0.42), w: Float = 0.42; let n = 4 + Int(m.r() * 2.9)
            for i in 0..<n { let h = Float(max(3, 26 - i * 4 + Int(m.r() * 8))) * FH, t = y + h; m.box(0, 0, w, w, y, t, 0, style: 2); m.detail { for s in stride(from: Float(-0.8), through: 0.81, by: 0.4) { for q in [(F3(s * w, 0, w), 0), (F3(s * w, 0, -w), 0), (F3(w, 0, s * w), 1), (F3(-w, 0, s * w), 1)] { m.box(q.0.x, q.0.z, 0.008, 0.008, y, t + 0.03, 2) } } }; m.box(0, 0, w + 0.008, w + 0.008, t - 0.02, t, 2); y = t; w *= m.r(0.66, 0.82) }
            if a == 1 { for i in 0..<4 { let q = w * (1 - Float(i) * 0.2), h = y + Float(i) * 0.09; m.lathe(0, 0, [(h, q * 1.2), (h + 0.09, q * 1.05), (h + 0.091, q * 0.95)], 17, sides: 8, ex: 5) ; m.lathe(0, 0, [(h + 0.03, q * 1.22), (h + 0.045, q * 1.22)], 6, sides: 8, ex: 5) }; m.lathe(0, 0, [(y + 0.36, w * 0.35), (y + 0.9, 0.004)], 47, sides: 8) }
            else { m.lathe(0, 0, [(y, w * 1.25), (y + 0.40, 0.012)], 14, sides: 4, flat: true); m.beam(F3(0, y + 0.38, 0), F3(0, y + 0.62, 0), 0.005, 17); m.lathe(0, 0, [(y + 0.62, 0.008), (y + 0.634, 0.008)], 9, sides: 5) }
        case 2, 14: // brick loft with fire escapes
            let y = m.shops(0, 0, 0.42, 0.40), n = 6 + Int(m.r() * 9), t = floors(y, n); m.box(0, 0, 0.42, 0.40, y, t, 0, style: 3); m.box(0, 0, 0.435, 0.415, t - 0.012, t + 0.018, 2); m.detail { for s in [-1, 1] as [Float] { let z0: Float = 0.40 * s; for x0 in [-0.2, 0.18] as [Float] { for i in 1..<n { let h = floors(y, i); m.box(x0, z0 + 0.026 * s, 0.075, 0.024, h, h + 0.003, 3); m.box(x0, z0 + 0.049 * s, 0.075, 0.001, h + 0.003, h + 0.022, 3); if i < n - 1 { let d: Float = i % 2 == 0 ? 1 : -1; m.beam(F3(x0 - 0.06 * d, h, z0 + 0.03 * s), F3(x0 + 0.06 * d, h + FH, z0 + 0.03 * s), 0.003, 3) } } } } }
            m.roofStuff(0, 0, 0.42, 0.40, t); m.waterTower(0.22, 0.2, t); cls = n > 10 ? 1 : 0
            if a == 14 { m.sign(F3(-0.42, y + (t - y) * 0.55, 0), F3(-1, 0, 0), min(0.36, t - y), min(0.18, (t - y) * 0.4), kind: 0) }
        case 3, 15: // a terrace of narrow houses
            cls = 0; for i in 0..<4 { let z = -0.33 + Float(i) * 0.22, n = 3 + Int(m.r() * 2.5), t = floors(0.02, n), st = [3, 5, 7, 3][Int(m.r() * 3.99)]; m.box(0, z, 0.36 + m.r(0, 0.03), 0.107, 0, t, 0, style: Float(st)); m.box(0, z, 0.41, 0.11, t, t + 0.02, m.r() < 0.5 ? 14 : 2)
                m.detail { for s in [-1, 1] as [Float] { for j in 0..<4 { m.box(s * (0.40 + Float(j) * 0.014), z + 0.05, 0.008, 0.022, 0, 0.032 - Float(j) * 0.008, 2) }; m.box(s * 0.395, z + 0.05, 0.004, 0.018, 0.032, 0.075, 10); m.box(s * 0.402, z + 0.05, 0.006, 0.006, 0.082, 0.088, 12) } }; if m.r() < 0.4 { m.detail { for _ in 0..<4 { m.tree(m.r(-0.3, 0.3), z, t + 0.02, 0.6) } } } else { m.box(m.r(-0.2, 0.2), z, 0.02, 0.03, t, t + 0.07, 11) } }
        case 4, 16: // flats with balconies
            let y = m.shops(0, 0, 0.36, 0.40), n = 14 + Int(m.r() * 26), t = floors(y, n), hz: Float = a == 4 ? 0.40 : 0.28; m.box(0, 0, 0.32, hz, y, t, 0, style: 5)
            m.detail { for i in 0..<n { let h = floors(y, i); for s in [-1, 1] as [Float] { if a == 4 || (i + (s > 0 ? 1 : 0)) % 2 == 0 { m.box(s * 0.345, 0, 0.028, hz, h - 0.004, h + 0.002, 22, floor: true); m.box(s * 0.371, 0, 0.0015, hz, h + 0.002, h + 0.021, 8); if m.r() < 0.4 { m.tree(s * 0.352, m.r(-0.8, 0.8) * hz, h, 0.32) } } } } }
            m.roofStuff(0, 0, 0.32, hz, t); cls = n > 26 ? 2 : 1
        case 5: // stacked, overhanging concrete
            var y = m.shops(0, 0, 0.34, 0.34); for i in 0..<5 { let n = 3 + Int(m.r() * 4), dx = m.r(-0.09, 0.09), dz = m.r(-0.09, 0.09), t = floors(y, n); m.box(dx, dz, 0.33, 0.33, y, t, 0, style: 4, floor: true); m.box(dx * 0.3, dz * 0.3, 0.26, 0.26, t, t + 0.03, 3); y = t + 0.03; if i == 4 { m.roofStuff(dx, dz, 0.3, 0.3, y - 0.03) } }
        case 6: // glass cubes, each one turned
            cls = 2; var y = m.shops(0, 0, 0.36, 0.36); for i in 0..<6 { let t = floors(y, 9 + Int(m.r() * 6)); m.box(0, 0, 0.29, 0.29, y, t, 0, style: 0, yaw: Float(i) * 0.26, floor: true); m.box(0, 0, 0.22, 0.22, t, t + 0.05, 12, roof: 3); y = t + 0.05 }; m.billboard(0, 0, y, 0.26, F3(0, 0, -1))
        case 7: // round tower with lit rings
            cls = 2; let y = m.shops(0, 0, 0.38, 0.38), t = floors(y, 40 + Int(m.r() * 34)); m.lathe(0, 0, [(y, 0.33), (t, 0.33)], 0, sides: 26, style: 1, cap: 1); for i in 0..<6 { let h = y + (t - y) * Float(i + 1) / 6; m.lathe(0, 0, [(h - 0.012, 0.336), (h, 0.336)], 6, sides: 26) }; m.lathe(0, 0, [(t, 0.24), (t + 0.10, 0.24)], 8, sides: 20, cap: 1); m.lathe(0, 0, [(t + 0.10, 0.02), (t + 0.7, 0.003)], 3, sides: 6); m.lathe(0, 0, [(t + 0.7, 0.008), (t + 0.715, 0.008)], 9, sides: 5)
        case 8: // tapering diagrid
            cls = 2; let y = m.shops(0, 0, 0.42, 0.42), t = floors(y, 60 + Int(m.r() * 30)); m.lathe(0, 0, [(y, 0.42), (y + (t - y) * 0.5, 0.36), (t, 0.24)], 0, sides: 4 * 5, ex: 7, style: 6, cap: 1); m.lathe(0, 0, [(t, 0.24), (t + 0.05, 0.23)], 6, sides: 20, ex: 7); m.lathe(0, 0, [(t + 0.05, 0.16), (t + 0.5, 0.004)], 8, sides: 4, flat: true)
        case 9: // sail
            cls = 2; let y = m.shops(0, 0, 0.40, 0.36), t = floors(y, 54 + Int(m.r() * 24)); var pr: [(Float, Float)] = []; for i in 0...14 { let u = Float(i) / 14; pr.append((y + (t - y) * u, 0.40 * sqrt(max(1 - pow(u, 2.6) * 0.96, 0)))) }; m.lathe(0, 0, pr, 0, sides: 24, sz: 0.55, style: 0, cap: 1); m.detail { for i in 1..<14 { m.lathe(0, 0, [(pr[i].0 - 0.004, pr[i].1 + 0.008), (pr[i].0, pr[i].1 + 0.008)], 47, sides: 24, sz: 0.56) } }; m.beam(F3(0, y, -0.225), F3(0, t + 0.3, 0), 0.008, 6)
        case 10: // slanted roof
            cls = 2; let y = m.shops(0, 0, 0.38, 0.38), t = floors(y, 46 + Int(m.r() * 26)), w: Float = 0.33, e = t + 0.55; m.box(0, 0, w, w, y, t, 0, style: 1); m.top = e
            m.quad(F3(-w, t, -w), F3(w, t, -w), F3(w, e, w), F3(-w, e, w), 8, n: simd_normalize(F3(0, 0.77, -0.64))); m.wall(F3(0, 0, w), F3(0, 0, 1), w, t, e, 0, style: 1); for s in [-1, 1] as [Float] { for q in [F3(s * w, t, -w), F3(s * w, t, w), F3(s * w, e, w)] { m.add(q, F3(s, 0, 0), 2) } }; m.beam(F3(-w, t, -w), F3(-w, e, w), 0.007, 6); m.beam(F3(w, t, -w), F3(w, e, w), 0.007, 6)
        case 11: // the tower with a hole in it
            cls = 2; let y = m.shops(0, 0, 0.42, 0.40), t = floors(y, 62 + Int(m.r() * 20)), h = t - 0.95; m.box(0, 0, 0.40, 0.24, y, h, 0, style: 0); for s in [-1, 1] as [Float] { m.box(s * 0.31, 0, 0.09, 0.24, h, t - 0.2, 0, style: 0) }; m.box(0, 0, 0.40, 0.24, t - 0.2, t, 0, style: 0, floor: true); m.box(0, 0, 0.215, 0.245, h, h + 0.02, 6); m.box(0, 0, 0.215, 0.245, t - 0.22, t - 0.2, 6); m.roofStuff(0, 0, 0.36, 0.22, t, tower: true, board: false)
        case 12: // pagoda
            var y: Float = 0.05; m.box(0, 0, 0.42, 0.42, 0, y, 2); for i in 0..<7 { let w = 0.31 - Float(i) * 0.030, t = y + 0.16 - Float(i) * 0.008; m.box(0, 0, w, w, y, t, i == 0 ? 4 : 0, style: 5); m.lathe(0, 0, [(t - 0.02, w * 1.72), (t + 0.012, w * 1.50), (t + 0.05, w * 1.05)], 14, sides: 4, flat: true); m.lathe(0, 0, [(t - 0.024, w * 1.73), (t - 0.018, w * 1.73)], 12, sides: 4, flat: true); m.detail { for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { m.lathe(a * w * 1.16, b * w * 1.16, [(t - 0.05, 0.004), (t - 0.042, 0.012), (t - 0.03, 0.012), (t - 0.022, 0.004)], 12, sides: 6) } }; y = t + 0.05 }; m.lathe(0, 0, [(y, 0.03), (y + 0.10, 0.012), (y + 0.13, 0.022), (y + 0.30, 0.002)], 17, sides: 8)
        case 17: // parking
            cls = 0; let n = 5 + Int(m.r() * 4); for i in 0...n { let h = Float(i) * 0.075; m.box(0, 0, 0.42, 0.42, h, h + 0.012, 2, floor: true); if i < n { m.box(0, 0, 0.41, 0.41, h + 0.012, h + 0.030, 2); m.box(0, 0, 0.05, 0.05, h, h + 0.075, 2); m.detail { for j in 0..<9 { for s in [-1, 1] as [Float] { if m.r() < 0.75 { let z = -0.36 + Float(j) * 0.09; m.box(s * 0.36, z, 0.04, 0.022, h + 0.03, h + 0.045, 40); m.box(s * 0.355, z, 0.02, 0.019, h + 0.045, h + 0.058, 41) } } }; m.box(0, 0.38, 0.35, 0.004, h + 0.068, h + 0.072, 12); m.box(0, -0.38, 0.35, 0.004, h + 0.068, h + 0.072, 12) } } }; m.sign(F3(0, 0.30, -0.425), F3(0, 0, -1), 0.05, 0.19, kind: 1)
        case 18: // picture palace
            cls = 0; let y = m.shops(0, 0, 0.42, 0.42, blades: false); m.box(0, 0, 0.42, 0.42, y, 0.45, 11); m.box(0, 0, 0.30, 0.36, 0.45, 0.60, 11)
            for (n, t) in [(F3(-1, 0, 0), F3(0, 0, 1)), (F3(1, 0, 0), F3(0, 0, 1)), (F3(0, 0, -1), F3(1, 0, 0))] { let c = n * 0.42; m.box(c.x + n.x * 0.05, c.z + n.z * 0.05, n.x != 0 ? 0.06 : 0.22, n.x != 0 ? 0.22 : 0.06, 0.10, 0.15, 6, roof: 3, floor: true); m.sign(c + n * 0.112 + F3(0, 0.125, 0), n, 0.21, 0.022, kind: 2); m.sign(c + n * 0.004 + F3(0, 0.30, 0), n, 0.22, 0.11, kind: 0); m.sign(c + n * 0.05 + t * 0.34 + F3(0, 0.36, 0), t, 0.045, 0.18, kind: 1, back: true); m.detail { for i in 0..<14 { let q = c + n * 0.113 + t * (Float(i) / 13 * 0.44 - 0.22) + F3(0, 0.153, 0); m.box(q.x, q.z, 0.004, 0.004, q.y, q.y + 0.007, 12) } } }
        case 19: // nothing but screens
            let y = m.shops(0, 0, 0.36, 0.36); var h = y; m.box(0, 0, 0.36, 0.36, y, y + 1.9 + m.r() * 0.8, 3); let t = m.H; while h < t - 0.3 { let q = m.r(0.13, 0.17); for n in [F3(1, 0, 0), F3(-1, 0, 0), F3(0, 0, 1), F3(0, 0, -1)] { m.sign(n * 0.364 + F3(0, h + q + 0.01, 0), n, 0.33, q, kind: 0) }; h += q * 2 + 0.02; if m.r() < 0.5 { for n in [F3(1, 0, 0), F3(-1, 0, 0), F3(0, 0, 1), F3(0, 0, -1)] { m.sign(n * 0.372 + F3(0, h + 0.022, 0), n, 0.37, 0.02, kind: 3) }; h += 0.05 } }; m.billboard(0, 0, t, 0.33, F3(0, 0, -1))
        case 20: // terraces and trees
            var y = m.shops(0, 0, 0.42, 0.42), w: Float = 0.42; for i in 0..<9 { let t = floors(y, 3 + Int(m.r() * 2)); m.box(0, 0, w, w, y, t, 0, style: 5); let v = w; w = max(0.13, w - 0.034 + (i % 3 == 2 ? 0.02 : 0)); m.box(0, 0, v + 0.01, v + 0.01, t, t + 0.012, 18); for j in 0..<10 { let q = m.r(-1, 1) * v, e = v - 0.01; let p = [F2(q, e), F2(q, -e), F2(e, q), F2(-e, q)][j % 4]; if j < 4 { m.tree(p.x, p.y, t + 0.012, 0.9) } else { m.detail { m.tree(p.x, p.y, t + 0.012, m.r(0.5, 1.0)) } } }; y = t + 0.012 }
        case 21: // works
            cls = 0; m.box(-0.05, 0, 0.34, 0.40, 0, 0.26, 11); for i in 0..<4 { let z = -0.3 + Float(i) * 0.2; m.quad(F3(-0.39, 0.26, z - 0.1), F3(0.29, 0.26, z - 0.1), F3(0.29, 0.36, z + 0.1), F3(-0.39, 0.36, z + 0.1), 3, n: simd_normalize(F3(0, 1, -0.5))); m.quad(F3(-0.39, 0.26, z + 0.1), F3(0.29, 0.26, z + 0.1), F3(0.29, 0.36, z + 0.1), F3(-0.39, 0.36, z + 0.1), 12, n: F3(0, 0, 1)) }; for z in [-0.25, 0.05] as [Float] { m.lathe(0.36, z, [(0, 0.045), (0.95, 0.030), (0.96, 0.036), (1.0, 0.036)], 11, sides: 10); m.lathe(0.36, z, [(1.0, 0.03), (1.012, 0.03)], 9, sides: 8) }; for i in 0..<3 { m.beam(F3(-0.3, 0.30 + Float(i) * 0.03, -0.42), F3(0.36, 0.30 + Float(i) * 0.03, -0.42), 0.012, 47) }
        case 22: // clock tower
            let y = m.shops(0, 0, 0.30, 0.30); m.box(0, 0, 0.30, 0.30, y, 0.55, 0, style: 2); m.box(0, 0, 0.15, 0.15, 0.55, 1.75, 0, style: 3); m.box(0, 0, 0.17, 0.17, 1.75, 2.05, 2); for n in [F3(1, 0, 0), F3(-1, 0, 0), F3(0, 0, 1), F3(0, 0, -1)] { let c = n * 0.174 + F3(0, 1.90, 0), t = F3(-n.z, 0, n.x); for i in 0..<20 { let a = Float(i) * .pi / 10, b = a + .pi / 10; for q in [c, c + (t * cos(a) + F3(0, sin(a), 0)) * 0.12, c + (t * cos(b) + F3(0, sin(b), 0)) * 0.12] { m.add(q, n, 12) } }; m.beam(c + n * 0.004, c + n * 0.004 + (t * 0.6 + F3(0, 0.8, 0)) * 0.10, 0.004, 3); m.beam(c + n * 0.004, c + n * 0.004 + (t * -0.8 + F3(0, 0.3, 0)) * 0.07, 0.005, 3) }; m.lathe(0, 0, [(2.05, 0.26), (2.55, 0.006)], 14, sides: 4, flat: true); m.lathe(0, 0, [(2.55, 0.007), (2.57, 0.007)], 9, sides: 5)
        case 24: // palm house
            cls = 0; m.box(0, 0, 0.42, 0.42, 0, 0.05, 2); m.box(0, 0, 0.40, 0.24, 0.05, 0.22, 48, roof: 8); for i in 0..<3 { let x = -0.27 + Float(i) * 0.27, r0: Float = i == 1 ? 0.24 : 0.15, y0: Float = 0.22; var pr: [(Float, Float)] = []; for j in 0...7 { let u = Float(j) / 7 * .pi / 2; pr.append((y0 + sin(u) * r0 * 1.15, max(cos(u) * r0, 0.004))) }; m.lathe(x, 0, pr, 8, sides: 18); for q in 0..<9 { let e = Float(q) * 2 * .pi / 9; for j in 0..<7 { m.beam(F3(x + cos(e) * pr[j].1, pr[j].0, sin(e) * pr[j].1), F3(x + cos(e) * pr[j + 1].1, pr[j + 1].0, sin(e) * pr[j + 1].1), 0.0035, 22) } }; m.lathe(x, 0, [(y0, r0 * 0.8), (y0 + 0.02, r0 * 0.8)], 12, sides: 12) }; for i in 0..<10 { m.tree(m.r(-0.38, 0.38), i % 2 == 0 ? 0.34 : -0.34, 0.05, m.r(0.9, 1.6)) }
        case 25: // observatory
            cls = 0; let y = m.shops(0, 0, 0.42, 0.42); m.box(0, 0, 0.40, 0.40, y, 0.34, 0, style: 2); m.lathe(0, 0, [(0.34, 0.34), (0.50, 0.34), (0.51, 0.36), (0.53, 0.36)], 22, sides: 28); var pr: [(Float, Float)] = []; for j in 0...9 { let u = Float(j) / 9 * .pi / 2; pr.append((0.53 + sin(u) * 0.33, max(cos(u) * 0.33, 0.004))) }; m.lathe(0, 0, pr, 17, sides: 28); for j in 0..<8 { let a = pr[j], b = pr[j + 1]; m.quad(F3(-0.05, a.0, -a.1 - 0.006), F3(0.05, a.0, -a.1 - 0.006), F3(0.05, b.0 + 0.004, -b.1 - 0.006), F3(-0.05, b.0 + 0.004, -b.1 - 0.006), 3) }; m.beam(F3(0, 0.60, -0.10), F3(0, 0.86, -0.42), 0.035, 22); m.beam(F3(0, 0.86, -0.42), F3(0, 0.875, -0.44), 0.040, 3)
        case 26: // flat iron
            cls = 2; let t = floors(0.1, 24 + Int(m.r() * 14)), a = F2(0, -0.44), b = F2(0.42, 0.42), c = F2(-0.42, 0.42); for (p, q) in [(a, c), (c, b), (b, a)] { let o = (p + q) / 2, d = simd_normalize(q - p), n = F3(-d.y, 0, d.x), h = simd_length(q - p) / 2, k = simd_dot(F2(n.x, n.z), o) > 0 ? n : -n; m.top = t; m.wall(F3(o.x, 0, o.y), k, h, 0, 0.1, 4); m.wall(F3(o.x, 0, o.y), k, h, 0.1, t, 0, style: 2); for y in [0.1, t * 0.3, t * 0.7, t - 0.03] as [Float] { m.wall(F3(o.x, 0, o.y) + k * 0.012, k, h, y, y + 0.025, 2) }; m.top = 0 }; m.quad(F3(a.x, t, a.y), F3(b.x, t, b.y), F3(c.x, t, c.y), F3(a.x, t, a.y), 1, n: F3(0, 1, 0)); m.waterTower(0.05, 0.2, t); m.lathe(0, -0.41, [(0, 0.03), (t, 0.03), (t + 0.05, 0.02), (t + 0.14, 0.002)], 2, sides: 8)
        case 27: // capsules, plugged in at odd angles
            cls = 1; let y = m.shops(0, 0, 0.36, 0.36), n = 11 + Int(m.r() * 6); for s in [-0.17, 0.17] as [Float] { m.box(s, s * 0.4, 0.05, 0.05, y, y + Float(n) * 0.13 + 0.1, 3); m.beam(F3(s, y + Float(n) * 0.13, s * 0.4), F3(s, y + Float(n) * 0.13 + 0.5, s * 0.4), 0.004, 3) }; for i in 0..<n { for q in 0..<6 where m.r() < 0.9 { let x = [-0.27, 0, 0.27, -0.27, 0, 0.27][q] as Float + m.r(-0.02, 0.02), z: Float = (q < 3 ? -0.20 : 0.20) + m.r(-0.05, 0.05), h = y + Float(i) * 0.13 + 0.01, f: Float = q < 3 ? -1 : 1; m.box(x, z, 0.12, 0.13, h, h + 0.112, 22, floor: true); let c = F3(x, h + 0.056, z + f * 0.1315); for e in 0..<14 { let a = Float(e) * .pi / 7, b = a + .pi / 7; for v in [c, c + F3(cos(a), sin(a), 0) * 0.040, c + F3(cos(b), sin(b), 0) * 0.040] { m.add(v, F3(0, 0, f), m.r() < 0.02 ? 6 : (i * 7 + q * 3) % 5 < 3 ? 12 : 8) } } } }
        case 28: // market hall
            cls = 0; for i in 0..<7 { let z = -0.39 + Float(i) * 0.13; for j in 0..<12 { let a = Float(j) / 12 * .pi, b = Float(j + 1) / 12 * .pi, p = F3(cos(a) * 0.41, 0.12 + sin(a) * 0.30, z), q = F3(cos(b) * 0.41, 0.12 + sin(b) * 0.30, z); m.beam(p, q, 0.010, 14); if i < 6 { m.quad(p, q, q + F3(0, 0, 0.13), p + F3(0, 0, 0.13), j % 3 == 1 ? 12 : 8, n: simd_normalize(F3(cos(a), sin(a), 0))) } }; for s in [-1, 1] as [Float] { m.box(s * 0.41, z, 0.012, 0.012, 0, 0.12, 14) } }; m.box(0, 0, 0.42, 0.42, 0, 0.006, 2); m.detail { for i in 0..<20 { let x = m.r(-0.34, 0.34), z = m.r(-0.36, 0.36); m.box(x, z, 0.03, 0.02, 0.006, 0.030, 10); m.box(x, z, 0.036, 0.026, 0.062, 0.066, 19, floor: true); m.box(x - 0.03, z, 0.002, 0.002, 0.03, 0.062, 3); m.box(x + 0.03, z, 0.002, 0.002, 0.03, 0.062, 3) } }; m.sign(F3(0, 0.50, -0.40), F3(0, 0, -1), 0.26, 0.035, kind: 2, back: true)
        case 29: // leaning stack of books
            cls = 1; var y = m.shops(0, 0, 0.40, 0.40); for i in 0..<9 { let h = m.r(0.13, 0.26), w = m.r(0.28, 0.40), a = m.r(-0.35, 0.35); m.box(m.r(-0.03, 0.03), 0, w, w * 0.8, y, y + 0.018, [28, 14, 11, 15][i % 4], yaw: a, floor: true); m.box(0, 0, w * 0.94, w * 0.75, y + 0.018, y + h, 0, style: 5, yaw: a); m.box(0, 0, w, w * 0.8, y + h, y + h + 0.018, [28, 14, 11, 15][i % 4], yaw: a, floor: true); y += h + 0.018 }; m.roofStuff(0, 0, 0.2, 0.2, y)
        case 30: // three towers grown together
            cls = 2; let y = m.shops(0, 0, 0.42, 0.42); for i in 0..<3 { let a = Float(i) * 2.094, n = floors(y, 30 + i * 12 + Int(m.r() * 12)); m.lathe(cos(a) * 0.17, sin(a) * 0.17, [(y, 0.23), (n, 0.19)], 0, sides: 22, style: Float([0, 6, 1][i]), cap: 1); m.lathe(cos(a) * 0.17, sin(a) * 0.17, [(n - 0.03, 0.196), (n - 0.005, 0.196)], 6, sides: 22); m.lathe(cos(a) * 0.17, sin(a) * 0.17, [(n, 0.03), (n + 0.5, 0.003)], 47, sides: 6) }
        case 31: // bathhouse with a steaming roof pool
            cls = 0; let y = m.shops(0, 0, 0.42, 0.42); m.box(0, 0, 0.40, 0.40, y, 0.40, 0, style: 5); m.lathe(0, 0, [(0.38, 0.62), (0.41, 0.52), (0.44, 0.44)], 14, sides: 4, flat: true); m.box(0, 0, 0.30, 0.30, 0.44, 0.47, 10); m.quad(F3(-0.26, 0.472, -0.26), F3(0.26, 0.472, -0.26), F3(0.26, 0.472, 0.26), F3(-0.26, 0.472, 0.26), 16, n: F3(0, 1, 0)); for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { m.lathe(a * 0.28, b * 0.28, [(0.47, 0.012), (0.53, 0.012), (0.535, 0.022), (0.57, 0.022), (0.59, 0.004)], 12, sides: 6) }
        default: // a tower that is a screen
            cls = 2; let y = m.shops(0, 0, 0.36, 0.36), t = floors(y, 44 + Int(m.r() * 40)); if k % 2 == 0 { m.box(0, 0, 0.28, 0.28, y, t, 13); m.roofStuff(0, 0, 0.28, 0.28, t, tower: true) } else { m.lathe(0, 0, [(y, 0.30), (t, 0.24)], 13, sides: 20, ex: 4, cap: 1); m.lathe(0, 0, [(t, 0.10), (t + 0.45, 0.004)], 8, sides: 8) }
        }
        return (m, cls)
    }
    /// Two-by-two landmarks.
    static func big(_ k: Int) -> MB {
        let m = MB(k * 13 + 101)
        switch k {
        case 0, 1: let n = 7.2 - Float(k) * 1.6; var pr: [(Float, Float)] = []; for i in 0...26 { let u = Float(i) / 26; pr.append((u * n, 0.80 * (1 - 0.32 * u))) }; m.lathe(0, 0, pr, 0, sides: 40, ex: 6, tw: k == 0 ? 2.3 : -1.5, style: 0, cap: 1); m.lathe(0, 0, [(n - 0.05, 0.55), (n + 0.02, 0.552)], 6, sides: 40, ex: 6, tw: k == 0 ? 2.3 : -1.5); m.lathe(0, 0, [(0, 0.90), (0.09, 0.90)], 4, sides: 40, ex: 6, cap: 2)
        case 2: var pr: [(Float, Float)] = []; for i in 0...26 { let u = Float(i) / 26; pr.append((u * 5.6, 0.82 * (0.70 + 0.42 * sin(u * 2.5 + 0.45) - 0.66 * pow(u, 5)))) }; m.lathe(0, 0, pr, 0, sides: 36, style: 6, cap: 12)
        case 3: for i in 0..<5 { let y = Float(i) * 1.25; m.box(0, 0, 0.66 - Float(i) * 0.07, 0.66 - Float(i) * 0.07, y, y + 1.2, 0, style: 0, yaw: Float(i) * 0.39, floor: true); m.box(0, 0, 0.48 - Float(i) * 0.06, 0.48 - Float(i) * 0.06, y + 1.2, y + 1.25, 12, roof: 3) }; m.beam(F3(0, 6.2, 0), F3(0, 7.4, 0), 0.012, 3)
        case 4: // twins and their bridges
            for s in [-1, 1] as [Float] { let y = m.shops(s * 0.52, 0, 0.36, 0.42); m.box(s * 0.52, 0, 0.34, 0.40, y, 5.4, 0, style: 0); m.lathe(s * 0.52, 0, [(5.4, 0.42), (6.1, 0.02)], 8, sides: 4, flat: true); m.beam(F3(s * 0.52, 6.0, 0), F3(s * 0.52, 6.9, 0), 0.008, 3); m.lathe(s * 0.52, 0, [(6.9, 0.01), (6.92, 0.01)], 9, sides: 5) }
            for h in [2.2, 3.9] as [Float] { m.box(0, 0, 0.20, 0.07, h, h + 0.10, 48, roof: 3, floor: true); m.beam(F3(-0.19, h - 0.35, 0), F3(0, h, 0), 0.010, 47); m.beam(F3(0.19, h - 0.35, 0), F3(0, h, 0), 0.010, 47) }
        case 5, 6: // a park
            m.box(0, 0, 0.95, 0.95, 0, 0.012, 18); m.lathe(0.15, 0.1, [(0.0125, 0.42), (0.013, 0.01)], 16, sides: 28, sz: 0.7); m.lathe(0.15, 0.1, [(0.0125, 0.45), (0.020, 0.44), (0.0125, 0.42)], 2, sides: 28, sz: 0.7)
            for i in 0..<46 { let x = m.r(-0.92, 0.92), z = m.r(-0.92, 0.92); if simd_length(F2(x - 0.15, (z - 0.1) / 0.7)) < 0.5 { continue }; if i < 26 { m.tree(x, z, 0.012, m.r(1.2, 2.2)) } else { m.detail { m.tree(x, z, 0.012, m.r(0.9, 1.6)) } } }
            m.detail { for i in 0..<12 { let a = Float(i) * .pi / 6; let x = 0.15 + cos(a) * 0.5, z = 0.1 + sin(a) * 0.38; m.beam(F3(x, 0.01, z), F3(x, 0.09, z), 0.002, 3); m.lathe(x, z, [(0.09, 0.003), (0.095, 0.009), (0.103, 0.003)], 12, sides: 6) } }
            if k == 6 { m.lathe(-0.6, -0.6, [(0.012, 0.02), (0.012, 0.16), (0.03, 0.16), (0.031, 0.13)], 2, sides: 16, cap: 2); for i in 0..<8 { let a = Float(i) * .pi / 4; m.beam(F3(-0.6 + cos(a) * 0.12, 0.03, -0.6 + sin(a) * 0.12), F3(-0.6 + cos(a) * 0.12, 0.13, -0.6 + sin(a) * 0.12), 0.006, 22) }; m.lathe(-0.6, -0.6, [(0.13, 0.15), (0.14, 0.15), (0.18, 0.09), (0.21, 0.002)], 14, sides: 16) } else { m.box(-0.6, -0.55, 0.05, 0.05, 0.012, 0.10, 2); m.lathe(-0.6, -0.55, [(0.10, 0.03), (0.17, 0.022), (0.24, 0.034), (0.28, 0.018), (0.30, 0.026), (0.335, 0.002)], 17, sides: 10) }
        case 7: // stadium
            m.lathe(0, 0, [(0, 0.95), (0.30, 0.99), (0.42, 0.92), (0.43, 0.70)], 2, sides: 40, sz: 0.86); m.lathe(0, 0, [(0.38, 0.88), (0.06, 0.52)], 3, sides: 40, sz: 0.86); m.lathe(0, 0, [(0.055, 0.53), (0.056, 0.001)], 18, sides: 40, sz: 0.86); m.lathe(0, 0, [(0.32, 0.995), (0.345, 0.99)], 6, sides: 40, sz: 0.86); for i in 0..<16 { let a = Float(i) * .pi / 8; m.beam(F3(cos(a) * 0.93, 0.42, sin(a) * 0.80), F3(cos(a) * 0.72, 0.50, sin(a) * 0.62), 0.006, 12) }; for n in [F3(1, 0, 0), F3(-1, 0, 0), F3(0, 0, 1), F3(0, 0, -1)] { m.sign(F3(n.x * 1.0, 0.18, n.z * 0.87), n, 0.16, 0.08, kind: 0) }
        case 8: // big wheel
            m.box(0, 0, 0.9, 0.5, 0, 0.02, 2); for z in [-0.12, 0.12] as [Float] { for s in [-1, 1] as [Float] { m.beam(F3(s * 0.45, 0, z * 1.6), F3(0, 1.02, z), 0.016, 22) } }; m.spin = 60; for z in [-0.07, 0.07] as [Float] { for i in 0..<32 { let a = Float(i) * .pi / 16, b = a + .pi / 16, c = F3(0, 1.02, z); m.beam(c + F3(cos(a), sin(a), 0) * 0.92, c + F3(cos(b), sin(b), 0) * 0.92, 0.008, i % 2 == 0 ? 6 : 12); if i % 2 == 0 { m.beam(c, c + F3(cos(a), sin(a), 0) * 0.92, 0.003, 47) } } }; for i in 0..<16 { let a = Float(i) * .pi / 8, c = F3(cos(a) * 0.92, 1.02 + sin(a) * 0.92, 0); m.beam(c - F3(0, 0, 0.05), c + F3(0, 0, 0.05), 0.040, 41); m.beam(c - F3(0, 0, 0.03), c + F3(0, 0, 0.03), 0.043, 12) }; m.spin = 0; m.detail { for i in 0..<8 { m.tree(m.r(-0.9, 0.9), i % 2 == 0 ? 0.7 : -0.7, 0, 1.4) } }; m.billboard(0.1, -0.75, 0, 0.3, F3(0, 0, -1))
        case 9: // going up
            for i in 0..<26 { let h = Float(i) * 0.11; m.box(0.15, 0.1, 0.55, 0.55, h, h + 0.014, 2, floor: true); if i < 22 { for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1), (0, -1), (0, 1)] as [(Float, Float)] { m.box(0.15 + a * 0.5, 0.1 + b * 0.5, 0.014, 0.014, h, h + 0.11, i > 16 ? 3 : 2) }; if i < 9 { m.box(0.15, 0.1, 0.54, 0.54, h + 0.014, h + 0.11, 0, style: 0) } else { m.detail { m.box(m.r(-0.2, 0.5), m.r(-0.3, 0.5), 0.02, 0.02, h + 0.09, h + 0.10, 12) } } } }
            m.sign(F3(0.15, 1.3, -0.462), F3(0, 0, -1), 0.4, 0.2, kind: 0); func mast(_ a: F3, _ b: F3) { let n = 26; for i in 0..<n { let p = a + (b - a) * Float(i) / Float(n), q = a + (b - a) * Float(i + 1) / Float(n), w: Float = 0.022, u = abs(b.y - a.y) > 1 ? F3(w, 0, w) : F3(0, w, w), v = abs(b.y - a.y) > 1 ? F3(w, 0, -w) : F3(0, w, -w); for o in [u, -u, v, -v] { m.beam(p + o, q + o, 0.004, 15) }; m.beam(p + u, q - u, 0.003, 15); m.beam(p + v, q - v, 0.003, 15) } }
            mast(F3(-0.65, 0, -0.65), F3(-0.65, 3.6, -0.65)); let old = m.far.count; m.spin = 61; mast(F3(-0.35, 3.62, 0), F3(1.35, 3.62, 0)); m.box(-0.30, 0, 0.09, 0.05, 3.5, 3.62, 2); m.box(0.02, 0, 0.04, 0.04, 3.54, 3.66, 15); m.beam(F3(1.0, 2.9, 0), F3(1.0, 3.6, 0), 0.002, 3); m.beam(F3(0.9, 2.88, 0), F3(1.1, 2.88, 0), 0.016, 47); m.spin = 0; for i in old..<m.far.count { m.far[i].u = F4(-0.65, -0.65, 0, -1) }
        case 10: // capitol
            m.box(0, 0, 0.95, 0.62, 0, 0.06, 2); m.box(0, 0, 0.88, 0.50, 0.06, 0.42, 0, style: 2); m.box(0, 0, 0.92, 0.54, 0.42, 0.46, 22); m.detail { for i in 0..<16 { for s in [-1, 1] as [Float] { let x = -0.6 + Float(i) * 0.08; m.lathe(x, s * 0.56, [(0.06, 0.016), (0.40, 0.013), (0.42, 0.018)], 22, sides: 8) } } }; m.box(0, 0, 0.36, 0.36, 0.46, 0.58, 22); m.lathe(0, 0, [(0.58, 0.32), (0.80, 0.32), (0.82, 0.35), (0.83, 0.33), (0.98, 0.31), (1.12, 0.24), (1.22, 0.12), (1.24, 0.06)], 22, sides: 28); m.lathe(0, 0, [(0.60, 0.325), (0.78, 0.325)], 12, sides: 28); m.detail { for i in 0..<20 { let a = Float(i) * .pi / 10; m.box(cos(a) * 0.335, sin(a) * 0.335, 0.012, 0.012, 0.58, 0.80, 22) } }; m.lathe(0, 0, [(1.24, 0.06), (1.36, 0.055), (1.44, 0.004)], 17, sides: 12); m.lathe(0, 0, [(1.44, 0.006), (1.60, 0.003)], 17, sides: 6)
        case 11: // needle
            for i in 0..<3 { let a = Float(i) * 2 * .pi / 3; let c = F3(cos(a), 0, sin(a)); m.beam(c * 0.55, c * 0.09 + F3(0, 2.4, 0), 0.030, 22); m.beam(c * 0.09 + F3(0, 2.4, 0), c * 0.20 + F3(0, 4.2, 0), 0.026, 22) }; m.lathe(0, 0, [(0, 0.06), (4.2, 0.06)], 47, sides: 10); m.lathe(0, 0, [(4.1, 0.12), (4.24, 0.52), (4.30, 0.56)], 22, sides: 32); m.lathe(0, 0, [(4.30, 0.52), (4.40, 0.50)], 12, sides: 32); m.lathe(0, 0, [(4.40, 0.58), (4.42, 0.58), (4.52, 0.30), (4.64, 0.10), (5.6, 0.004)], 15, sides: 32); m.lathe(0, 0, [(4.395, 0.585), (4.41, 0.585)], 6, sides: 32); m.lathe(0, 0, [(5.6, 0.012), (5.63, 0.012)], 9, sides: 6); m.lathe(0, 0, [(0, 0.50), (0.12, 0.44)], 4, sides: 24, cap: 2)
        case 12: // cathedral
            m.box(0, 0.1, 0.24, 0.72, 0, 0.62, 0, style: 2, yaw: 0); m.box(0, 0.1, 0.40, 0.70, 0, 0.32, 0, style: 2); for s in [-1, 1] as [Float] { m.quad(F3(s * 0.25, 0.62, -0.62), F3(s * 0.25, 0.62, 0.82), F3(0, 0.92, 0.82), F3(0, 0.92, -0.62), 14, n: simd_normalize(F3(s * 0.77, 0.64, 0))) ; m.box(s * 0.26, -0.72, 0.13, 0.13, 0, 1.25, 0, style: 2); m.lathe(s * 0.26, -0.72, [(1.25, 0.17), (2.05, 0.004)], 14, sides: 8, flat: true); m.lathe(s * 0.26, -0.72, [(2.05, 0.006), (2.07, 0.006)], 12, sides: 5); m.detail { for i in 0..<8 { let z = -0.5 + Float(i) * 0.18; m.beam(F3(s * 0.42, 0.30, z), F3(s * 0.25, 0.56, z), 0.012, 2); m.lathe(s * 0.42, z, [(0.30, 0.018), (0.44, 0.002)], 2, sides: 4) } } }; m.box(0, -0.70, 0.13, 0.10, 0, 0.95, 2); for i in 0..<24 { let a = Float(i) * .pi / 12, b = a + .pi / 12, c = F3(0, 0.62, -0.803); for q in [c, c + F3(cos(a), sin(a), 0) * 0.10, c + F3(cos(b), sin(b), 0) * 0.10] { m.add(q, F3(0, 0, -1), i % 2 == 0 ? 6 : 12, F4(0, 0, 0, Float(i % 6) / 6)) } }
        case 14: // the globe
            m.lathe(0, 0, [(0, 0.80), (0.10, 0.76), (0.12, 0.30), (0.40, 0.16)], 2, sides: 32); var pr: [(Float, Float)] = []; for j in 0...20 { let u = Float(j) / 20 * .pi; pr.append((1.22 - cos(u) * 0.88, max(sin(u) * 0.88, 0.003))) }; m.lathe(0, 0, pr, 0, sides: 40, style: 6); for j in [6, 10, 14] { m.lathe(0, 0, [(pr[j].0 - 0.012, pr[j].1 + 0.012), (pr[j].0 + 0.012, pr[j].1 + 0.012)], 6, sides: 40) }; m.lathe(0, 0, [(1.17, 1.02), (1.19, 1.10), (1.21, 1.02)], 47, sides: 48)
        case 15: // the great arch
            for s in [-1, 1] as [Float] { m.box(s * 0.70, 0, 0.22, 0.60, 0, 3.0, 0, style: 0) }; m.box(0, 0, 0.92, 0.60, 3.0, 3.5, 0, style: 0, floor: true); m.box(0, 0, 0.93, 0.61, 2.97, 3.0, 12, floor: true); m.box(0, 0, 0.93, 0.61, 3.5, 3.53, 22); m.detail { for i in 0..<9 { m.tree(-0.8 + Float(i) * 0.2, 0, 3.53, 1.4) } }; for i in 0..<5 { m.quad(F3(-0.42 + Float(i) * 0.17, 0.30, -0.5), F3(-0.25 + Float(i) * 0.17, 0.38, -0.4), F3(-0.25 + Float(i) * 0.17, 0.36, 0.4), F3(-0.42 + Float(i) * 0.17, 0.28, 0.5), 22) }; m.sign(F3(0, 3.25, -0.615), F3(0, 0, -1), 0.42, 0.20, kind: 0); m.sign(F3(0, 3.25, 0.615), F3(0, 0, 1), 0.42, 0.20, kind: 0)
        case 16: // roller coaster
            m.box(0, 0, 0.95, 0.95, 0, 0.012, 2); func P(_ u: Float) -> F3 { let a = u * 2 * .pi; return F3(0.72 * sin(a) * (1 - 0.25 * cos(3 * a)), 0.55 + 0.42 * sin(2 * a + 0.6) + 0.25 * cos(5 * a), 0.72 * cos(a) * (1 - 0.2 * sin(2 * a))) }; for i in 0..<120 { let a = P(Float(i) / 120), b = P(Float(i + 1) / 120), o = simd_normalize(simd_cross(b - a, F3(0, 1, 0))) * 0.022; m.beam(a + o, b + o, 0.006, 28); m.beam(a - o, b - o, 0.006, 28); if i % 2 == 0 { m.detail { m.beam(a - o, a + o, 0.004, 22) } }; if i % 5 == 0 { m.beam(F3(a.x, 0, a.z), a, 0.008, 22) } }; for i in 0..<4 { let a = P(0.12 + Float(i) * 0.012), b = P(0.131 + Float(i) * 0.012); m.beam(a + F3(0, 0.03, 0), b + F3(0, 0.03, 0), 0.022, 15) }; m.box(0, 0, 0.18, 0.10, 0.012, 0.16, 11, roof: 14); for i in 0..<16 { m.tree(m.r(-0.9, 0.9), m.r(-0.9, 0.9), 0.012, m.r(0.9, 1.6)) }; m.billboard(0, -0.86, 0, 0.36, F3(0, 0, -1))
        case 17: // tripod tower with a hanging garden
            for i in 0..<3 { let a = Float(i) * 2.094 + 0.5; for j in 0..<16 { let u = Float(j) / 16, v = Float(j + 1) / 16; func Q(_ t: Float) -> F3 { F3(cos(a + t * 1.2) * (0.80 * (1 - t) * (1 - t) + 0.10), t * 6.6, sin(a + t * 1.2) * (0.80 * (1 - t) * (1 - t) + 0.10)) }; m.beam(Q(u), Q(v), 0.075 * (1 - 0.6 * u), 47) } }; for j in 0..<4 { let y = 1.5 + Float(j) * 1.15, w = 0.44 - Float(j) * 0.08; m.lathe(0, 0, [(y, w * 0.4), (y + 0.10, w), (y + 0.55, w)], 0, sides: 30, style: 1, cap: 18); m.lathe(0, 0, [(y + 0.55, w + 0.02), (y + 0.57, w + 0.02)], 6, sides: 30); for q in 0..<7 { let e = Float(q) * 0.9; m.tree(cos(e) * w * 0.7, sin(e) * w * 0.7, y + 0.55, 1.3) } }; m.beam(F3(0, 0, 0), F3(0, 6.6, 0), 0.03, 48); m.beam(F3(0, 6.6, 0), F3(0, 8.0, 0), 0.008, 3)
        default: // stepped arcology with a waterfall of gardens
            var w: Float = 0.92, y: Float = 0; for i in 0..<9 { let t = y + 0.36; m.lathe(0, 0, [(y, w), (t, w - 0.03)], 0, sides: 24, ex: 4, style: i % 2 == 0 ? 1 : 5); m.lathe(0, 0, [(t, w + 0.02), (t + 0.02, w + 0.02), (t + 0.021, w - 0.12)], 18, sides: 24, ex: 4); for j in 0..<16 { let a = Float(j) * .pi / 8 + Float(i); let q = w * 0.97; if j % 3 == 0 { m.tree(cos(a) * q, sin(a) * q, t + 0.02, 1.5) } else { m.detail { m.tree(cos(a) * q, sin(a) * q, t + 0.02, 1.1) } } }; y = t + 0.02; w -= 0.085 }; m.lathe(0, 0, [(y, w), (y + 0.4, 0.01)], 8, sides: 6, flat: true); m.lathe(0, 0, [(y + 0.4, 0.012), (y + 0.43, 0.012)], 9, sides: 5)
        }
        return m
    }
    /// Street furniture. axis 0: along s (avenue), 1: along x (cross street), 2: crossing
    static func street(_ axis: Int, _ k: Int) -> MB {
        let m = MB(900 + axis * 10 + k); m.fine = true
        func P(_ side: Float, _ off: Float, _ along: Float) -> F2 { axis == 0 ? F2(side * off, along) : F2(along, side * off) }; let kerb: Float = axis == 0 ? 0.31 : 0.23
        if axis < 2 { for s in [-1, 1] as [Float] { for (i, a) in [-0.25, 0.25].enumerated() as EnumeratedSequence<[Float]> { let p = P(s, kerb, a), q = P(s, kerb - 0.07, a); m.beam(F3(p.x, 0, p.y), F3(p.x, 0.19, p.y), 0.0032, 3); m.beam(F3(p.x, 0.19, p.y), F3(q.x, 0.20, q.y), 0.0028, 3); m.beam(F3(q.x, 0.197, q.y), F3(q.x + (axis == 0 ? s * 0.02 : 0), 0.197, q.y + (axis == 1 ? s * 0.02 : 0)), 0.005, 12)
                if (i + k) % 2 == 0 { let b = P(s, kerb - 0.004, a); m.sign(F3(b.x, 0.135, b.y) + (axis == 0 ? F3(s * 0.022, 0, 0) : F3(0, 0, s * 0.022)), axis == 0 ? F3(0, 0, 1) : F3(1, 0, 0), 0.011, 0.034, kind: 1, back: true) } }
                for a in [-0.42, -0.08, 0.08, 0.42] as [Float] where m.r() < 0.75 { let p = P(s, kerb + 0.012, a); m.box(p.x, p.y, 0.02, 0.02, 0, 0.004, 3); m.tree(p.x, p.y, 0, m.r(1.1, 1.7)) }
                let b = P(s, kerb + 0.055, m.r(-0.1, 0.1)); switch Int(m.r() * 5) { case 0: m.box(b.x, b.y, axis == 0 ? 0.008 : 0.03, axis == 0 ? 0.03 : 0.008, 0.012, 0.016, 10)
                case 1: m.box(b.x, b.y, 0.018, 0.018, 0, 0.045, 47); m.lathe(b.x, b.y, [(0.045, 0.002), (0.075, 0.002), (0.066, 0.045), (0.085, 0.002)], 19, sides: 8); m.box(b.x, b.y, 0.012, 0.012, 0.045, 0.049, 12)     // food cart
                case 2: let e = axis == 0 ? F2(0.012, 0.075) : F2(0.075, 0.012); m.box(b.x, b.y, e.x + 0.012, e.y, 0.068, 0.072, 3); m.box(b.x + (axis == 0 ? s * 0.012 : 0), b.y + (axis == 1 ? s * 0.012 : 0), axis == 0 ? 0.001 : e.x, axis == 0 ? e.y : 0.001, 0.008, 0.068, 8); let g = P(s, kerb + 0.055, 0.075); m.sign(F3(g.x, 0.037, g.y), axis == 0 ? F3(0, 0, 1) : F3(1, 0, 0), 0.0105, 0.03, kind: 1, back: true)     // bus shelter
                case 3: m.lathe(b.x, b.y, [(0, 0.010), (0.020, 0.009), (0.024, 0.011), (0.030, 0.003)], 15, sides: 7)
                default: m.box(b.x, b.y, 0.035, 0.018, 0, 0.003, 2); m.box(b.x, b.y, 0.035, 0.001, 0, 0.028, 3); m.beam(F3(b.x - 0.034, 0, b.y), F3(b.x - 0.034, 0.055, b.y), 0.002, 14); m.lathe(b.x - 0.034, b.y, [(0.055, 0.003), (0.062, 0.008), (0.07, 0.003)], 6, sides: 6) } } }
        else { for (sx, sz) in [(-1, -1), (1, 1), (-1, 1), (1, -1)] as [(Float, Float)] { let x = sx * 0.31, z = sz * 0.23; m.beam(F3(x, 0, z), F3(x, 0.17, z), 0.0035, 3); let along = sx * sz > 0; let e = along ? F3(x - sx * 0.17, 0.17, z) : F3(x, 0.17, z - sz * 0.13); m.beam(F3(x, 0.17, z), e, 0.0025, 3); for t in [0.45, 0.98] as [Float] { let q = F3(x, 0.17, z) + (e - F3(x, 0.17, z)) * t; m.box(q.x, q.z, 0.0048, 0.0048, 0.147, 0.169, 3); m.lathe(q.x, q.z, [(0.1605, 0.0052), (0.1660, 0.0052)], along ? 52 : 53, sides: 8); m.lathe(q.x, q.z, [(0.1495, 0.0052), (0.1550, 0.0052)], along ? 54 : 55, sides: 8) }; m.sign(F3(x, 0.125, z), F3(0, 0, 1), 0.035, 0.0045, kind: 2, back: true) } }
        return m
    }
    // MARK: vehicles (front is +z)
    static func loft(_ m: MB, _ st: [(Float, Float, Float, Float)], _ mat: Float, tag: Float = 0) { // stations: z, half width, y0, y1; a rounded section swept along them
        let sec: [(Float, Float)] = mat == 41 ? [(1, 0), (0.96, 0.45), (0.89, 0.85), (0.80, 0.97), (0.45, 1), (0, 1.02)] : [(0.93, 0), (1, 0.28), (1, 0.55), (0.965, 0.80), (0.86, 0.95), (0.55, 1.0), (0, 1.03)]
        var ex: [(Float, Float, Float, Float)] = []; for i in 0..<st.count - 1 { let a = st[i], b = st[i + 1], n = m.fine ? 1 : 2; for k in 0..<n { let t = Float(k) / Float(n); ex.append((mix(a.0, b.0, t), mix(a.1, b.1, t), mix(a.2, b.2, t), mix(a.3, b.3, t))) } }; ex.append(st[st.count - 1])
        func P(_ i: Int, _ j: Int, _ s: Float) -> F3 { let q = ex[min(max(i, 0), ex.count - 1)], c = sec[min(max(j, 0), sec.count - 1)]; return F3(s * q.1 * c.0, q.2 + (q.3 - q.2) * c.1, q.0) }
        func N(_ i: Int, _ j: Int, _ s: Float) -> F3 { let a = P(i + 1, j, s) - P(i - 1, j, s), b = j == sec.count - 1 ? F3(-s, 0, 0) : P(i, j + 1, s) - P(i, j - 1, s); let n = simd_cross(a, b) * -s, l = simd_length(n); return l > 1e-9 ? n / l : F3(0, 1, 0) }
        for i in 0..<ex.count - 1 { for s in [-1, 1] as [Float] { for j in 0..<sec.count - 1 { let id = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]; for k in [0, 1, 2, 0, 2, 3] { let q = id[k]; var n = N(q.0, q.1, s); if n.y < -0.3 || n.x * s < -0.2 { n = -n }; m.add(P(q.0, q.1, s), n, mat, F4(ex[q.0].0, sec[q.1].1, abs(s) * 0.5, tag)) } } } }
        for (i, n) in [(0, Float(-1)), (ex.count - 1, Float(1))] { let c = F3(0, (ex[i].2 + ex[i].3) / 2, ex[i].0); for s in [-1, 1] as [Float] { for j in 0..<sec.count - 1 { for v in [c, P(i, j, s), P(i, j + 1, s)] { m.add(v, F3(0, 0, n), mat, F4(0, 0, 0, tag)) } }; for v in [c, P(i, 0, s), F3(0, ex[i].2, ex[i].0)] { m.add(v, F3(0, 0, n), mat, F4(0, 0, 0, tag)) } } }
    }
    static func wheels(_ m: MB, _ w: Float, _ zs: [Float], _ r: Float) { for z in zs { for s in [-1, 1] as [Float] { let c = F3(s * w, r, z); for i in 0..<12 { let a = Float(i) * .pi / 6, b = a + .pi / 6; do { let k = c + F3(s * 0.0012, 0.0005, 0), u = F3(0, cos(a), sin(a)) * r * 1.22, v = F3(0, cos(b), sin(b)) * r * 1.22; for z in [k, k + u, k + v] where true { m.add(z, F3(s, 0, 0), 42) } }; let p = F3(0, cos(a), sin(a)) * r, q = F3(0, cos(b), sin(b)) * r, t = F3(s * 0.0032, 0, 0); m.quad(c + p - t, c + q - t, c + q + t, c + p + t, 42, n: simd_normalize(p)); for (e, k, mt) in [(Float(1), Float(1), Float(42)), (1.02, 0.55, 47)] { for v in [c + t * e, c + t * e + p * k, c + t * e + q * k] { m.add(v, F3(s, 0, 0), mt) } } } } } }
    static func lights(_ m: MB, _ w: Float, _ y: Float, _ zf: Float, _ zr: Float) { for s in [-1, 1] as [Float] { m.quad(F3(s * w - 0.005, y - 0.002, zf), F3(s * w + 0.005, y - 0.002, zf), F3(s * w + 0.005, y + 0.003, zf), F3(s * w - 0.005, y + 0.003, zf), 43, n: F3(0, 0, 1)); m.quad(F3(s * w - 0.006, y - 0.001, zr), F3(s * w + 0.006, y - 0.001, zr), F3(s * w + 0.006, y + 0.003, zr), F3(s * w - 0.006, y + 0.003, zr), 44, n: F3(0, 0, -1)) } }
    static func car(_ k: Int) -> MB {
        let m = MB(500 + k), W: Float = 0.0245
        switch k {
        case 0, 1, 2: // saloon, taxi, police
            let tag = Float(k == 0 ? 0 : k == 1 ? 1 : 2); loft(m, [(-0.057, W * 0.9, 0.008, 0.021), (-0.052, W, 0.006, 0.024), (-0.02, W, 0.006, 0.0255), (0.022, W, 0.006, 0.0245), (0.050, W * 0.97, 0.006, 0.020), (0.058, W * 0.86, 0.008, 0.016)], 40, tag: tag); loft(m, [(-0.041, W * 0.86, 0.024, 0.0245), (-0.026, W * 0.84, 0.024, 0.037), (0.006, W * 0.84, 0.024, 0.038), (0.025, W * 0.86, 0.024, 0.0245)], 41); m.quad(F3(-0.0185, 0.0384, -0.024), F3(0.0185, 0.0384, -0.024), F3(0.0185, 0.0392, 0.004), F3(-0.0185, 0.0392, 0.004), 40, n: F3(0, 1, 0), zw: F2(0, tag)); lights(m, 0.0165, 0.015, 0.0585, -0.0575); m.detail { wheels(m, W - 0.002, [-0.035, 0.036], 0.0098) }; if k == 1 { m.box(0, -0.008, 0.010, 0.004, 0.038, 0.045, 12) }; if k == 2 { m.box(-0.008, -0.008, 0.008, 0.004, 0.038, 0.043, 46); m.box(0.008, -0.008, 0.008, 0.004, 0.038, 0.043, 46) }
        case 3: loft(m, [(-0.052, W, 0.010, 0.034), (-0.03, W * 1.03, 0.009, 0.034), (0.02, W * 1.03, 0.009, 0.033), (0.05, W, 0.009, 0.027), (0.055, W * 0.9, 0.010, 0.024)], 40); loft(m, [(-0.050, W * 0.92, 0.034, 0.047), (0.005, W * 0.92, 0.034, 0.049), (0.024, W * 0.94, 0.032, 0.033)], 41); m.quad(F3(-0.02, 0.0495, -0.05), F3(0.02, 0.0495, -0.05), F3(0.02, 0.0495, 0.005), F3(-0.02, 0.0495, 0.005), 40, n: F3(0, 1, 0)); lights(m, 0.018, 0.022, 0.0555, -0.0525); m.detail { wheels(m, W, [-0.033, 0.034], 0.012) }       // SUV
        case 4: loft(m, [(-0.055, W * 0.95, 0.005, 0.020), (-0.03, W * 1.05, 0.004, 0.022), (0.0, W * 0.97, 0.004, 0.018), (0.035, W * 1.02, 0.004, 0.016), (0.060, W * 0.7, 0.005, 0.009)], 40); loft(m, [(-0.036, W * 0.7, 0.021, 0.0215), (-0.014, W * 0.72, 0.020, 0.030), (0.004, W * 0.72, 0.018, 0.029), (0.026, W * 0.8, 0.016, 0.017)], 41); m.box(0, -0.052, W * 0.9, 0.004, 0.027, 0.028, 3, floor: true); lights(m, 0.018, 0.0125, 0.054, -0.0555); m.detail { wheels(m, W, [-0.034, 0.036], 0.0098) }       // sports car
        case 5: loft(m, [(-0.095, W * 1.12, 0.008, 0.070), (0.092, W * 1.12, 0.008, 0.070), (0.096, W * 1.06, 0.010, 0.066)], 40, tag: 3); m.box(0, -0.001, W * 1.135, 0.090, 0.028, 0.040, 48, roof: 40); m.box(0, -0.001, W * 1.135, 0.090, 0.050, 0.063, 48, roof: 40); m.quad(F3(-0.024, 0.026, 0.0965), F3(0.024, 0.026, 0.0965), F3(0.024, 0.042, 0.0965), F3(-0.024, 0.042, 0.0965), 41, n: F3(0, 0, 1)); for s in [-1, 1] as [Float] { m.sign(F3(s * W * 1.14, 0.0455, -0.02), F3(s, 0, 0), 0.05, 0.0042, kind: 2) }; lights(m, 0.02, 0.014, 0.0968, -0.0955); m.detail { wheels(m, W * 1.08, [-0.055, 0.06], 0.012) }       // double-decker
        case 6: loft(m, [(0.045, W, 0.010, 0.045), (0.066, W, 0.010, 0.044), (0.078, W * 0.95, 0.010, 0.026)], 40); m.quad(F3(-0.021, 0.028, 0.0775), F3(0.021, 0.028, 0.0775), F3(0.021, 0.042, 0.068), F3(-0.021, 0.042, 0.068), 41, n: simd_normalize(F3(0, 0.5, 1))); m.box(0, -0.024, W * 1.1, 0.064, 0.012, 0.064, 22); for s in [-1, 1] as [Float] { m.sign(F3(s * W * 1.1, 0.039, -0.024), F3(s, 0, 0), 0.046, 0.023, kind: 0) }; lights(m, 0.018, 0.016, 0.0785, -0.0885); m.detail { wheels(m, W, [-0.06, -0.035, 0.058], 0.012) }       // truck with an advert on the side
        case 7: m.detail { wheels(m, 0.001, [-0.018, 0.018], 0.0095) }; m.box(0, 0, 0.004, 0.018, 0.012, 0.022, 40); m.box(0, -0.004, 0.005, 0.006, 0.022, 0.038, 32); m.lathe(0, 0.002, [(0.036, 0.002), (0.040, 0.006), (0.046, 0.005), (0.049, 0.001)], 40, sides: 7); m.box(0, 0.012, 0.012, 0.001, 0.026, 0.028, 3); lights(m, 0.002, 0.022, 0.020, -0.0225)       // scooter
        case 8: loft(m, [(-0.058, W, 0.008, 0.050), (0.030, W, 0.008, 0.052), (0.046, W * 0.97, 0.008, 0.030), (0.058, W * 0.9, 0.009, 0.024)], 40, tag: 2); m.quad(F3(-0.02, 0.032, 0.0455), F3(0.02, 0.032, 0.0455), F3(0.02, 0.049, 0.0325), F3(-0.02, 0.049, 0.0325), 41, n: simd_normalize(F3(0, 0.6, 1))); for s in [-1, 1] as [Float] { m.sign(F3(s * W * 1.0, 0.033, -0.018), F3(s, 0, 0), 0.032, 0.012, kind: 0) }; lights(m, 0.018, 0.018, 0.0585, -0.0585); m.detail { wheels(m, W, [-0.036, 0.037], 0.011) }       // van
        case 9: // rail car
            loft(m, [(-0.20, 0.036, 0.012, 0.074), (-0.19, 0.038, 0.010, 0.078), (0.19, 0.038, 0.010, 0.078), (0.20, 0.036, 0.012, 0.074)], 47); m.box(0, 0, 0.0392, 0.175, 0.040, 0.062, 48, roof: 47); m.box(0, 0, 0.0394, 0.19, 0.028, 0.031, 6); lights(m, 0.024, 0.03, 0.2005, -0.2005)
        case 10: // flying car
            loft(m, [(-0.085, 0.020, 0.012, 0.022), (-0.06, 0.040, 0.004, 0.030), (-0.01, 0.036, 0.0, 0.026), (0.05, 0.028, 0.002, 0.018), (0.09, 0.012, 0.006, 0.012)], 40); loft(m, [(-0.035, 0.022, 0.026, 0.029), (-0.005, 0.022, 0.024, 0.042), (0.045, 0.018, 0.018, 0.020)], 41); for s in [-1, 1] as [Float] { m.lathe(s * 0.045, -0.055, [(0.002, 0.016), (0.022, 0.020), (0.026, 0.014)], 3, sides: 10); m.lathe(s * 0.045, -0.055, [(0.001, 0.015), (0.002, 0.001)], 6, sides: 10); m.lathe(s * 0.034, 0.045, [(0.0, 0.010), (0.014, 0.012)], 3, sides: 8, cap: 3); m.lathe(s * 0.034, 0.045, [(-0.001, 0.009), (0.0, 0.001)], 6, sides: 8) }; lights(m, 0.010, 0.010, 0.0905, -0.0855); m.box(0, -0.0855, 0.030, 0.001, 0.016, 0.019, 44)
        case 11: // parcel drone
            m.box(0, 0, 0.012, 0.012, 0.020, 0.030, 3, floor: true); m.box(0, 0, 0.014, 0.011, 0.0, 0.018, 10, floor: true); for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { m.beam(F3(0, 0.027, 0), F3(a * 0.032, 0.029, b * 0.032), 0.002, 3); m.spin = 62; m.pivot = F3(a * 0.032, 0, b * 0.032); m.box(a * 0.032, b * 0.032, 0.019, 0.002, 0.034, 0.035, 47); m.spin = 0; m.box(a * 0.032, b * 0.032, 0.003, 0.003, 0.028, 0.032, b > 0 ? 43 : 9) }
        case 13: // fire engine
            loft(m, [(0.050, W * 1.1, 0.010, 0.052), (0.084, W * 1.1, 0.010, 0.050), (0.090, W * 1.02, 0.010, 0.030)], 28); m.box(0, -0.022, W * 1.1, 0.070, 0.012, 0.048, 28); m.box(0, -0.022, W * 1.12, 0.066, 0.024, 0.030, 22); m.quad(F3(-0.023, 0.031, 0.0905), F3(0.023, 0.031, 0.0905), F3(0.023, 0.048, 0.0855), F3(-0.023, 0.048, 0.0855), 41, n: F3(0, 0.2, 1)); for s in [-1, 1] as [Float] { m.beam(F3(s * 0.010, 0.056, -0.09), F3(s * 0.010, 0.060, 0.075), 0.0018, 47) }; m.detail { for i in 0..<14 { let z = -0.085 + Float(i) * 0.0118; m.beam(F3(-0.010, 0.057, z), F3(0.010, 0.057, z), 0.0010, 47) } }; m.box(-0.012, 0.066, 0.009, 0.004, 0.052, 0.058, 46); m.box(0.012, 0.066, 0.009, 0.004, 0.052, 0.058, 46); lights(m, 0.019, 0.018, 0.0908, -0.0925); m.detail { wheels(m, W * 1.08, [-0.060, 0.064], 0.0125) }
        case 14: // ambulance
            loft(m, [(-0.060, W * 1.05, 0.008, 0.056), (0.022, W * 1.05, 0.008, 0.056), (0.030, W, 0.008, 0.044), (0.048, W * 0.97, 0.008, 0.028), (0.060, W * 0.9, 0.009, 0.022)], 22); m.box(0, -0.018, W * 1.06, 0.041, 0.024, 0.030, 15); m.quad(F3(-0.02, 0.029, 0.0472), F3(0.02, 0.029, 0.0472), F3(0.02, 0.043, 0.0312), F3(-0.02, 0.043, 0.0312), 41, n: simd_normalize(F3(0, 0.6, 1))); m.box(-0.011, 0.012, 0.009, 0.004, 0.056, 0.061, 46); m.box(0.011, 0.012, 0.009, 0.004, 0.056, 0.061, 46); lights(m, 0.018, 0.017, 0.0605, -0.0605); m.detail { wheels(m, W, [-0.038, 0.040], 0.011) }
        case 15: // tram, in two halves
            for z in [-0.075, 0.075] as [Float] { loft(m, [(z - 0.070, W * 1.0, 0.007, 0.062), (z - 0.060, W * 1.15, 0.006, 0.066), (z + 0.060, W * 1.15, 0.006, 0.066), (z + 0.070, W * 1.0, 0.007, 0.062)], 40, tag: 3); m.box(0, z, W * 1.17, 0.056, 0.030, 0.050, 48, roof: 40); m.box(0, z, W * 1.18, 0.058, 0.022, 0.024, 6) }; m.box(0, 0, W * 0.9, 0.008, 0.012, 0.058, 3); m.beam(F3(0, 0.066, 0.05), F3(0, 0.092, 0.03), 0.0014, 3); m.beam(F3(-0.018, 0.092, 0.03), F3(0.018, 0.092, 0.03), 0.0012, 3); lights(m, 0.018, 0.016, 0.1455, -0.1455)
        case 16: // ice cream van
            loft(m, [(-0.050, W, 0.008, 0.054), (0.020, W, 0.008, 0.054), (0.038, W * 0.97, 0.008, 0.030), (0.050, W * 0.9, 0.009, 0.024)], 26); m.quad(F3(-0.02, 0.031, 0.0375), F3(0.02, 0.031, 0.0375), F3(0.02, 0.050, 0.0225), F3(-0.02, 0.050, 0.0225), 41, n: simd_normalize(F3(0, 0.6, 1))); for s in [-1, 1] as [Float] { m.quad(F3(s * 0.0256, 0.028, -0.035), F3(s * 0.0256, 0.028, 0.005), F3(s * 0.0256, 0.045, 0.005), F3(s * 0.0256, 0.045, -0.035), 12, n: F3(s, 0, 0)); m.quad(F3(s * 0.0256, 0.047, -0.038), F3(s * 0.0256, 0.047, 0.008), F3(s * 0.040, 0.041, 0.008), F3(s * 0.040, 0.041, -0.038), 19, uv: [F2(0, 0), F2(1, 0), F2(1, 1), F2(0, 1)]) }; m.lathe(0, 0.010, [(0.054, 0.002), (0.078, 0.010)], 10, sides: 10); m.lathe(0, 0.010, [(0.078, 0.011), (0.084, 0.013), (0.091, 0.010), (0.097, 0.006), (0.102, 0.001)], 22, sides: 12); lights(m, 0.017, 0.017, 0.0505, -0.0505); m.detail { wheels(m, W * 0.96, [-0.030, 0.032], 0.011) }
        case 17: // gondola
            for i in 0..<14 { let u = Float(i) / 14 * 2 - 1, v = Float(i + 1) / 14 * 2 - 1; func Q(_ t: Float, _ s: Float) -> F3 { F3(s * 0.017 * sqrt(max(0, 1 - t * t)), 0.010 + 0.022 * pow(abs(t), 4), t * 0.085) }; for s in [-1, 1] as [Float] { m.quad(Q(u, s), Q(v, s), Q(v, s) * F3(0.45, 1, 1) - F3(0, 0.014, 0), Q(u, s) * F3(0.45, 1, 1) - F3(0, 0.014, 0), 3, n: F3(s, 0.3, 0)) }; m.quad(Q(u, -1) - F3(0, 0.004, 0), Q(u, 1) - F3(0, 0.004, 0), Q(v, 1) - F3(0, 0.004, 0), Q(v, -1) - F3(0, 0.004, 0), 27, n: F3(0, 1, 0)) }; m.beam(F3(0, 0.030, 0.085), F3(0, 0.050, 0.090), 0.002, 47); m.box(0, -0.01, 0.010, 0.012, 0.006, 0.016, 28); m.lathe(0, -0.060, [(0.008, 0.005), (0.026, 0.005), (0.042, 0.007), (0.046, 0.003), (0.050, 0.0045), (0.056, 0.0045)], 33, sides: 8); m.lathe(0, -0.060, [(0.0555, 0.009), (0.057, 0.009), (0.060, 0.004)], 10, sides: 10); m.beam(F3(0.010, 0.050, -0.055), F3(0.030, -0.01, -0.085), 0.0012, 27); m.lathe(0, 0.060, [(0.030, 0.002), (0.034, 0.005), (0.040, 0.005), (0.044, 0.002)], 12, sides: 8)
        case 18: // water taxi
            loft(m, [(-0.065, W * 0.95, -0.004, 0.016), (0.0, W, -0.004, 0.017), (0.045, W * 0.85, -0.002, 0.020), (0.080, W * 0.12, 0.012, 0.024)], 27); loft(m, [(-0.045, W * 0.75, 0.016, 0.032), (0.010, W * 0.75, 0.016, 0.033), (0.026, W * 0.7, 0.016, 0.018)], 41); m.box(0, -0.018, W * 0.80, 0.030, 0.032, 0.034, 25); lights(m, 0.008, 0.020, 0.074, -0.0655); m.lathe(0, 0.0, [(0.034, 0.003), (0.040, 0.003)], 12, sides: 6)
        case 19: // canal bus
            loft(m, [(-0.105, W * 1.0, -0.004, 0.018), (-0.09, W * 1.25, -0.004, 0.018), (0.07, W * 1.25, -0.004, 0.018), (0.110, W * 0.4, 0.0, 0.022)], 22); m.box(0, -0.018, W * 1.12, 0.075, 0.018, 0.044, 48, roof: 24); m.box(0, -0.018, W * 1.18, 0.079, 0.044, 0.047, 24, floor: true); for s in [-1, 1] as [Float] { m.sign(F3(s * W * 1.19, 0.0525, -0.02), F3(s, 0, 0), 0.045, 0.0045, kind: 2) }; m.box(0, -0.02, 0.004, 0.05, 0.047, 0.058, 3); lights(m, 0.012, 0.022, 0.098, -0.106)
        case 20...23: // parade balloons, with their ropes; the street is at 0
            let t = MB(1), skin = Float([23, 25, 24, 26][k - 20]); func ball(_ c: F3, _ r: F3, _ mt: Float, _ n: Int = 20) { let b = MB(1); var pr: [(Float, Float)] = []; for j in 0...12 { let u = Float(j) / 12 * .pi; pr.append((-cos(u), max(sin(u), 0.002))) }; b.lathe(0, 0, pr, mt, sides: n); for v in b.far { t.add(F3(v.p.x, v.p.y, v.p.z) * r + c, simd_normalize(F3(v.n.x, v.n.y, v.n.z) / r), mt, F4(v.u.x, v.u.y, 0, -1)) } }
            func eye(_ c: F3, _ r: Float) { ball(c, F3(r, r, r * 0.6), 22, 14); ball(c + F3(0, 0, r * 0.45), F3(r * 0.55, r * 0.55, r * 0.4), 3, 12) }
            switch k { case 20: // cat
                ball(F3(0, 0.50, -0.05), F3(0.15, 0.13, 0.24), skin); ball(F3(0, 0.62, 0.20), F3(0.125, 0.115, 0.11), skin); for s in [-1, 1] as [Float] { t.lathe(s * 0.075, 0.18, [(0.69, 0.045), (0.80, 0.003)], skin, sides: 10); eye(F3(s * 0.048, 0.645, 0.295), 0.026); for z in [-0.18, 0.08] as [Float] { ball(F3(s * 0.085, 0.37, z), F3(0.042, 0.085, 0.045), skin, 12) } }; ball(F3(0, 0.605, 0.31), F3(0.018, 0.013, 0.012), 26, 10); for i in 0..<9 { let u = Float(i) / 8; ball(F3(0.05 * sin(u * 4), 0.55 + u * 0.26, -0.28 - 0.10 * sin(u * 2.6)), F3(0.036, 0.036, 0.036), i % 2 == 0 ? skin : 22, 10) }; for i in 0..<4 { ball(F3(0, 0.515, -0.20 + Float(i) * 0.09), F3(0.143, 0.125, 0.012), 22) }
            case 21: // duck
                ball(F3(0, 0.46, -0.04), F3(0.18, 0.14, 0.25), skin); ball(F3(0, 0.66, 0.14), F3(0.12, 0.12, 0.12), skin); ball(F3(0, 0.635, 0.27), F3(0.062, 0.022, 0.060), 23); ball(F3(0, 0.55, -0.28), F3(0.07, 0.05, 0.09), skin); for s in [-1, 1] as [Float] { eye(F3(s * 0.055, 0.70, 0.235), 0.022); ball(F3(s * 0.165, 0.49, -0.06), F3(0.03, 0.075, 0.14), skin) }
            case 22: // whale
                ball(F3(0, 0.52, 0.02), F3(0.19, 0.16, 0.36), skin); ball(F3(0, 0.46, 0.06), F3(0.165, 0.12, 0.31), 22); for s in [-1, 1] as [Float] { eye(F3(s * 0.155, 0.53, 0.20), 0.022); ball(F3(s * 0.22, 0.43, 0.04), F3(0.10, 0.018, 0.055), skin, 12); ball(F3(s * 0.10, 0.70, -0.44), F3(0.10, 0.022, 0.06), skin, 12) }; ball(F3(0, 0.62, -0.34), F3(0.045, 0.09, 0.13), skin, 12); for i in 0..<5 { let a = Float(i) - 2; ball(F3(a * 0.03, 0.74 + 0.05 * (2 - abs(a)), 0.10), F3(0.016, 0.03, 0.016), 22, 8) }
            default: // teddy bear
                ball(F3(0, 0.46, 0), F3(0.15, 0.16, 0.13), skin); ball(F3(0, 0.70, 0.02), F3(0.13, 0.12, 0.115), skin); ball(F3(0, 0.45, 0.06), F3(0.10, 0.11, 0.09), 22); ball(F3(0, 0.67, 0.115), F3(0.055, 0.042, 0.04), 22); ball(F3(0, 0.685, 0.152), F3(0.018, 0.013, 0.012), 3, 10); for s in [-1, 1] as [Float] { ball(F3(s * 0.10, 0.80, 0.0), F3(0.046, 0.046, 0.03), skin, 12); eye(F3(s * 0.048, 0.735, 0.115), 0.018); ball(F3(s * 0.18, 0.55, 0.03), F3(0.085, 0.045, 0.05), skin, 12); ball(F3(s * 0.085, 0.32, 0.07), F3(0.055, 0.055, 0.095), skin, 12) } }
            for v in t.far { m.add(F3(v.p.x, v.p.y, v.p.z), F3(v.n.x, v.n.y, v.n.z), v.p.w, v.u) }; for i in 0..<4 { for s in [-1, 1] as [Float] { let z = -0.24 + Float(i) * 0.15; m.beam(F3(s * 0.19, 0.032, z * 1.5), F3(s * 0.08, 0.42, z * 0.8), 0.0006, 22) } }
        default: // airship
            var pr: [(Float, Float)] = []; for i in 0...18 { let u = Float(i) / 18; pr.append((u * 2 - 1, 0.27 * pow(max(sin(u * .pi), 0), 0.62) * (1.06 - 0.2 * u))) }; let t = MB(1); t.lathe(0, 0, pr, 22, sides: 22); for v in t.far { m.add(F3(v.p.x, v.p.z, v.p.y), F3(v.n.x, v.n.z, v.n.y), 22) }; m.box(0, 0.1, 0.05, 0.16, -0.33, -0.25, 48, roof: 3, floor: true); for a in 0..<4 { let q = Float(a) * .pi / 2 + .pi / 4, d = F3(cos(q), sin(q), 0); m.beam(d * 0.10 + F3(0, 0, -0.86), d * 0.27 + F3(0, 0, -0.95), 0.05, 40) }; for s in [-1, 1] as [Float] { m.sign(F3(s * 0.283, 0, 0.04), F3(s, 0, 0), 0.44, 0.16, kind: 0) }; m.lathe(0, 0, [(-0.345, 0.012), (-0.33, 0.012)], 9, sides: 6)
        }
        return m
    }
    /// People. Bones: 0 body, 1 head, then left odd / right even: 2,3 thigh 4,5 shin 6,7 upper arm 8,9 forearm 10,11 foot, 12 cloth
    static func person(_ k: Int) -> (MB, MB) {
        func make(_ sd: Int, _ simple: Bool) -> MB {
            let m = MB(700 + k), child = k == 7, robot = k == 9, bulk: Float = [1, 1.12, 0.9, 1.05, 1, 1.15, 0.92, 1.05, 0.95, 1.1, 1.0, 1.1, 1.0, 1.08][k]
            func L(_ x: Float, _ z: Float, _ p: [(Float, Float)], _ mt: Float, _ b: Float, sx: Float = 1, sz: Float = 1, hold: Float = 0, dz: [Float]? = nil) { m.lathe(x, z, p, robot && mt != 41 ? (mt == 34 ? 3 : 47) : mt, sides: sd, sx: sx, sz: sz, bone: b, zw: F2(0, hold), dz: dz) }
            let top: Float = k == 10 ? 28 : k == 11 ? 29 : 32, leg: Float = k == 2 ? 30 : k == 10 ? 22 : 33
            for s in [-1, 1] as [Float] { let o: Float = s < 0 ? 1 : 0, x = s * 0.052, hold: Float = (k == 4 && s > 0) || (k == 6 && s < 0) ? 1 : 0
                L(x, 0, [(0.515, 0.040 * bulk), (0.42, 0.045 * bulk), (0.30, 0.034), (0.262, 0.031)], leg, 2 + o); L(x, 0, [(0.28, 0.031), (0.20, 0.032), (0.10, 0.022), (0.05, 0.020)], leg, 4 + o, dz: [0, -0.006, 0, 0]); L(x, 0.022, [(0.058, 0.012), (0.045, 0.030), (0.012, 0.036), (0.0, 0.034)], 34, 10 + o, sx: 0.68, sz: 1.45)
                L(s * 0.118, 0, [(0.825, 0.012), (0.80, 0.032 * bulk), (0.72, 0.028 * bulk), (0.63, 0.023)], top, 6 + o, hold: hold); L(s * 0.133, 0, [(0.645, 0.023), (0.55, 0.020), (0.49, 0.016)], k == 8 ? 30 : top, 8 + o, hold: hold); L(s * 0.133, 0.004, [(0.50, 0.011), (0.475, 0.019), (0.445, 0.014), (0.435, 0.004)], 30, 8 + o, sx: 0.7, hold: hold) }
            L(0, 0, [(0.475, 0.075), (0.51, 0.088 * bulk), (0.60, 0.078 * bulk), (0.70, 0.088 * bulk), (0.79, 0.100 * bulk), (0.83, 0.066), (0.85, 0.030)], top, 0, sx: 1.05, sz: 0.66); L(0, 0.004, [(0.83, 0.026), (0.875, 0.025)], 30, 1)
            L(0, 0.008, [(0.862, 0.012), (0.875, 0.036), (0.905, 0.050), (0.94, 0.054), (0.975, 0.046), (1.0, 0.014)], robot ? 47 : 30, 1, sx: 0.88, sz: 1.06); if robot { m.lathe(0, 0.018, [(0.905, 0.048), (0.945, 0.050)], 6, sides: sd, bone: 1, zw: F2(0, 0)) } else { L(0, -0.006, [(k == 2 || k == 6 ? 0.82 : 0.90, 0.034), (0.935, 0.058), (0.975, 0.054), (1.008, 0.028), (1.014, 0.003)], 31, 1, sx: 0.93, sz: 1.02) }
            switch k {
            case 1: L(0, 0, [(0.80, 0.098), (0.60, 0.104), (0.50, 0.112)], top, 0, sx: 1.06, sz: 0.74); L(0, 0, [(0.50, 0.112), (0.38, 0.118), (0.26, 0.130)], top, 12, sx: 1.0, sz: 0.80)
            case 2: L(0, 0, [(0.56, 0.082), (0.46, 0.105), (0.32, 0.135)], 33, 12, sx: 1.0, sz: 0.85)
            case 3: L(0, -0.085, [(0.56, 0.030), (0.58, 0.062), (0.74, 0.060), (0.79, 0.020)], 35, 0, sx: 1.05, sz: 0.66)
            case 4: m.lathe(0.10, 0.085, [(0.62, 0.004), (1.16, 0.004)], 3, sides: 4, bone: 0, zw: F2(0, 0)); m.lathe(0.10, 0.06, [(1.03, 0.262), (1.10, 0.205), (1.15, 0.110), (1.175, 0.004)], 36, sides: simple ? 6 : 8, flat: true, bone: 0, zw: F2(0, 0))
            case 5: L(0, 0.01, [(0.965, 0.092), (0.970, 0.092), (0.972, 0.058), (1.03, 0.052), (1.035, 0.004)], 34, 1); m.fine = false; let o = m.top; m.top = 8; let c = m.far.count; m.box(0.142, 0.0, 0.012, 0.055, 0.35, 0.43, 35); for i in c..<m.far.count { m.far[i].n.w = 8 }; m.top = o
            case 8: L(0, 0.02, [(0.955, 0.058), (0.985, 0.057), (1.012, 0.036), (1.018, 0.003)], 35, 1); L(0, 0.075, [(0.955, 0.032), (0.963, 0.030)], 35, 1)
            case 10: L(0, 0.0, [(0.955, 0.058), (0.970, 0.058), (1.13, 0.066), (1.14, 0.060)], 28, 1); L(0, 0.03, [(0.952, 0.064), (0.958, 0.064)], 3, 1); L(0, 0.05, [(1.12, 0.006), (1.21, 0.014), (1.23, 0.003)], 22, 1); m.lathe(0, 0.135, [(0.50, 0.105), (0.505, 0.112), (0.655, 0.112), (0.66, 0.105)], 28, sides: sd + 4, bone: 0, zw: F2(0, 0)); for y in [0.505, 0.645] as [Float] { m.lathe(0, 0.135, [(y, 0.116), (y + 0.012, 0.116)], 17, sides: sd + 4, bone: 0, zw: F2(0, 0)) }; m.lathe(0, 0.135, [(0.6605, 0.105), (0.661, 0.002)], 22, sides: sd + 4, bone: 0, zw: F2(0, 0))      // the band
            case 11: L(0, 0, [(0.955, 0.068), (0.965, 0.068), (0.970, 0.057), (1.01, 0.050), (1.035, 0.004)], 15, 1); L(0, 0, [(0.60, 0.092), (0.625, 0.092)], 22, 0, sx: 1.05, sz: 0.68); L(0, 0, [(0.70, 0.098), (0.725, 0.098)], 22, 0, sx: 1.05, sz: 0.68)      // the night shift
            case 12: L(0, 0.0, [(0.955, 0.084), (0.960, 0.084), (0.964, 0.055), (1.02, 0.050), (1.03, 0.004)], 10, 1); m.lathe(0.20, -0.10, [(0.05, 0.075), (0.36, 0.075)], 14, sides: 4, sz: 0.5, ex: 8, cap: 14, bone: 0, zw: F2(0, 0)); m.lathe(0.20, -0.10, [(0.36, 0.006), (0.48, 0.006)], 47, sides: 4, bone: 0, zw: F2(0, 0)); m.lathe(0.20, -0.10, [(0.0, 0.02), (0.05, 0.02)], 3, sides: 6, bone: 0, zw: F2(0, 0))      // just arrived
            case 13: for i in 0..<9 { let a = Float(i) * 0.698, r: Float = i == 8 ? 0 : 0.10, x = 0.14 + cos(a) * r, z = 0.06 + sin(a) * r, y: Float = 1.42 + (i % 2 == 0 ? 0.07 : 0) + (i == 8 ? 0.10 : 0); m.lathe(x, z, [(y - 0.075, 0.004), (y - 0.035, 0.045), (y + 0.01, 0.060), (y + 0.045, 0.045), (y + 0.065, 0.004)], [23, 24, 25, 26][i % 4], sides: simple ? 6 : 10, bone: 0, zw: F2(0, 0)); if !simple { let c = m.top; m.top = 0; m.beam(F3(0.14, 0.62, 0.07), F3(x, y - 0.07, z), 0.0014, 22); m.top = c } }      // balloons for sale
            default: break }
            if child { for i in m.far.indices { m.far[i].p.x *= 1.08 } }; return m
        }
        return (make(8, false), make(4, true))
    }
}

// MARK: - what the billboards say

func adAtlas(_ g: Gfx) -> MTLTexture {
    let W = 4096, H = 4096, cs = CGColorSpace(name: CGColorSpace.sRGB)!, c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: W, height: H)); c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1)
    func col(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
    func text(_ s: String, _ font: String, _ size: CGFloat, _ color: Int, _ r: CGRect, glow: Int? = nil, left: Bool = false, track: CGFloat = 0) {
        var f = CTFontCreateWithName(font as CFString, size, nil); func ln() -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): col(color), NSAttributedString.Key(kCTKernAttributeName as String): track])) }
        var l = ln(), b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds); let k = min(1, r.width / max(b.width, 1), r.height / max(b.height, 1)); if k < 1 { f = CTFontCreateWithName(font as CFString, size * k, nil); l = ln(); b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds) }
        c.saveGState(); c.translateBy(x: left ? r.minX - b.minX : r.midX - b.midX, y: r.midY + b.midY); c.scaleBy(x: 1, y: -1); if let q = glow { c.setShadow(offset: .zero, blur: size * 0.28, color: col(q)) }; c.textPosition = .zero; CTLineDraw(l, c); if glow != nil { c.textPosition = .zero; CTLineDraw(l, c) }; c.restoreGState()
    }
    let bold = "AvenirNext-Heavy", cond = "AvenirNextCondensed-Heavy", ser = "Didot-Bold", script = "SnellRoundhand-Black", plain = "AvenirNext-DemiBold", mono = "Menlo-Bold", slab = "Rockwell-Bold", chalk = "Futura-CondensedExtraBold"
    // name, line, background top, bottom, ink, font, picture
    let ads: [(String, String, Int, Int, Int, String, Int)] = [
        ("FOLD COLA", "best served at an angle", 0x7a0d12, 0xd8261c, 0xfff4e0, script, 1), ("CREASE & CO.", "tailoring for bent people", 0x10131c, 0x2c3344, 0xe9d9b0, ser, 0), ("UPSIDE DOWNTOWN", "apartments. mind the ceiling.", 0x0a3a66, 0x37a4d8, 0xffffff, bold, 2), ("NINETY°", "the right-angle coffee", 0x2a1408, 0x7a4320, 0xffe2b8, bold, 3),
        ("GRAVITY", "it's optional", 0x05060a, 0x1a1030, 0xf4f0ff, bold, 4), ("ORIGAMI AIR", "fly. fold. repeat.", 0x063a5c, 0x0fa3c8, 0xffffff, plain, 5), ("NOODLES 24H", "up, down, sideways", 0x5a0d06, 0xf07a18, 0xfff1c8, chalk, 6), ("MÖBIUS TRANSIT", "one side fits all", 0x0a0f2a, 0x2740b8, 0xffffff, bold, 7),
        ("ESCHER & SONS", "stairs, both ways", 0xe8e2d2, 0xb9b09a, 0x1c1a18, ser, 8), ("PAPERWEIGHT GYM", "hold it down", 0x111111, 0x3a3a3a, 0xffb020, cond, 0), ("LOOK UP", "that's us", 0xf5a400, 0xff6a00, 0x15100a, bold, 9), ("HELLO, NEIGHBOR", "wave to the people on the ceiling", 0x1d6fb8, 0x8fd0f2, 0xffffff, plain, 10),
        ("SLOPE", "winter sports. all year. main street.", 0x0b2f5e, 0xcfe8f7, 0xffffff, cond, 11), ("TOKYO DROOP", "ramen & karaoke", 0x1b0630, 0xc02a88, 0xffe9f6, chalk, 6), ("INSIDE OUT", "a play in no particular direction", 0x140a0a, 0x7d1a1a, 0xf6d8a0, ser, 12), ("LEVEL", "a perfectly ordinary bank", 0x0e3a4a, 0x1d6a80, 0xf0fbff, plain, 0),
        ("CLOUD NINE", "beds that stay put", 0x5b7fc0, 0xe4d2ee, 0x1b2447, script, 13), ("BENT SPOON", "ice cream", 0xf7b8c8, 0xfff0e0, 0x7a2340, script, 14), ("THE FOLD", "season 3  tonight  9/8 central", 0x020308, 0x0d2a40, 0xe8f6ff, cond, 4), ("PIVOT!", "furniture movers", 0xffcc00, 0xffe680, 0x1a1a1a, chalk, 2),
        ("TWIST", "yoga for buildings", 0x24123c, 0x8b5bd0, 0xfff0ff, plain, 15), ("CROSSWALK", "sneakers", 0xf2f2f2, 0xc8c8c8, 0x0d0d0d, bold, 7), ("LOST?", "so is everyone. MAPS+", 0x0c5a8a, 0x15a0d0, 0xffffff, bold, 9), ("HIGH TEA", "served on the 90th floor", 0x123a34, 0x2f7f70, 0xfaf0d0, ser, 3),
        ("SIDEWAYS", "the wine bar", 0x2a0614, 0x7c1740, 0xffe6ee, ser, 12), ("CATNAP", "nine lives of rest", 0x1c2340, 0x5264a8, 0xffe2a0, script, 16), ("EDGE", "phones without any", 0x000000, 0x202838, 0x7fd4ff, plain, 4), ("DON'T PANIC", "this is a normal street", 0x101820, 0x24506a, 0xffffff, cond, 0),
        ("PAPER MOON", "jazz, nightly", 0x0a0a24, 0x2c2a6a, 0xffd66a, script, 13), ("SQUARE MEAL", "diner", 0x0f6a78, 0xe8f4e8, 0x3a1406, slab, 6), ("WISH YOU WERE", "here, or over there, or up there", 0xf08a24, 0x5a2a80, 0xffffff, plain, 5), ("VOTE UP", "it's the new sideways", 0x12306a, 0xf5f0e6, 0xffffff, bold, 10),
        ("CORNERSTONE", "insurance against geometry", 0x0b2a3a, 0x3a7a90, 0xffffff, ser, 2), ("HOLD ON", "handrails for every wall", 0x201005, 0xd06010, 0xffffff, bold, 10), ("SPIRAL", "stairs that go home", 0x141c3a, 0x5068c8, 0xfff2d0, plain, 15), ("THE GREEN FERRY", "every 6 minutes when it floods", 0x04343c, 0x1e98a0, 0xf4fff8, slab, 5),
        ("PUDDLE", "umbrellas and boats", 0x0a3c78, 0x60b8f0, 0xffffff, script, 1), ("SNOWED IN", "cocoa by the bucket", 0x28446a, 0xe8f2fa, 0x10203a, script, 3), ("LAUNDRY 5000", "we fold it for you", 0xf4f4f0, 0x9cc8e8, 0x143050, chalk, 0), ("BALLOON DAY", "this morning. look up. duck.", 0xe04010, 0xffc030, 0xffffff, chalk, 13),
        ("TESSERACT", "eight rooms, one door", 0x08080c, 0x2a2a40, 0x9fd8ff, cond, 8), ("LONG LUNCH", "bistro on the vertical", 0x3a1420, 0xb04050, 0xfff0d8, ser, 12), ("UP & ATOM", "breakfast cereal", 0xffb000, 0xfff0a0, 0x6a1a08, chalk, 4), ("TURNKEY", "layers aligned while you wait", 0x1a1a1e, 0x565c68, 0xffc860, cond, 9),
        ("SOFT LANDING", "mattress outlet", 0x6070b0, 0xf0d8f0, 0x20204a, script, 13), ("KITE CLUB", "do talk about it", 0x1080b0, 0xb0e8f8, 0xffffff, bold, 5), ("GRANDMOTHER'S", "dumplings since before", 0x7a1810, 0xe88a30, 0xfff4d8, slab, 6), ("NIGHT BUS", "it knows the way", 0x060818, 0x283470, 0xffd860, plain, 16),
        ("SCALE MODEL", "homes from 2 cm", 0xe8e0d0, 0xa89878, 0x2a2018, ser, 2), ("VERTIGO", "rooftop swimming", 0x0060a0, 0x30d0e0, 0xffffff, cond, 15), ("OLD MAPS", "slightly wrong, very pretty", 0xd8c090, 0x8a6a3a, 0x2a1808, script, 9), ("LEFTOVERS", "tomorrow's dinner, today", 0x20382a, 0x80a860, 0xfffbe0, chalk, 6),
        ("PARALLEL", "parking, finally", 0x101010, 0x404a58, 0xffffff, bold, 7), ("HUM", "the quiet train", 0x123040, 0x58a0a8, 0xffffff, plain, 7), ("BIG BANG BAGELS", "everything on it", 0x1a0a30, 0xd06820, 0xfff0d0, chalk, 13), ("SCOOP", "ice cream, any season", 0xff9ab8, 0xfff6d8, 0x60203a, script, 14),
        ("ALTITUDE", "sneakers for walls", 0xf0f0f0, 0x90a8c0, 0x101418, cond, 11), ("MIDNIGHT OIL", "lamps and lamplight", 0x140c04, 0x6a4010, 0xffd890, ser, 3), ("NINTH LIFE", "cat dentist", 0x243048, 0x7888b0, 0xffffff, plain, 16), ("CANAL PLUS ONE", "bring a friend", 0x063040, 0x209090, 0xffffff, plain, 10),
        ("FLATLAND", "a film in two dimensions", 0x000000, 0x303030, 0xffffff, cond, 8), ("PENCIL IT IN", "architects, mostly sober", 0xf8d850, 0xf09020, 0x20180a, slab, 9), ("RECTO", "the front page", 0xf0ece0, 0xc8c0b0, 0x101010, ser, 0), ("ALMOST THERE", "airport express", 0x0a2050, 0x3088d0, 0xffffff, bold, 5)]
    for (i, a) in ads.enumerated() {
        let r = CGRect(x: i % 8 * 512, y: (i / 8 + (i > 31 ? 4 : 0)) * 256, width: 512, height: 256); c.saveGState(); c.clip(to: r); let gr = CGGradient(colorsSpace: cs, colors: [col(a.2), col(a.3)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(gr, start: CGPoint(x: r.minX, y: r.minY), end: CGPoint(x: r.maxX, y: r.maxY), options: []); c.translateBy(x: r.minX, y: r.minY); let ink = col(a.4), soft = col(a.4, 0.22); c.setFillColor(ink); c.setStrokeColor(ink); c.setLineWidth(7); c.setLineCap(.round); c.setLineJoin(.round)
        func poly(_ p: [(CGFloat, CGFloat)], _ k: CGColor) { c.setFillColor(k); c.beginPath(); c.move(to: CGPoint(x: p[0].0, y: p[0].1)); for q in p.dropFirst() { c.addLine(to: CGPoint(x: q.0, y: q.1)) }; c.closePath(); c.fillPath() }
        func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ k: CGColor) { c.setFillColor(k); c.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) }
        var tx: CGFloat = 24, tw: CGFloat = 464; let pic = a.6; if pic > 0 { tx = 196; tw = 298 }
        switch pic {
        case 1: poly([(70, 60), (130, 60), (118, 215), (82, 215)], ink); oval(100, 60, 30, 9, soft); poly([(76, 110), (124, 110), (121, 160), (79, 160)], col(a.2)); c.stroke(CGRect(x: 104, y: 22, width: 1, height: 40))
        case 2: for q in 0..<4 { let x = CGFloat(30 + q * 34), h = CGFloat([90, 140, 70, 120][q]); poly([(x, 0), (x + 28, 0), (x + 28, h), (x, h)], q % 2 == 0 ? ink : soft); for w in 0..<Int(h / 24) { poly([(x + 6, CGFloat(w) * 22 + 8), (x + 12, CGFloat(w) * 22 + 8), (x + 12, CGFloat(w) * 22 + 18), (x + 6, CGFloat(w) * 22 + 18)], col(a.2)) } }
        case 3: poly([(50, 110), (140, 110), (128, 200), (62, 200)], ink); c.strokeEllipse(in: CGRect(x: 130, y: 122, width: 34, height: 40)); for q in 0..<3 { let x = CGFloat(70 + q * 25); c.beginPath(); c.move(to: CGPoint(x: x, y: 95)); c.addCurve(to: CGPoint(x: x, y: 35), control1: CGPoint(x: x + 22, y: 75), control2: CGPoint(x: x - 22, y: 55)); c.strokePath() }
        case 4: oval(100, 128, 62, 62, ink); oval(124, 112, 58, 58, col(a.2)); for q in 0..<18 { oval(CGFloat((q * 97) % 190), CGFloat((q * 61) % 250), 2, 2, ink) }
        case 5: poly([(20, 140), (180, 60), (110, 200)], ink); poly([(180, 60), (110, 200), (92, 150)], soft); poly([(20, 140), (180, 60), (84, 146)], col(0xffffff, 0.85))
        case 6: poly([(30, 130), (170, 130), (140, 205), (60, 205)], ink); for q in 0..<5 { let x = CGFloat(52 + q * 22); c.beginPath(); c.move(to: CGPoint(x: x, y: 128)); c.addCurve(to: CGPoint(x: x + 6, y: 70), control1: CGPoint(x: x + 24, y: 108), control2: CGPoint(x: x - 20, y: 90)); c.strokePath() }; c.setLineWidth(6); c.beginPath(); c.move(to: CGPoint(x: 90, y: 125)); c.addLine(to: CGPoint(x: 165, y: 30)); c.move(to: CGPoint(x: 105, y: 125)); c.addLine(to: CGPoint(x: 182, y: 44)); c.strokePath()
        case 7: for q in 0..<5 { poly([(CGFloat(14 + q * 34), 50), (CGFloat(34 + q * 34), 50), (CGFloat(24 + q * 34), 206), (CGFloat(0 + q * 34), 206)], ink) }
        case 8: for q in 0..<6 { let d = CGFloat(q) * 26; poly([(20 + d, 210 - d), (170, 210 - d), (170, 236 - d), (20 + d, 236 - d)], q % 2 == 0 ? ink : col(a.4, 0.6)) }
        case 9: poly([(100, 30), (165, 120), (125, 120), (125, 220), (75, 220), (75, 120), (35, 120)], ink)
        case 10: poly([(70, 120), (130, 120), (124, 215), (76, 215)], ink); for q in 0..<4 { let x = CGFloat(72 + q * 19); c.setLineWidth(15); c.beginPath(); c.move(to: CGPoint(x: x, y: 120)); c.addLine(to: CGPoint(x: x - 8 + CGFloat(q) * 5, y: 52)); c.strokePath() }; c.beginPath(); c.move(to: CGPoint(x: 128, y: 160)); c.addLine(to: CGPoint(x: 165, y: 118)); c.strokePath()
        case 11: poly([(0, 220), (90, 60), (190, 220)], ink); poly([(90, 60), (120, 112), (92, 100), (66, 112)], col(a.2)); poly([(60, 220), (140, 110), (200, 220)], soft)
        case 12: poly([(60, 40), (140, 40), (108, 130), (92, 130)], ink); c.setLineWidth(8); c.beginPath(); c.move(to: CGPoint(x: 100, y: 125)); c.addLine(to: CGPoint(x: 100, y: 205)); c.move(to: CGPoint(x: 66, y: 208)); c.addLine(to: CGPoint(x: 134, y: 208)); c.strokePath()
        case 13: oval(100, 120, 66, 66, ink); oval(76, 104, 58, 60, col(a.2)); for q in 0..<4 { oval(CGFloat(50 + q * 34), 210, 30, 20, soft) }
        case 14: poly([(68, 128), (132, 128), (100, 226)], col(0xc98a4a)); oval(82, 108, 30, 28, ink); oval(120, 108, 30, 28, col(0xffffff)); oval(100, 74, 30, 28, col(0xd86a90))
        case 15: c.setLineWidth(12); for q in 0..<7 { let y = CGFloat(40 + q * 28), w = CGFloat(64 - abs(q - 3) * 6); c.beginPath(); c.move(to: CGPoint(x: 100 - w * cos(CGFloat(q) * 0.5), y: y)); c.addLine(to: CGPoint(x: 100 + w * cos(CGFloat(q) * 0.5), y: y)); c.strokePath() }
        case 16: oval(100, 160, 64, 42, ink); oval(150, 126, 32, 28, ink); poly([(126, 112), (130, 76), (150, 100)], ink); poly([(152, 100), (174, 78), (176, 116)], ink); c.setLineWidth(12); c.beginPath(); c.move(to: CGPoint(x: 42, y: 170)); c.addCurve(to: CGPoint(x: 40, y: 80), control1: CGPoint(x: 0, y: 150), control2: CGPoint(x: 10, y: 90)); c.strokePath()
        default: c.setStrokeColor(soft); c.setLineWidth(4); c.stroke(CGRect(x: 14, y: 14, width: 484, height: 228)) }
        text(a.0, a.5, 92, a.4, CGRect(x: tx, y: 50, width: tw, height: 96), left: pic > 0); text(a.1, plain, 30, a.4, CGRect(x: tx, y: 168, width: tw, height: 34), left: pic > 0); c.restoreGState()
    }
    let blades = ["HOTEL", "RAMEN", "ラーメン", "KARAOKE", "居酒屋", "CINEMA", "JAZZ", "FOLD", "ARCADE", "노래방", "BAKERY", "MOTEL", "餃子", "PHO", "TEA", "折り紙", "CURRY", "BOOKS", "薬", "PIZZA", "カラオケ", "RECORDS", "치킨", "OPEN", "TAILOR", "SUSHI", "茶館", "GYM", "DELI", "ROOMS", "喫茶", "PARK"], inks = [0x5fd0ff, 0xff9a3c, 0xff6ad0, 0xffffff, 0xffe08a, 0xa98bff]
    for (i, s) in blades.enumerated() { let x = CGFloat(i * 128), ch = Array(s), k = inks[i % 6], inv = i % 4 == 3; c.setFillColor(inv ? col(k) : col(0x0a0c14)); c.fill(CGRect(x: x, y: 1024, width: 128, height: 512)); c.setStrokeColor(inv ? col(0x101010) : col(k)); c.setLineWidth(6); c.stroke(CGRect(x: x + 8, y: 1032, width: 112, height: 496)); let h = 470 / CGFloat(ch.count); for (j, q) in ch.enumerated() { text(String(q), s.unicodeScalars.first!.value > 255 ? "HiraginoSans-W7" : bold, min(104, h * 1.12), inv ? 0x101010 : k, CGRect(x: x + 18, y: 1045 + CGFloat(j) * h, width: 92, height: h - 12), glow: inv ? nil : k) } }
    let shops = ["Bend & Mend Repairs", "THE CORNER CORNER", "Paper Crane Books", "Flat White Coffee", "Spin Cycle Laundry", "Topsy Turvy Toys", "Pho Sideways", "Right Angle Hardware", "Slice of Slope Pizza", "Lucky Fold Dumplings", "City Florist", "Night Owl Records", "Upside Pharmacy", "Crease Lightning Dry Cleaning", "Hinge & Bracket", "Tilt Pinball", "Grandma's Bakery", "Umbrella Umbrella", "Elevator Museum", "Second Floor Shoes", "El Techo Tacos", "Noodle Theory", "Golden Kebab", "Left Turn Bikes", "Tiny Planet Travel", "Curl Up Hair Salon", "Bao Down", "Optics & Illusions", "Ceiling Fan Club", "Mirror Mirror", "Steep Tea House", "Corner Deli 24h"]
    for (i, s) in shops.enumerated() { let r = CGRect(x: i % 8 * 512, y: 1536 + i / 8 * 64, width: 512, height: 64), k = inks[(i * 5 + 1) % 6], inv = i % 3 == 0; c.setFillColor(inv ? col(k) : col([0x1a0f0a, 0x0c1424, 0x14100c, 0x101a18][i % 4])); c.fill(r); text(s, [bold, slab, script, plain, chalk][i % 5], 44, inv ? 0x14100c : k, r.insetBy(dx: 16, dy: 10), glow: inv ? nil : k) }
    let tick = ["FOLDING TODAY: 5TH AVENUE UP 90°   ▲   COMMUTERS ON THE CEILING REPORT LIGHT TRAFFIC   ■   WEATHER: RAIN, FROM SEVERAL DIRECTIONS   ▲   ", "PAPER +2.1 ▲   HINGES +4.4 ▲   LADDERS -3.0 ▼   UMBRELLAS +7.7 ▲   LEVEL GROUND -9.9 ▼   ELEVATORS UNCH ■   COFFEE +1.2 ▲   ", "MAYOR: CITY WILL LIE FLAT AGAIN BY MORNING   ■   LOST: ONE CAT, LAST SEEN WALKING UP THE STREET, STRAIGHT UP   ■   TONIGHT: TWO MOONS, SAME MOON   ■   "]
    for (i, s) in tick.enumerated() { text(s, mono, 40, [0xffb040, 0x7fd4ff, 0xffffff][i], CGRect(x: 0, y: 1792 + CGFloat(i) * 64 + 8, width: 4090, height: 48), left: true) }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: W, height: H, mipmapped: true); d.mipmapLevelCount = 6; d.usage = .shaderRead; d.storageMode = g.device.hasUnifiedMemory ? .shared : .managed
    let t = g.device.makeTexture(descriptor: d)!; t.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: W * 4)
    let b = g.queue.makeCommandBuffer()!, e = b.makeBlitCommandEncoder()!; e.generateMipmaps(for: t); e.endEncoding(); b.commit(); return t
}

// MARK: - the scene

final class CityScene: Scene {
    static let NX = 80, NZ = 190, act: Float = 20, CYC: Float = 24
    let g: Gfx
    private let obj, objS, ped, ground, cars, glow, holo, koiP, crane, rain, beam, sky, wet, snow, roomP: MTLRenderPipelineState, shp: MTLRenderPipelineState
    private let ds: MTLDepthStencilState, dsOff: MTLDepthStencilState, dsRead: MTLDepthStencilState, dsSh: MTLDepthStencilState
    private var ms: MTLTexture!, dp: MTLTexture!, mid: MTLTexture!, size = (0, 0), f = FrameU(), z: Float = 0
    private let shadow: MTLTexture, ads: MTLTexture
    private var cur: [Float] = []
    var look = Look(exposure: 1.0, bloom: 0.20, saturation: 1.14, vignette: 0.45, aberration: 0.0016, grain: 0.012)
    var maxPixels: Int { g.weak ? 1_300_000 : 4_200_000 }

    // meshes: one buffer each, far part first
    private struct Mesh { var buf: MTLBuffer, far: Int, all: Int, H: Float, cls: Int }
    private var bld: [Mesh] = [], big: [Mesh] = [], street: [Mesh] = [], veh: [Mesh] = [], who: [Mesh] = [], whoFar: [Mesh] = [], slab: Mesh!, pit: Mesh!, rail: Mesh!, koi: Mesh!, bird: Mesh!, room: Mesh!
    private var byClass: [[Int]] = [[], [], []]
    private struct Batch { var mesh: Mesh, near: [CIn] = [], far: [CIn] = [], sh: [CIn] = [] }
    private var B: [Batch] = []; private var oB = 0, oS = 0, oV = 0, oX = 0
    private var P1: [[CIn]] = [], P2: [[CIn]] = [], glows: [CIn] = [], birds: [CIn] = [], kois: [CIn] = [], giants: [CIn] = []
    private var ring: [MTLBuffer] = [], slot = 0
    private let sem = DispatchSemaphore(value: 3)
    private var rows: [Int: [(Int, Float)]] = [:]

    init(_ g: Gfx) throws {
        self.g = g
        func R(_ v: String, _ f: String, _ b: Gfx.Blend = .none) throws -> MTLRenderPipelineState { try g.render(v, f, depth: true, samples: 4, blend: b) }
        obj = try R("obj_vs", "obj_fs"); objS = obj; ped = try R("ped_vs", "obj_fs"); ground = try R("gnd_vs", "gnd_fs"); cars = try R("car_vs", "car_fs", .add); glow = try R("glow_vs", "car_fs", .add); holo = try R("ped_vs", "holo_fs", .add); koiP = try R("koi_vs", "holo_fs", .add)
        crane = try R("crane_vs", "obj_fs"); rain = try R("rain_vs", "car_fs", .add); snow = try R("snow_vs", "car_fs", .add); roomP = try R("room_vs", "room_fs"); beam = try R("beam_vs", "car_fs", .add); sky = try R("fsq_vs", "csky_fs"); wet = try g.render("fsq_vs", "wet_fs")
        let sd = MTLRenderPipelineDescriptor(); sd.vertexFunction = try g.function("shadow_vs"); sd.depthAttachmentPixelFormat = .depth32Float; shp = try g.device.makeRenderPipelineState(descriptor: sd)
        func d(_ c: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let x = MTLDepthStencilDescriptor(); x.depthCompareFunction = c; x.isDepthWriteEnabled = w; return g.device.makeDepthStencilState(descriptor: x)! }
        ds = d(.greater, true); dsOff = d(.always, false); dsRead = d(.greater, false); dsSh = d(.less, true)
        let sz = g.weak ? 1536 : 3072, td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: sz, height: sz, mipmapped: false); td.usage = [.renderTarget, .shaderRead]; td.storageMode = .private; shadow = g.device.makeTexture(descriptor: td)!
        ads = adAtlas(g)
        func up(_ m: MB, _ cls: Int = 0) -> Mesh { let v = m.far + m.near; return Mesh(buf: g.device.makeBuffer(bytes: v, length: max(48, v.count * MemoryLayout<CVt>.stride), options: .storageModeShared)!, far: m.far.count, all: v.count, H: m.H, cls: cls) }
        for k in 0..<96 { let (m, c) = CityKit.small(k); byClass[c].append(bld.count); bld.append(up(m, c)) }
        for k in 0..<18 { big.append(up(CityKit.big(k))) }
        for a in 0..<3 { for k in 0..<4 { street.append(up(CityKit.street(a, k))) } }
        for k in 0..<24 { veh.append(up(CityKit.car(k))) }
        for k in 0..<14 { let (a, b) = CityKit.person(k); who.append(up(a)); whoFar.append(up(b)) }
        let s = MB(1); s.box(0, 0, 2, 3, -0.55, -0.002, 20, floor: true); for i in 0..<14 { s.lathe(s.r(-1.8, 1.8), s.r(-2.8, 2.8), [(-0.55 - s.r(0.1, 0.8), 0.01), (-0.55, s.r(0.1, 0.35))], 20, sides: 7); if i < 6 { let x = s.r(-1.8, 1.8); s.beam(F3(x, -0.6, -2.9), F3(x, -0.6, 2.9), 0.03, i % 2 == 0 ? 47 : 14) } }; slab = up(s)
        let p = MB(2); for (n, a, d) in [(F3(1, 0, 0), 3, 2), (F3(-1, 0, 0), 3, 2), (F3(0, 0, 1), 2, 3), (F3(0, 0, -1), 2, 3)] as [(F3, Float, Float)] { p.wall(n * d, -n, a, -2.5, 0, 21) }; p.quad(F3(-2, -2.5, -3), F3(2, -2.5, -3), F3(2, -2.5, 3), F3(-2, -2.5, 3), 21, n: F3(0, 1, 0)); pit = up(p)
        let r = MB(3); for x in [-0.12, 0.12] as [Float] { r.box(x, 0, 0.05, 0.5, 0.335, 0.35, 3, floor: true); for q in [-0.02, 0.02] as [Float] { r.box(x + q, 0, 0.004, 0.5, 0.35, 0.355, 47) } }; r.box(-0.185, 0, 0.004, 0.5, 0.33, 0.37, 14); r.box(0.185, 0, 0.004, 0.5, 0.33, 0.37, 14); r.box(0, 0, 0.012, 0.012, 0, 0.32, 14); r.box(0, 0, 0.17, 0.014, 0.315, 0.335, 14, floor: true); r.detail { for i in 0..<5 { let z = -0.4 + Float(i) * 0.2; r.beam(F3(-0.18, 0.335, z), F3(0.18, 0.32, z + 0.1), 0.004, 14) } }; rail = up(r)
        let k = MB(4); var pr: [(Float, Float)] = []; for i in 0...20 { let u = Float(i) / 20; pr.append((u * 2 - 1, 0.24 * pow(max(sin(pow(u, 0.7) * .pi), 0), 0.8))) }; let t = MB(5); t.lathe(0, 0, pr, 0, sides: 16); for v in t.far { k.add(F3(v.p.x * 0.8, v.p.z, v.p.y), F3(v.n.x, v.n.z, v.n.y), 0) }; for q in [-1, 1] as [Float] { k.quad(F3(0, 0, -0.9), F3(0.01, 0.30 * q, -1.45), F3(0, 0.05 * q, -1.2), F3(0, 0, -0.95), 0, n: F3(1, 0, 0)); k.quad(F3(q * 0.18, -0.05, 0.4), F3(q * 0.52, -0.16, 0.05), F3(q * 0.42, -0.14, -0.08), F3(q * 0.18, -0.06, 0.2), 0, n: F3(0, 1, 0)) }; k.quad(F3(0, 0.2, 0.35), F3(0, 0.42, 0.0), F3(0, 0.30, -0.3), F3(0, 0.16, -0.35), 0, n: F3(1, 0, 0)); koi = up(k)
        let b = MB(6); for q in [-1, 1] as [Float] { b.quad(F3(q * 0.02, 0, 0.12), F3(q * 0.55, 0, 0.02), F3(q * 0.5, 0, -0.06), F3(q * 0.02, 0, -0.14), 22, n: F3(0, 1, 0)); b.quad(F3(q * 0.02, 0, 0.12), F3(0, -0.10, 0), F3(0, -0.02, -0.16), F3(q * 0.02, 0, -0.14), 22, n: simd_normalize(F3(q, -0.4, 0))) }; b.quad(F3(0.015, 0, 0.10), F3(-0.015, 0, 0.10), F3(-0.002, 0.16, 0.30), F3(0.002, 0.16, 0.30), 22, n: F3(0, 0.6, -0.8)); b.quad(F3(0.002, 0.16, 0.30), F3(-0.002, 0.16, 0.30), F3(0, 0.12, 0.38), F3(0, 0.11, 0.36), 22, n: F3(0, 1, 0.2)); b.quad(F3(0.015, 0, -0.10), F3(-0.015, 0, -0.10), F3(-0.002, 0.18, -0.36), F3(0.002, 0.18, -0.36), 22, n: F3(0, 0.6, 0.8)); bird = up(b); room = up(Self.makeRoom(b))
        B = (bld + big).map { Batch(mesh: $0) }; oB = bld.count; oS = B.count; B += street.map { Batch(mesh: $0) }; oX = B.count; B += [slab, pit, rail].map { Batch(mesh: $0) }; oV = B.count; B += veh.map { Batch(mesh: $0) }
        P1 = .init(repeating: [], count: 14); P2 = P1
    }

    //   kz     kx    twist  camH  pitch speed wave bendAt hinge mirror rain dawn  box pleat loose cube snow flood parade
    private let acts: [[Float]] = [
        [0.000, 0.00, 0.000, 0.19, 0.13, 0.42, 0.0, 6, 0.00, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0],        // on the crossing, in the rain
        [0.000, 0.00, 0.000, 3.20, 0.30, 3.0, 0.0, 10, 0.62, 0, 0.2, 0, 0, 0, 0, 0, 0, 0, 0],      // slabs of city hinge up and over
        [0.000, 0.00, 0.000, 8.20, -0.10, 4.6, 0.0, 6, 0.00, 0, 0, 0, 0, 1.05, 0, 0, 0, 0, 0],      // the accordion
        [0.000, 0.00, 0.000, 10.0, 0.02, 5.0, 0.0, 6, 0.00, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0],         // four walls of city
        [0.000, 0.00, 0.034, 10.0, 0.04, 6.5, 0.0, 4, 0.00, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0],         // and the box becomes a screw
        [0.000, 0.00, 0.000, 6.60, 0.04, 4.2, 0.0, 6, 0.00, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0],         // a second city comes down from the sky
        [0.000, 1.00, 0.000, 11.0, -0.10, 6.0, 0.0, 6, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],        // closed tube
        [0.012, 1.00, 0.050, 11.6, 0.10, 7.0, 0.35, 4, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],        // corkscrew
        [0.000, 0.00, 0.000, 5.20, -0.12, 2.6, 0.0, 6, 0.00, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0],        // first light
        [0.000, 0.00, 0.000, 0.21, 0.20, 0.36, 0.0, 6, 0.00, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1],        // balloon day
        [0.000, 0.00, 0.000, 3.40, 0.26, 3.0, 0.0, 9, 0.60, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0],         // the morning city folds
        [-0.062, -0.80, 0.000, 15.0, -0.84, 3.2, 0.0, 27, 0.00, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0],      // a very small planet
        [-0.062, -0.80, 0.000, 30.0, -0.80, 0.0, 0.0, 27, 0.00, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],      // which is really a box, with a combination
        [0.000, 0.00, 0.000, 5.40, 0.02, 2.2, 0.0, 6, 0.00, 0, 0, 0.8, 0, 0, 1, 0, 0, 0, 0],       // the blocks come loose
        [0.000, 0.00, 0.000, 0.15, 0.10, 0.62, 0.0, 6, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],        // canals by night
        [0.040, 0.42, 0.010, 4.60, 0.16, 4.0, 0.9, 8, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],         // towers pumping like a piano
        [0.000, 0.00, 0.000, 0.20, 0.14, 0.40, 0.0, 6, 0.00, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],        // snow
        [0.034, 0.30, 0.018, 2.30, 0.24, 2.6, 0.0, 7, 0.00, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],         // a leaning white canyon
        [0.000, 0.00, 0.000, 3.20, 0.02, 0.0, 0.0, 6, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],         // up, and up, until
        [0.000, 0.00, 0.000, 3.20, 0.02, 0.0, 0.0, 6, 0.00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],         // out of the window
    ]
    /// The desk, in world units: the model city is 80 across and lies at height 0.
    static func makeRoom(_ crane: MB) -> MB {
        let m = MB(31); func B(_ a: F3, _ b: F3, _ mt: Float) { m.box((a.x + b.x) / 2, (a.z + b.z) / 2, abs(b.x - a.x) / 2, abs(b.z - a.z) / 2, min(a.y, b.y), max(a.y, b.y), mt, roof: mt, floor: true) }
        B(F3(-145, -9, -122), F3(145, -3, 72), 1); B(F3(-54, -3, -76), F3(74, -2.7, 26), 6); B(F3(-42.5, -2.7, -68.5), F3(42.5, -0.5, 16.5), 3); for (a, b) in [(F3(-42.7, -1.7, 16.3), F3(42.7, -1.3, 16.7)), (F3(-42.7, -1.7, -68.7), F3(42.7, -1.3, -68.3)), (F3(-42.7, -1.7, -68.7), F3(-42.3, -1.3, 16.7)), (F3(42.3, -1.7, -68.7), F3(42.7, -1.3, 16.7))] { B(a, b, 4) }; B(F3(-7, -2.5, 16.5), F3(7, -0.9, 16.9), 4)
        B(F3(-170, -80, -136), F3(-78, 150, -130), 2); B(F3(78, -80, -136), F3(170, 150, -130), 2); B(F3(-78, -80, -136), F3(78, 0, -130), 2); B(F3(-78, 112, -136), F3(78, 150, -130), 2); B(F3(-172, -80, -136), F3(-168, 150, 160), 2); B(F3(168, -80, -136), F3(172, 150, 160), 2); B(F3(-172, 150, -136), F3(172, 154, 160), 5); B(F3(-172, -84, -136), F3(172, -80, 160), 1)
        B(F3(-84, -2, -130), F3(84, 0, -120), 5); for x in [-78, 78] as [Float] { B(F3(x - 3, 0, -132), F3(x + 3, 114, -127), 5) }; B(F3(-81, 110, -132), F3(81, 116, -127), 5); for x in [-39, 39] as [Float] { B(F3(x - 1.2, 0, -132), F3(x + 1.2, 112, -128.5), 5) }; for (x0, x1) in [(-78, -39), (39, 78)] as [(Float, Float)] { B(F3(x0, 60, -131.6), F3(x1, 62, -129), 5) }     // the middle pane stands open
        for (x0, x1) in [(-77, -39), (39, 77)] as [(Float, Float)] { m.quad(F3(x0, 0, -131), F3(x1, 0, -131), F3(x1, 111, -131), F3(x0, 111, -131), 20, n: F3(0, 0, 1)) }
        // lamp
        let L = F3(-46, 55, -52); m.lathe(-72, -84, [(-3, 13), (-1.4, 13), (-0.6, 11), (-0.4, 2)], 3, sides: 36); m.beam(F3(-72, -1, -84), F3(-86, 42, -78), 0.8, 4); m.beam(F3(-86, 42, -78), F3(-50, 66, -55), 0.8, 4); m.lathe(-86, -78, [(40, 1.6), (44, 1.6)], 3, sides: 14, cap: 3); let sh = MB(2); sh.lathe(0, 0, [(-7, 13), (-2, 12), (5, 7), (8, 4), (10, 3.6), (10.1, 0.1)], 3, sides: 40); sh.lathe(0, 0, [(-6.6, 0.1), (-6.5, 11.6)], 7, sides: 40); let ux = simd_normalize(-simd_normalize(F3(46, -55, 26))), rx = simd_normalize(simd_cross(ux, F3(0, 0, 1))), rz = simd_cross(rx, ux); for v in sh.far { let p = F3(v.p.x, v.p.y, v.p.z), n = F3(v.n.x, v.n.y, v.n.z); m.add(L + rx * p.x + ux * p.y + rz * p.z, rx * n.x + ux * n.y + rz * n.z, v.p.w) }
        // coffee, pencils, ruler, books, plans, birds
        m.lathe(84, -6, [(-3, 7), (8, 7.4), (9, 7.2), (8.8, 6.6), (6.2, 6.4)], 10, sides: 40); m.lathe(84, -6, [(6.2, 6.5), (6.21, 0.1)], 8, sides: 40); for i in 0..<12 { let a = Float(i) * .pi / 11 - .pi / 2, b = Float(i + 1) * .pi / 11 - .pi / 2; if i < 11 { m.beam(F3(91 + cos(a) * 4.5, 3 + sin(a) * 4, -6), F3(91 + cos(b) * 4.5, 3 + sin(b) * 4, -6), 0.9, 10) } }
        for (a, b, mt) in [(F3(56, -2, 34), F3(88, -2, 22), Float(9)), (F3(60, -2, 42), F3(90, -2, 36), 11), (F3(-80, -2, 20), F3(-58, -2, 40), 10)] { let d = simd_normalize(b - a); m.beam(a, b, 0.55, mt); m.beam(b, b + d * 2.2, 0.35, 5); m.beam(b + d * 2.2, b + d * 3, 0.14, 3); m.beam(a - d * 1.6, a, 0.5, 4) }
        B(F3(-52, -2.7, 32), F3(38, -2.3, 40), 12); for i in m.far.indices where Int(m.far[i].p.w) == 12 { m.far[i].u.x = 34.5 }
        var y: Float = -3; for (w, d, h, mt, a) in [(24, 17, 4.5, 11, 0.1), (22, 16, 3.2, 10, -0.12), (20, 15, 5.0, 13, 0.25), (17, 13, 2.6, 9, 0.0)] as [(Float, Float, Float, Float, Float)] { m.box(-104, -20, w / 2 + 6, d / 2 + 6, y, y + 0.5, mt, roof: mt, yaw: a); m.box(-104, -20, w / 2 + 5.4, d / 2 + 5.4, y + 0.5, y + h, 5, yaw: a); m.box(-104, -20, w / 2 + 6, d / 2 + 6, y + h, y + h + 0.5, mt, roof: mt, yaw: a); y += h + 0.5 }
        for (x, z, l) in [(96, -62, 46), (99, -70, 40), (103, -65, 50)] as [(Float, Float, Float)] { for i in 0..<16 { let a = Float(i) * .pi / 8, b = a + .pi / 8, p = F3(x + cos(a) * 3.4, 0.4 + sin(a) * 3.4, z), q = F3(x + cos(b) * 3.4, 0.4 + sin(b) * 3.4, z); m.quad(p + F3(0, 0, -l / 2), q + F3(0, 0, -l / 2), q + F3(-8, 0, l / 2), p + F3(-8, 0, l / 2), 5, n: F3(cos(a + 0.2), sin(a + 0.2), 0)) } }
        m.quad(F3(48, -2.6, -70), F3(76, -2.6, -80), F3(84, -2.6, -44), F3(56, -2.6, -36), 14, n: F3(0, 1, 0))
        for (c, a, k) in [(F3(62, 1.6, 6), Float(0.6), Float(9)), (F3(-60, 1.2, 6), -0.5, 7), (F3(-66, 0.8, -10), 2.2, 5), (F3(58, 3.0, -112), 0.2, 9)] { for v in crane.far { var p = F3(v.p.x, v.p.y + abs(v.p.x) * 0.55, v.p.z) * k * 1.6; let n = F3(v.n.x, v.n.y, v.n.z); p = F3(cos(a) * p.x + sin(a) * p.z, p.y, -sin(a) * p.x + cos(a) * p.z) + c; m.add(p, F3(cos(a) * n.x + sin(a) * n.z, n.y, -sin(a) * n.x + cos(a) * n.z), 5) } }
        m.lathe(-58, -124, [(0, 5), (9, 7), (10, 7.4), (10.1, 6.4)], 11, sides: 24, cap: 8); for i in 0..<26 { let a = Float(i) * 2.4, l = 9 + Float(i % 5) * 3, c = F3(-58, 10, -124), e = c + F3(cos(a) * l * 0.7, l, sin(a) * l * 0.35), t = simd_normalize(F3(-sin(a), 0, cos(a))) * 1.7; m.quad(c, (c + e) / 2 + F3(0, 2, 0) + t, e, (c + e) / 2 + F3(0, 2, 0) - t, 13) }
        return m
    }
    private var act = -1, face0: Float = 0, zOut: Float = 2, tau: Float = 0       // tau: seconds into the ending
    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float) {
        let i = Int(t / Self.act), n = acts.count, u = t - Float(i) * Self.act, k = i % n == 0 ? 1 : smooth(0, 7.5, u), a = acts[i % n], p = i == 0 ? a : acts[(i - 1) % n], fresh = act < 0
        tau = i % n >= n - 2 ? Float(i % n - n + 2) * Self.act + u : 0; if i % n == n - 1 { zOut += acts[0][5] * dt }
        cur = zip(p, a).map { mix($0, $1, k) }
        if z == 0 { z = Float(i) * 60 + 2 }
        if i != act { if i % n == 0 && !fresh { z = zOut }; if i % n == n - 1 { zOut = 37 }; if i % n == 12 { face0 = floor((z + (fresh ? 0 : 12) + 9.5) / 7) * 7 + 0.5 }; act = i }
        z += cur[5] * dt; if z > 7000 { z -= 7000 }
    }
    // CPU twin of bend() for culling
    private func bend(_ x: Float, _ h: Float, _ s: Float) -> F3 {
        let k = f.p5.x, a = bend0(x, h, s); if k < 0.0005 { return a }
        let v = s - f.p6.y, ar = abs(x), sg: Float = x < 0 ? -1 : 1, q = Int(floor(v / 35)), lid = ar > 15.5, ctr = F3(0, -17.5, -(f.p6.y + 17.5)); var c = ctr
        if !(v < 0 || v >= 140 || (lid && (q == 1 || q == 3 || ar > (q == 0 ? 32.5 : 33.5)))) { let u = v - 35 * Float(q) - 17.5; var p = lid ? F3(sg * (15.5 + h), 33 - ar, -u) : F3(x, 17.5 + h, -u); let an = Float(q) * .pi / 2 + (ar < 5.5 ? f.p7.y : x < 0 ? f.p7.x : f.p7.z), cc = cos(an), e = sin(an); p = F3(p.x, p.y * cc + p.z * e, p.z * cc - p.y * e); let w = f.p6.z, ax = simd_normalize(F3(0.35, 0.85, 0.4)); p = p * cos(w) + simd_cross(ax, p) * sin(w) + ax * simd_dot(ax, p) * (1 - cos(w)); c = p + ctr }
        return mix(abs((s - f.p0.w) * f.p0.x) > 3 || (f.p0.y < 0 && abs(x * f.p0.y) > 1.4) ? ctr : a, c, k)
    }
    private func bend0(_ x: Float, _ h: Float, _ s: Float) -> F3 {
        let kz = f.p0.x, kx = f.p0.y, tw = f.p0.z, s0 = f.p0.w; var X: Float, Y: Float
        if f.p4.y > 0.001 { let A = f.p4.y * .pi / 2, ax = abs(x), sg: Float = x < 0 ? -1 : 1; var q = F2(min(ax, 10), 0), an: Float = 0; if ax > 10 { an = A; q += min(ax - 10, 20) * F2(cos(A), sin(A)) }; if ax > 30 { an = 2 * A; q += (ax - 30) * F2(cos(an), sin(an)) }; let b = an * sg; X = q.x * sg - h * sin(b); Y = q.y + h * cos(b) }
        else if abs(kx) > 1e-4 { let b = kx * x; X = sin(b) / kx - h * sin(b); Y = (1 - cos(b)) / kx + h * cos(b) } else { X = x; Y = h }
        if f.p3.x > 0.001 || f.p4.z > 0.001 {
            let LC: Float = 21, g0 = ceil((f.p1.x + s0) / LC), h0 = g0 * LC - f.p1.x + 0.5; var cum: Float = 0, ang: Float = 0, prev: Float = 0, q = F2()
            for i in 0..<8 { let hs = h0 + Float(i) * LC; if s <= hs { break }; q += (hs - prev) * F2(cos(ang), sin(ang)); cum += f.p3.x * smooth(-2, LC * 1.15, hs - s0); ang = cum + f.p4.z * smooth(-3, LC, hs - s0) * (fmod(g0 + Float(i), 2) < 0.5 ? 1 : -1); prev = hs }
            q += (s - prev) * F2(cos(ang), sin(ang)); return F3(X, q.y + Y * cos(ang), -q.x + Y * sin(ang))
        }
        let q = kz < 0 ? s - s0 : max(s - s0, 0), a = tw * q * smooth(0, 12, q), yc = f.p2.x, v = F2(X, Y - yc); X = v.x * cos(a) - v.y * sin(a); Y = v.x * sin(a) + v.y * cos(a) + yc
        if abs(kz) > 1e-4 && q != 0 { let t = kz * q, R = 1 / kz; return F3(X, (1 - cos(t)) * R + Y * cos(t), -(s0 + sin(t) * R) + Y * sin(t)) }
        return F3(X, Y, -s)
    }
    /// The shader's crease(): flying things shrink away where two slabs meet.
    private func crease(_ x: Float, _ h: Float, _ s: Float) -> Float { if f.p3.x < 0.001 && f.p4.z < 0.001 { return 1 }; return 1 - smooth(0.02, 0.10, abs(simd_length(bend(x, h, s + 0.9) - bend(x, h, s - 0.9)) / 1.8 - 1)) }
    private var eye = F3(), rr = F3(), uu = F3(), ff = F3(), tx: Float = 1, ty: Float = 1
    @inline(__always) private func seen(_ c: F3, _ r: Float) -> Float {        // distance if in view, else -1
        let d = c - eye, zf = simd_dot(d, ff); if zf < -r { return -1 }; if abs(simd_dot(d, rr)) > zf * tx + r * 1.5 || abs(simd_dot(d, uu)) > zf * ty + r * 1.5 { return -1 }; return simd_length(d)
    }
    @inline(__always) private func flip(_ p: F3, _ m: Int) -> F3 { m == 0 ? p : F3(-p.x, f.p4.x - p.y, p.z) }
    private func gone(_ s: Float) -> Bool { if f.p5.w > 0 && s > f.p5.w { return true }; if f.p5.x > 0.0005 { return false }; let a = (s - f.p0.w) * f.p0.x; return f.p0.x < 0 ? abs(a) > 3.0 : a > 5.4 }

    /// What stands on each cell of a row: batch index and seed.
    private func row(_ y: Int) -> [(Int, Float)] {
        let k = ((y % 7000) + 7000) % 7000; if let r = rows[k] { return r }; if rows.count > 1500 { rows.removeAll() }
        let fy = Float(k), my = k % 7; var out = [(Int, Float)](repeating: (-1, 0), count: Self.NX)
        for i in 0..<Self.NX { let x = i - Self.NX / 2, fx = Float(x), mx = ((x % 5) + 5) % 5, sd = cellHash(fx, fy, 1.7)
            if mx == 0 && my == 0 { out[i] = (oS + 8 + Int(sd * 3.99), sd) } else if mx == 0 { out[i] = (oS + Int(sd * 3.99), sd) } else if my == 0 { out[i] = (oS + 4 + Int(sd * 3.99), sd) }
            else { let bx = floor(fx / 5), by = Float(k / 7), hero = cellHash(bx, by, 77.7) > 0.22
                if hero && (mx == 2 || mx == 3) && (my == 3 || my == 4) { out[i] = mx == 2 && my == 3 ? (oB + Int(cellHash(bx, by, 5.5) * 17.99), cellHash(bx, by, 8.1)) : (-1, 0); continue }
                let cx = fx * 0.13, cy = fy * 0.09, ix = floor(cx), iy = floor(cy), u = cx - ix, v = cy - iy, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v), den = mix(mix(h21(ix + 50, iy), h21(ix + 51, iy), a), mix(h21(ix + 50, iy + 1), h21(ix + 51, iy + 1), a), b)
                let r = cellHash(fx, fy, 23.3), c = r < den * 0.85 - 0.12 ? 2 : r < 0.72 ? 1 : 0, l = byClass[c]; out[i] = (l[Int(cellHash(fx, fy, 9.1) * 0.9999 * Float(l.count))], sd) } }
        rows[k] = out; return out
    }
    private func people(_ p: F3, _ m: Int, _ yaw: Float, _ h: Float, _ phase: Float, _ mode: Float, _ seed: Float, near: Float, limit: Float) {
        let c = flip(bend(p.x, p.y + 0.02, p.z), m), d = seen(c, 0.05); if d < 0 || d > limit || d < 0.035 { return }
        var k = Int(seed * 997) % 10; let hx = fr(seed * 213.7); if hx < 0.035 { k = 11 } else if hx < 0.085 { k = 12 } else if hx < 0.10 { k = 13 }; if mode > 2.5 { k = 10 }; if (f.p3.z > 0.5 || f.p5.y > 0.5) && fr(seed * 71.3) < (f.p5.y > 0.5 ? 0.12 : 0.55) { k = 4 } else if k == 4 && f.p3.z < 0.2 { k = 0 }; if k == 9 && fr(seed * 13.1) > 0.3 { k = 3 }
        let i = CIn(a: F4(p.x, p.y, p.z, yaw), b: F4(h * (k == 7 ? 0.62 : 1), fr(seed * 41.7), phase * (k == 7 ? 1.5 : 1), mode > 2.5 ? 0 : mode)); if d < near { P1[k].append(i) } else { P2[k].append(i) }
    }
    private func fill(_ t: Float) {
        let hold = (z, cur); z = f.p1.x; if tau > 0 && f.p5.w == 0 { cur = acts[0] }; defer { (z, cur) = hold }
        for i in B.indices { B[i].near.removeAll(keepingCapacity: true); B[i].far.removeAll(keepingCapacity: true); B[i].sh.removeAll(keepingCapacity: true) }
        for i in 0..<14 { P1[i].removeAll(keepingCapacity: true); P2[i].removeAll(keepingCapacity: true) }; glows.removeAll(keepingCapacity: true); birds.removeAll(keepingCapacity: true); kois.removeAll(keepingCapacity: true); giants.removeAll(keepingCapacity: true)
        let low = eye.y < 1.2, L: Float = g.weak ? 7 : 13, base = Int(floor(z)), day = f.p3.w, loose = f.p2.w, wave = f.p1.y, tube = f.p2.z, box = f.p4.y, sun = day > 0.02, sc = eye + ff * 12
        // buildings and street furniture. In the hanging city everything is the same but seen from the other side.
        marks.removeAll(keepingCapacity: true)
        for m in 0..<(f.p3.y > 0.01 ? 2 : 1) { for j in 0..<Self.NZ { let y = base - 14 + j, s = Float(y) - z; if gone(s) { continue }; let r = row(y), lim = f.p5.w > 0 ? f.p5.w : Float(Self.NZ) - 14, soft: Float = f.p5.w > 0 ? 20 * (1 - f.p7.w) + 0.01 : 20, grow = f.p5.x > 0.5 ? 1 : 1 - smooth(lim - soft, lim, s); if grow < 0.02 { continue }
            for i in 0..<Self.NX { let (k, sd) = r[i]; if k < 0 { continue }; let furn = k >= oS, hero = k >= oB && !furn, x = Float(i - Self.NX / 2) + (hero ? 0.5 : 0), ss = s + (hero ? 0.5 : 0); if furn && s > 30 { continue }
                var ys = grow, H = B[k].mesh.H, lift: Float = 0, w: Float = 0
                if !furn { if wave > 0.001 { w = wave * pow(0.5 + 0.5 * sin(Float(y) * 0.42 + t * 2.4 + sin(x * 0.3) * 1.2), 6); ys *= 1 + (H > 0.7 ? 0.9 * w : 0) }
                    if tube > 0.01 { ys *= mix(1, min(1, 6.6 / H), tube) }; if box > 0.01 { let e = min(abs(abs(x) - 10), abs(abs(x) - 30)); ys *= mix(1, min(1, (0.25 + e * 0.93) / H), box) }; if f.p5.x > 0.01 { ys *= mix(1, min(1, 0.45 + 0.35 / H), f.p5.x) }; H *= ys
                    if loose > 0.01 { let a = cellHash(floor((Float(i) - 40) / 5), Float((((y % 7000) + 7000) % 7000) / 7), 61.3); if a > 0.40 { lift = 1; H += 2 } } }
                let c = flip(bend(x, H * 0.5 + (lift > 0 ? 3 : 0), ss), m), rad = H * 0.5 + (hero ? 1.4 : 0.7) + (lift > 0 ? 7 : 0), inst = { () -> CIn in CIn(a: F4(x, 0, ss, furn || hero ? 0 : floor(sd * 3.99) * .pi / 2), b: F4(1, sd, max(ys, w > 0.05 ? ys : ys), lift)) }
                let lod: Float = furn ? (g.weak ? 5 : 9) : L + H * 0.8
                if sun && m == 0 && !furn && abs(c.x - sc.x) < 34 && abs(c.z - sc.z) < 34 { B[k].sh.append(inst()) }
                let d = seen(c, rad); if d < 0 { continue }; if furn { if d < lod { B[k].near.append(inst()) } } else if d - H * 0.35 < lod { B[k].near.append(inst()) } else { B[k].far.append(inst()) }
                if !furn && !hero && m == 0 && d < 7 && B[k].mesh.H < 1.1 && sd > 0.55 && lift == 0 { for q in 0..<5 { let e = fr(sd * 91 + Float(q) * 0.37), g2 = fr(sd * 53 + Float(q) * 0.61); people(F3(x + (e - 0.5) * 0.5, H - 0.045, ss + (g2 - 0.5) * 0.5), m, e * 6.28, 0.044, t * 4.2 + e * 6, 2, fr(e * 7.7 + g2), near: 2.5, limit: 7) } }     // rooftop parties
            } }
            // elevated railway over every other avenue, with trains
            for a in [-15, -5, 5, 15] as [Float] { for j in 0..<44 { let s = Float(base - 4 + j) - z; if gone(s) { continue }; let d = seen(flip(bend(a, 0.3, s), m), 0.7); if d < 0 || d > 34 { continue }; let k = CIn(a: F4(a, 0, s, 0), b: F4(1, 0.5, 1, 0)); if d < 6 { B[oX + 2].near.append(k) } else { B[oX + 2].far.append(k) } }
                for dir in [-1, 1] as [Float] { for n in -1...3 { let head = modp(dir * t * 0.9 + a * 7 + dir * 9 - z, 26) + Float(n) * 26 - 26; for q in 0..<6 { let s = head - Float(q) * 0.42 * dir; if s < -5 || s > 60 || gone(s) { continue }; let c = flip(bend(a + dir * 0.12, 0.4, s), m), d = seen(c, 0.3); if d < 0 || d > 55 { continue }; let k = CIn(a: F4(a + dir * 0.12, 0.345, s, dir > 0 ? 0 : .pi), b: F4(1, 0.3, 1, 0)); if d < 8 { B[oV + 9].near.append(k) } else { B[oV + 9].far.append(k) } } } } }
            traffic(t, m, day)
            crowds(t, m, low)
            if m == 0 && loose > 0.01 { for bx in -8..<8 { for by in Int(floor(z / 7)) - 1..<Int(floor(z / 7)) + 14 { let a = cellHash(Float(bx), Float(by), 61.3); if a <= 0.40 { continue }; let x = Float(bx) * 5 + 2.5, s = Float(by) * 7 + 3.5 - z, k = CIn(a: F4(x, 0, s, 0), b: F4(1, a, 1, 1)); if seen(bend(x, 3, s), 10) < 0 { continue }; B[oX].far.append(k); if sun { B[oX].sh.append(k) }; B[oX + 1].far.append(CIn(a: k.a, b: F4(1, a, 1, 0))) } } }
         marks.append(B.map { ($0.near.count, $0.far.count) } + (0..<14).map { (P1[$0].count, P2[$0].count) }) }
        // things in the air
        let calm = f.p7.w > 0.3 || f.p5.x > 0.3; for i in 0..<130 where !calm { let a = hash1(Float(i) * 0.37 + 1), b = hash1(Float(i) * 0.71 + 5), c = hash1(Float(i) * 0.19 + 9), dir: Float = b > 0.5 ? 1 : -1, lv = floor(c * 5), h = 0.95 + lv * 0.62 + 0.04 * sin(t + Float(i)), s = modp(a * 60 + dir * t * (0.9 + 0.5 * a + lv * 0.25) - z, 60) - 6, x = (floor(hash1(Float(i) * 0.53) * 10) - 5) * 5 + dir * (0.16 + 0.05 * lv); if gone(s) { continue }; let p = bend(x, h, s), d = seen(p, 0.2); if d < 0.5 || d > 26 || (low && h < 0.6) { continue }; let cr = crease(x, h, s); if cr < 0.02 { continue }; let k = CIn(a: F4(x, h, s, dir > 0 ? 0 : .pi), b: F4(1.25 * cr, a, 1, 0)); if d < 8 { B[oV + 10].near.append(k) } else { B[oV + 10].far.append(k) }
            glows.append(CIn(a: F4(x, h + 0.01, s + dir * 0.12, 0.10), b: F4(F3(0.7, 0.8, 1.1) * 0.5 * cr, 0))); glows.append(CIn(a: F4(x, h + 0.02, s - dir * 0.11, 0.09), b: F4(F3(1.6, 0.35, 0.06) * 0.7 * cr, 0))) }
        for i in 0..<60 where !calm { let a = hash1(Float(i) * 0.31 + 2), b = hash1(Float(i) * 0.67 + 3), an = t * (0.10 + 0.06 * a) * (b > 0.5 ? 1 : -1) + a * 6.28, x = (b - 0.5) * 14 + cos(an) * 1.5, s = modp(a * 30 - z * 0.999, 30) - 3 + sin(an) * 1.5, h = 0.34 + 0.9 * a + 0.03 * sin(t * 2 + a * 9); if gone(s) { continue }; let d = seen(bend(x, h, s), 0.05); if d > 0.8 && d < 7 { B[oV + 11].near.append(CIn(a: F4(x, h, s, an + (b > 0.5 ? .pi : 0)), b: F4(1.5 * max(crease(x, h, s), 0.001), a, 1, 0))) } }
        for i in 0..<3 where !calm { let n = Float(i), s = modp(n * 37 + t * 0.5 - z, 110) - 6, x = [-3.2, 6.5, -9.0][i] as Float, h = 5.2 + n * 1.1 + 0.2 * sin(t * 0.3 + n); if gone(s) || (tube > 0.4) { continue }; let d = seen(bend(x, h, s), 1.8); if d > 0 && d < 70 { B[oV + 12].near.append(CIn(a: F4(x, h, s, 0.12 * sin(t * 0.1 + n)), b: F4(1.5 * max(crease(x, h, s), 0.001), fr(n * 0.37 + 0.2), 1, 0))) } }
        if day < 0.9 && !calm { let bs = Int(floor(z / 14)); for j in bs - 1...bs + 4 { let a = cellHash(Float(j), 3, 9.9), b = cellHash(Float(j), 5, 4.4), s = Float(j) * 14 + 7 - z, sd: Float = a > 0.5 ? 1 : -1; if gone(s) { continue }     // holograms over the avenue
            if b < 0.5 { let an = t * 0.35 + a * 9; kois.append(CIn(a: F4(sd * 1.9 + cos(an) * 1.6, 2.3 + 0.8 * b + 0.3 * sin(t * 0.5 + a * 7), s + sin(an) * 2.4, -an), b: F4(0.75, a, 1, 0))) } else { giants.append(CIn(a: F4(sd * 2.5, 0.9 + 2.0 * b, s, -sd * 0.6 + .pi + 0.4 * sin(t * 0.3)), b: F4(1.9, a, t * 2.4 + a * 9, 2))) } } }
        for i in 0..<44 { let a = hash1(Float(i) * 0.43 + 7), b = hash1(Float(i) * 0.29 + 1), an = t * 0.16 + Float(i / 22) * 3.1, cx = cos(an) * 4.5, cs = 9 + sin(an) * 5, dx = (a - 0.5) * 3 + 0.3 * sin(t + a * 20), dz = (b - 0.5) * 3, h = max(1.4, cur[3]) + 0.5 + (hash1(Float(i) * 0.9) - 0.5) * 1.6 + 0.3 * sin(t * 0.7 + b * 9); if !low && !calm { birds.append(CIn(a: F4(cx + dx, h, cs + dz, -an + (0)), b: F4(0.26, a, 1, 0))) } }
        // balloon day: they come down the middle of the avenue with their crews, and the band in front
        let par = f.pad; if par > 0.4 { let up = smooth(0.4, 1, par), v: Float = 0.040
            for n in 0..<6 { let s = modp(Float(n) * 2.3 - t * v - z, 13.8) - 1.6; if gone(s) { continue }; let k = (n + 4) % 4, x = 0.02 * sin(t * 0.3 + Float(n)); let i = CIn(a: F4(x, -0.6 * (1 - up) + 0.010 * sin(t * 0.7 + Float(n) * 2), s, .pi + 0.05 * sin(t * 0.4 + Float(n))), b: F4(1, fr(Float(n) * 0.31), 1, 0)); B[oV + 20 + k].near.append(i); if day > 0.02 { B[oV + 20 + k].sh.append(i) }
                for q in 0..<8 { let sd: Float = q % 2 == 0 ? 1 : -1, zz = -0.36 + Float(q / 2) * 0.225, h = fr(Float(n * 8 + q) * 0.618); people(F3(sd * 0.19, -0.1 * (1 - up), s + zz), 0, .pi, 0.050, v * t / (0.80 * 0.050) * 2 * .pi + h * 6, 0, h, near: 2.4, limit: 9) }
                if n % 2 == 0 { for r in 0..<6 { for c in 0..<5 { let ph = v * t / (0.80 * 0.052) * 2 * .pi; people(F3((Float(c) - 2) * 0.062, -0.1 * (1 - up), s - 1.25 + Float(r) * 0.075), 0, .pi, 0.052, ph, 3, fr(Float(r * 5 + c) * 0.377), near: 2.4, limit: 9) } } } } }
        // steam from the street, headlight pools
        if !low || day < 0.5 { for j in base - 1..<base + 9 { for sx in [-1, 1] as [Float] { let a = cellHash(sx, Float(j), 31.0); if a < 0.72 { continue }; for q in 0..<5 { let u = fr(t * 0.22 + Float(q) * 0.2 + a), s = Float(j) + 0.2 - z; if gone(s) { continue }; glows.append(CIn(a: F4(sx * 0.12 + 0.03 * sin(t + Float(q)) * u, 0.02 + u * 0.32, s, 0.03 + 0.13 * u), b: F4(F3(0.42, 0.30, 0.24) * 0.30 * (1 - u) * smooth(0, 0.15, u), 0))) } } } }
    }
    private func traffic(_ t: Float, _ m: Int, _ day: Float) {
        let near: Float = g.weak ? 4 : 7, reach: Float = g.weak ? 16 : 26
        let wet = f.p5.z, sink = -0.09 * smooth(0, 0.45, wet), rise = -0.07 * (1 - smooth(0.55, 1, wet)), boats = wet > 0.5
        func one(_ x: Float, _ s: Float, _ yaw: Float, _ h1: Float, _ h2: Float, park: Bool = false) {
            if f.pad > 0.98 && abs(x) < 0.3 && !park { return }; if boats && park && h2 > 0.4 { return }
            if gone(s) { return }; let c = flip(bend(x, 0.02, s), m), d = seen(c, 0.12); if d < 0 || d > reach { return }
            let q = Int(h1 * 40), k = q < 12 ? 0 : q < 19 ? 1 : q < 20 ? 2 : q < 26 ? 3 : q < 29 ? 4 : q < 32 ? (park ? 3 : 5) : q < 33 ? (park ? 8 : 6) : q < 34 ? (h2 < 0.3 ? 13 : h2 < 0.6 ? 14 : 16) : q < 35 ? (park ? 16 : 15) : q < 37 ? 7 : 8, kk = boats ? (h1 < 0.45 ? 17 : h1 < 0.85 || park ? 18 : 19) : k, bob: Float = boats ? rise + 0.0025 * sin(t * 1.3 + h2 * 40) : sink - (abs(x) < 0.3 && !park ? 0.1 * f.pad : 0), i = CIn(a: F4(x, bob, s, yaw + (boats ? 0.05 * sin(t * 0.7 + h2 * 30) : 0)), b: F4(1, h2, 1, 0)); if bob < -0.069 { return }; if d < near { B[oV + kk].near.append(i) } else { B[oV + kk].far.append(i) }
            if boats { if !park || h1 > 0.3 { glows.append(CIn(a: F4(x, 0.045 + bob, s, 0.05), b: F4(F3(1.5, 0.75, 0.25) * 0.35, 0))) }; return }; if bob < -0.02 { return }
            if !park && day < 0.9 { let v = F3(sin(yaw), 0, cos(yaw)); let l: Float = k == 5 ? 0.12 : k == 6 ? 0.11 : k == 7 ? 0.04 : 0.08; glows.append(CIn(a: F4(x + v.x * (l + 0.05), 0.012, s + v.z * (l + 0.05), 0.075), b: F4(F3(1.0, 0.95, 0.8) * 0.20 * smooth(0.3, 1.2, d) * (1 - smooth(5, 14, d)), 0))); glows.append(CIn(a: F4(x - v.x * l, 0.018, s - v.z * l, 0.035), b: F4(F3(1.7, 0.30, 0.05) * 0.5 * smooth(0.4, 1.8, d), 0))) }
        }
        func lane(_ C: Float, _ w0: Float, _ w: Float, _ dir: Float, _ from: Float, _ to: Float, _ seed: Float, _ put: (Float, Float, Float) -> Void) {   // same slots as farLane() in the shader
            let T = t / Self.CYC, a = min(from * dir, to * dir) / C - T, b = max(from * dir, to * dir) / C - T; if b - a > 60 { return }; for n in Int(floor(a)) - 1...Int(floor(b)) + 1 { let nn = modp(Float(n), 1000); for k in 0..<Int(w * C / 0.21) { let h = h21(nn + seed, Float(k) * 7.3 + seed); if h < 0.30 { continue }; let u = Float(n) + w0 + (Float(k) + 0.55) * 0.21 / C; put((u + T) * C * dir, h, h21(nn + 3.1, Float(k) + seed)) } }
        }
        for a in -3...3 { let ax = Float(a) * 5; for k in 0..<6 { let dir: Float = k < 3 ? -1 : 1, x = ax + dir * (0.0375 + 0.075 * Float(k % 3)), sd = modp(ax + 40, 80) * 3.1 + Float(k) * 7.7; lane(7, 0, 0.36, dir, z - 5, z + reach, sd) { p, h, q in one(x, p - z, dir > 0 ? 0 : .pi, fr(h * 7.7), q) } }
            if abs(a) < 3 { for s in Int(floor(z * 4)) - 8..<Int(floor(z * 4)) + 30 { let p = Float(s) / 4 + 0.12, r = modp(p, 7); if r < 0.55 || r > 6.45 { continue }; for sd in [-1, 1] as [Float] { let h = cellHash(ax * 3 + sd, Float(s), 3.3); if h < 0.35 { continue }; one(ax + sd * 0.254, p - z, sd > 0 ? 0 : .pi, fr(h * 9.1), fr(h * 31), park: true) } } } }
        for j in Int(floor(z / 7)) - 1..<Int(floor(z / 7)) + 4 { let y = Float(j) * 7; for k in 0..<4 { let dir: Float = k < 2 ? -1 : 1, s = y - dir * (0.0375 + 0.075 * Float(k % 2)), sd = modp(y, 910) * 2.3 + Float(k) * 5.1; lane(5, 0.53, 0.30, dir, -14, 14, sd) { p, h, q in one(p, s - z, dir > 0 ? .pi / 2 : -.pi / 2, fr(h * 7.7), q) } } }
    }
    private func crowds(_ t: Float, _ m: Int, _ low: Bool) {
        let limit: Float = g.weak ? 5 : 9, near: Float = g.weak ? 1.3 : 2.4, tall: Float = 0.050, stride: Float = 0.80
        if !low && cur[3] > 9 && f.p4.y < 0.1 && f.p2.z < 0.1 { return }
        // round the block, for ever
        for bx in -3..<3 { for by in Int(floor(z / 7)) - 1..<Int(floor(z / 7)) + 2 { let x0 = Float(bx) * 5, y0 = Float(by) * 7, cs = y0 + 3.5 - z; if gone(cs) || seen(flip(bend(x0 + 2.5, 0, cs), m), 4.4) < 0 { continue }; let n = g.weak ? 90 : 330, seed = cellHash(Float(bx), Float(by), 17.0)
            for i in 0..<n { let h = fr(seed * 91.7 + Float(i) * 0.61803), h2 = fr(h * 57.31 + 0.3), h3 = fr(h * 131.7), dir: Float = h2 > 0.5 ? 1 : -1, off = 0.365 + 0.165 * h3, a = 5 - 2 * off, by2 = off - 0.05, b = 7 - 2 * by2, L = 2 * (a + b), v = 0.030 + 0.016 * h2, dist = v * t * dir; var u = modp(h * L + dist, L); var p: F2, yaw: Float
                if u < b { p = F2(off, by2 + u); yaw = 0 } else if u < b + a { u -= b; p = F2(off + u, by2 + b); yaw = .pi / 2 } else if u < 2 * b + a { u -= b + a; p = F2(off + a, by2 + b - u); yaw = .pi } else { u -= 2 * b + a; p = F2(off + a - u, by2); yaw = -.pi / 2 }
                let ht = tall * (0.90 + 0.18 * h3); if h3 > 0.90 { people(F3(x0 + p.x, 0, y0 + p.y - v * t * 0 - z), m, h2 * 6.28, ht, 0, 1, h, near: near, limit: limit); continue }      // some just stand there (they ride the loop only slowly)
                people(F3(x0 + p.x, 0, y0 + p.y - z), m, yaw + (dir > 0 ? 0 : .pi), ht, v * t / (stride * ht) * 2 * .pi + h * 40, 0, h, near: near, limit: limit) } } }
        if f.p5.z > 0.3 { return }
        // over the crossings when the lights allow
        let ph = fr(-t / Self.CYC), cyc = floor(t / Self.CYC)
        for a in -2...2 { for j in Int(floor(z / 7)) - 1..<Int(floor(z / 7)) + 2 { let cx = Float(a) * 5, cs = Float(j) * 7 - z; if gone(cs) || seen(flip(bend(cx, 0, cs), m), 0.8) < 0 { continue }
            for q in 0..<4 { if a == 0 && q < 2 && f.pad > 0.3 { continue }; let overAve = q < 2, sg: Float = q % 2 == 0 ? 1 : -1; let start: Float = overAve ? 0.90 : 0.40, since = modp(start - ph, 1), go = since * Self.CYC, half: Float = overAve ? 0.335 : 0.255, n = g.weak ? 8 : 18
                let done = overAve ? floor((t / Self.CYC + start)) : floor((t / Self.CYC + start)); _ = cyc
                for i in 0..<n { let h = fr(cellHash(Float(a), Float(j), Float(q) * 3.3 + 2) * 77 + Float(i) * 0.61803), h2 = fr(h * 57.31), side: Float = (h > 0.5 ? 1 : -1) * (fmod(done, 2) == 0 ? 1 : -1), T = half * 2 / 0.066, k = min(max((go - h2 * 1.6) / T, 0), 1), ht = tall * (0.90 + 0.18 * h2); let u = side * (1 - 2 * k) * (half + 0.05 * fr(h * 9.7)), w = (overAve ? 0.27 : 0.35) * sg + (fr(h * 23.3) - 0.5) * 0.085, moving = k > 0 && k < 1
                    let p = overAve ? F3(cx + u, 0, cs + w) : F3(cx + w, 0, cs + u), face: Float = overAve ? (side > 0 ? -.pi / 2 : .pi / 2) : (side > 0 ? .pi : 0); people(p, m, k >= 1 ? face : face, ht, moving ? k * half * 2 / (stride * ht) * 2 * .pi : 0, moving ? 0 : 1, h, near: near, limit: limit) } } } }
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        if cur.isEmpty { return }
        if size != (out.width, out.height) { size = (out.width, out.height); ms = g.tex(size.0, size.1, .rgba16Float, .renderTarget, samples: 4); dp = g.depth(size.0, size.1, samples: 4); mid = g.tex(size.0, size.1, mips: true) }
        f.t = t; f.dt = dt; f.res = F2(Float(size.0), Float(size.1)); sem.wait(); cmd.addCompletedHandler { [sem] _ in sem.signal() }
        // the ending: the city is a model on a desk, and outside the window is the city
        let v = tau > 0 ? ending(t) : nil, inside = v == nil || v!.eye.z > -128, model = v == nil ? 0 : smooth(6, 9.5, tau); var fa = FrameU()
        let ring3 = slot; let d = MTLRenderPassDescriptor(), ca = d.colorAttachments[0]!; _ = ring3
        ca.texture = ms; ca.resolveTexture = mid; ca.loadAction = .dontCare; ca.storeAction = .multisampleResolve
        d.depthAttachment.texture = dp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
        let S = view(cur, z, t, v, 1, model); if inside && cur[11] > 0.02 { fill(t); cast(cmd, S) } else if inside { fill(t); pack() }
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }; let fb = f
        if let v = v, model > 0.99 || !inside { let keep = (B, P1, P2, glows, birds, kois, giants, marks, slot, off); let M: Float = 40, w = smooth(33, 39.6, tau); _ = view(acts[0], zOut, t, nil, 1, 0); let std = (F3(f.eye.x, f.eye.y, f.eye.z), ff); var o = v; o.eye = mix(F3(0, 0.19, 0) + (v.eye - F3(0, -90, -260)) / M, std.0, w); o.dir = simd_normalize(mix(v.dir, std.1, w)); _ = view(acts[0], zOut, t, o, 0, 0); f.p6.x = inside ? 0 : smooth(-128, -190, v.eye.z); fa = f
            fill(t); pack(); e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(size.0), height: Double(size.1), znear: 0, zfar: inside ? 0.00004 : 1)); paint(e, t, acts[0], S, sky: true); e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(size.0), height: Double(size.1), znear: 0, zfar: 1)); if inside { (B, P1, P2, glows, birds, kois, giants, marks, slot, off) = keep; f = fb; let q = eyeOf(fb); (eye, ff, rr, uu, tx, ty) = q } }
        if inside { paint(e, t, cur, S, sky: model < 0.991); if model > 0.99 { e.uni(fb); e.setRenderPipelineState(roomP); e.setDepthStencilState(ds); e.setVertexBuffer(room.buf, offset: 0, index: 2); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: room.all) } }
        e.endEncoding()
        if let b = cmd.makeBlitCommandEncoder() { b.generateMipmaps(for: mid); b.endEncoding() }
        f = inside ? fb : fa; g.full(cmd, wet, out) { e in e.uni(f); e.setFragmentTexture(mid, index: 0) }
    }
    private func eyeOf(_ q: FrameU) -> (F3, F3, F3, F3, Float, Float) { let r = F3(q.right.x, q.right.y, q.right.z), u = F3(q.up.x, q.up.y, q.up.z); return (F3(q.eye.x, q.eye.y, q.eye.z), F3(q.fwd.x, q.fwd.y, q.fwd.z), simd_normalize(r), simd_normalize(u), simd_length(r), simd_length(u)) }
    /// Where the camera is while the model is on show.
    struct Shot4 { var eye: F3, dir: F3, w: Float }
    private func ending(_ t: Float) -> Shot4 {
        let K: [(Float, F3, F3)] = [(0, F3(0, 3.2, 0), F3(0, 3.0, -10)), (5, F3(0, 3.4, 0), F3(0, 2.4, -10)), (8, F3(0, 9, -6), F3(0, 0, -11)), (11, F3(1, 26, -14), F3(0, 0, -24)), (15, F3(10, 66, 8), F3(2, 0, -28)), (19, F3(20, 78, 44), F3(0, 2, -44)), (23, F3(12, 60, 40), F3(0, 16, -90)), (27, F3(2, 44, -20), F3(0, 34, -170)), (30.5, F3(0, 36, -84), F3(0, 28, -240)), (33, F3(0, 22, -150), F3(0, 6, -290)), (36.5, F3(0, -52, -222), F3(0, -64, -340)), (40, F3(0, -90, -260), F3(0, -86, -380)), (43, F3(0, -92, -280), F3(0, -88, -400))]
        var i = 0; while i < K.count - 2 && tau >= K[i + 1].0 { i += 1 }; let a = K[max(i - 1, 0)], b = K[i], c = K[i + 1], e = K[min(i + 2, K.count - 1)], h = c.0 - b.0, x = (tau - b.0) / h
        func H(_ p: F3, _ q: F3, _ r: F3, _ s: F3) -> F3 { let m0 = (r - p) / max(c.0 - a.0, 0.1) * h, m1 = (s - q) / max(e.0 - b.0, 0.1) * h, x2 = x * x, x3 = x2 * x; return q * (2 * x3 - 3 * x2 + 1) + m0 * (x3 - 2 * x2 + x) + r * (3 * x2 - 2 * x3) + m1 * (x3 - x2) }
        let E = H(a.1, b.1, c.1, e.1), L = H(a.2, b.2, c.2, e.2); return Shot4(eye: E, dir: simd_normalize(L - E), w: smooth(3, 6.5, tau))
    }
    /// Sets the frame for one world: act values c, position z, and maybe a camera of its own. Returns the sun's matrix.
    private func view(_ c: [Float], _ z: Float, _ t: Float, _ own: Shot4?, _ wet: Float, _ model: Float) -> M44 {
        let lo = 1 - smooth(0.3, 2, c[3]), planet = smooth(0.1, 0.4, -c[1])
        let sway = F3(0.10 * sin(t * 0.31), 0.10 * sin(t * 0.43), 0) * mix(1, 0.10, lo); eye = F3(mix(0, 0.0, lo), c[3], 18 * c[15]) + sway
        let yaw = 0.16 * sin(t * 0.17) + (c[3] > 2 ? 0.14 * smooth(2, 4, c[3]) * sin(t * 0.09 + 1) : 0) + 0.34 * lo * sin(t * 0.23), roll = (0.10 * sin(t * 0.13)) * (1 - 0.75 * lo) + 0.5 * max(smooth(0.6, 1, c[1]), c[12]) * sin(t * 0.11) + 0.25 * planet * sin(t * 0.2), pitch = c[4] + 0.05 * sin(t * 0.21)
        var dir = F3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)), rl = roll; if c[15] > 0.001 { dir = simd_normalize(mix(dir, simd_normalize(F3(0, -17.5, -(face0 - z + 17.5)) - eye), 0.9 * c[15])) }; let ow = own.map { $0.w } ?? 0; if let o = own { eye = mix(eye, o.eye, wet > 0 ? ow : 1); dir = simd_normalize(mix(dir, o.dir, wet > 0 ? ow : 1)); if wet > 0 { rl *= 1 - ow } else { rl *= smooth(33, 39.6, tau) } }
        f.camera(eye: eye, look: eye + dir, up: F3(sin(rl), cos(rl), 0), fovY: mix(1.12, 1.0, lo), aspect: f.res.x / f.res.y, near: wet > 0 ? mix(0.03, 0.008, lo) : 0.008)
        rr = simd_normalize(F3(f.right.x, f.right.y, f.right.z)); uu = simd_normalize(F3(f.up.x, f.up.y, f.up.z)); ff = dir; tx = simd_length(f.right); ty = simd_length(f.up)
        let kx = c[1] * 2 * .pi / Float(Self.NX), tk = smooth(0.4, 1, c[1])
        f.p0 = F4(c[0], kx, c[2], c[7]); f.p1 = F4(z, c[6], Float(Self.NX), Float(Self.NZ)); f.p2 = F4(mix(mix(c[3], Float(Self.NX) / (2 * .pi), tk), 10, c[12]), 0.021 * (1 - 0.35 * planet) * (1 - 0.35 * c[13]), max(smooth(0.3, 0.9, c[1]), c[12]), c[14])
        f.p3 = F4(c[8], c[9], c[10], c[11]); f.p4 = F4(mix(62, 14.5, smooth(0, 1, c[9])), c[12], c[13], planet); f.p2.y *= (1 - model) * (1 - 0.45 * c[15])
        let q = act % acts.count == 12 ? t - Float(act) * Self.act : 0, turn = Float.pi / 2; func quarter(_ from: Float) -> Float { var a: Float = 0; for i in 0..<4 { a += turn * smooth(0, 1.15, q - from - Float(i) * 2.6) }; return a }
        f.p5 = F4(c[15], c[16], c[17], wet > 0 && tau > 0 ? mix(176, 66.5, smooth(0.5, 7, tau)) : 0); f.p6 = F4(1 - model, face0 - z, 2 * .pi * smooth(6.5, 19.8, q), model * (1 - smooth(24, 30, tau)) * 0.9); f.p7 = F4(quarter(7.4), -quarter(8.3), quarter(9.2), model); f.pad = c[18]
        let hit = eye.y > 1 && dir.y < -0.02 ? -eye.y / dir.y : 200; f.seed = min(hit, 200)
        // the sun's view
        let L = simd_normalize(F3(0.80, 0.42, 0.43)), ctr = eye + dir * (c[15] > 0.1 ? mix(12, 45, c[15]) : 12), X = simd_normalize(simd_cross(F3(0, 1, 0), L)), Y = simd_cross(L, X), R: Float = c[3] < 1 ? 16 : 30, tex = 2 * R / Float(shadow.width), qx = floor(simd_dot(X, ctr) / tex) * tex, qy = floor(simd_dot(Y, ctr) / tex) * tex
        return M44(rows: [F4(X / R, -qx / R), F4(Y / R, -qy / R), F4(-L / 90, simd_dot(L, ctr) / 90 + 0.5), F4(0, 0, 0, 1)])
    }
    private var off = 0
    private func put(_ a: [CIn]) -> Int { let o = off; a.withUnsafeBytes { ring[slot].contents().advanced(by: o).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }; off += a.count * MemoryLayout<CIn>.stride; return o }
    /// A fresh instance buffer, big enough for everything fill() listed.
    private func pack() {
        // pack this frame's instances into one buffer
        var total = glows.count + birds.count + kois.count + giants.count; for b in B { total += b.near.count + b.far.count + b.sh.count }; for i in 0..<14 { total += P1[i].count + P2[i].count }
        let need = max(1, total * 2) * MemoryLayout<CIn>.stride; slot = (slot + 1) % 6; while ring.count < 6 { ring.append(g.device.makeBuffer(length: 4_000_000, options: .storageModeShared)!) }; if ring[slot].length < need { ring[slot] = g.device.makeBuffer(length: need * 3 / 2, options: .storageModeShared)! }
        off = 0
    }
    private func cast(_ cmd: MTLCommandBuffer, _ S: M44) {
        pack(); let c = cur, ib = ring[slot]
        if c[11] > 0.02 { let d = MTLRenderPassDescriptor(); d.depthAttachment.texture = shadow; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .store
            if let e = cmd.makeRenderCommandEncoder(descriptor: d) { e.setRenderPipelineState(shp); e.setDepthStencilState(dsSh); e.uni(f); var q = S; e.setVertexBytes(&q, length: 64, index: 1); e.setDepthBias(-0.0, slopeScale: 1.5, clamp: 0.01)
                for b in B where !b.sh.isEmpty { e.setVertexBuffer(b.mesh.buf, offset: 0, index: 2); e.setVertexBuffer(ib, offset: put(b.sh), index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: b.mesh.far, instanceCount: b.sh.count) }
                if c[3] < 1 { for b in B[oS...] where !b.near.isEmpty { e.setVertexBuffer(b.mesh.buf, offset: 0, index: 2); e.setVertexBuffer(ib, offset: put(b.near), index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: b.mesh.all, instanceCount: b.near.count) } }
                e.endEncoding() } }
    }
    private func paint(_ e: MTLRenderCommandEncoder, _ t: Float, _ c: [Float], _ S: M44, sky drawSky: Bool) {
        let ib = ring[slot], zero: Float = 0; e.uni(zero, 1)
        e.uni(f); e.uni(S, 4); e.setFragmentTexture(ads, index: 0); e.setFragmentTexture(shadow, index: 1)
        if drawSky { e.setRenderPipelineState(sky); e.setDepthStencilState(dsOff); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        e.setDepthStencilState(ds)
        func inst(_ m: Mesh, _ n: Int, _ a: [CIn]) { if a.isEmpty || n == 0 { return }; e.setVertexBuffer(m.buf, offset: 0, index: 2); e.setVertexBuffer(ib, offset: put(a), index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: n, instanceCount: a.count) }
        let two = c[9] > 0.01; bothSides = two
        for m in 0..<(two ? 2 : 1) { e.uni(Float(m), 1)
            // only this side's own things, plus what flies between the two
            func mine(_ a: [CIn], _ i: Int, _ near: Bool) -> [CIn] { if marks.count < 2 { return a }; let x = near ? marks[0][i].0 : marks[0][i].1, y = near ? marks[1][i].0 : marks[1][i].1; return (m == 0 ? Array(a[0..<x]) : Array(a[x..<y])) + a[y...] }
            e.setRenderPipelineState(obj); for (i, b) in B.enumerated() { inst(b.mesh, b.mesh.all, mine(b.near, i, true)); inst(b.mesh, b.mesh.far, mine(b.far, i, false)) }
            e.setRenderPipelineState(ped); for i in 0..<14 { inst(who[i], who[i].all, mine(P1[i], B.count + i, true)); inst(whoFar[i], whoFar[i].all, mine(P2[i], B.count + i, false)) }
            e.setRenderPipelineState(ground); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: Self.NX * Self.NZ)
        }
        e.uni(zero, 1); e.setRenderPipelineState(crane); inst(bird, bird.all, birds)
        e.setDepthStencilState(dsRead); e.setRenderPipelineState(koiP); inst(koi, koi.all, kois); e.setRenderPipelineState(holo); inst(who[2], who[2].all, giants)
        e.setRenderPipelineState(cars); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: g.weak ? 2500 : 6000)
        e.setRenderPipelineState(beam); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 24)
        if !glows.isEmpty { e.setRenderPipelineState(glow); e.setVertexBuffer(ib, offset: put(glows), index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: glows.count) }
        if c[10] > 0.01 { e.setRenderPipelineState(rain); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 7000) }
        if c[16] > 0.01 || c[18] > 0.01 { e.setRenderPipelineState(snow); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: g.weak ? 3000 : 9000) }
    }
    private var bothSides = false, marks: [[(Int, Int)]] = []   // where each side of a double city starts and ends in the lists
}
