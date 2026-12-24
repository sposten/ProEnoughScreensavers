// Finds station solar panels (material 4) that cross anything else. Tools/clip.sh <Saver>
import Foundation
import simd
@main struct Clip { static func main() {
    let core = Yard.core().v, ring = Yard.ring().v; func P(_ a: SVt) -> F3 { F3(a.x, a.y, a.z) }
    // panels: runs of 6 vertices sharing one plane; the 8 strips of a blanket share an id
    var pan: [(F3, F3, F3, Float)] = [], other: [(F3, F3, F3)] = []; var i = 0
    while i < core.count { let t = (P(core[i]), P(core[i + 1]), P(core[i + 2])); if core[i].m == 4 { pan.append((t.0, t.1, t.2, core[i].u.x)); } else { other.append(t) }; i += 3 }
    let ids = stride(from: 0, to: core.count, by: 3).filter { core[$0].m == 4 }.map { core[$0].id.x }
    func hit(_ a: F3, _ b: F3, _ t: (F3, F3, F3, Float)) -> F3? { let d = b - a, e1 = t.1 - t.0, e2 = t.2 - t.0, h = simd_cross(d, e2), k = simd_dot(e1, h); if abs(k) < 1e-3 * simd_length(d) * simd_length(e1) * simd_length(e2) { return nil }; let s = a - t.0, u = simd_dot(s, h) / k; if u < 0 || u > 1 { return nil }; let q = simd_cross(s, e1), v = simd_dot(d, q) / k; if v < 0 || u + v > 1 { return nil }; let w = simd_dot(e2, q) / k; return w > 0 && w < 1 ? a + d * w : nil }
    // a blanket's own frame runs along its edge, so only crossings more than 0.007 inside the edge count
    let uv = stride(from: 0, to: core.count, by: 3).filter { core[$0].m == 4 }.map { k in (0..<3).map { core[k + $0].u } }; var ext: [Float: F2] = [:]; for (k, u) in uv.enumerated() { for q in u { ext[ids[k]] = simd_max(ext[ids[k]] ?? F2(), simd_abs(q)) } }
    func inside(_ n: Int, _ p: F3) -> Bool { let t = pan[n], e1 = t.1 - t.0, e2 = t.2 - t.0, w = p - t.0, a = simd_dot(e1, e1), b = simd_dot(e1, e2), c = simd_dot(e2, e2), d = simd_dot(w, e1), e = simd_dot(w, e2), k = a * c - b * b, v = (c * d - b * e) / k, z = (a * e - b * d) / k, q = simd_abs(uv[n][0] * (1 - v - z) + uv[n][1] * v + uv[n][2] * z), x = ext[ids[n]]!; return q.x < x.x - 0.007 && q.y < x.y - 0.007 }
    var found: [String: Int] = [:]; func note(_ s: String, _ p: F3) { found[s + String(format: " near x %.1f y %.1f z %.1f", p.x, p.y, p.z), default: 0] += 1 }
    for (n, t) in pan.enumerated() { let lo = simd_min(t.0, simd_min(t.1, t.2)) - 0.001, hi = simd_max(t.0, simd_max(t.1, t.2)) + 0.001
        for o in other { let l = simd_min(o.0, simd_min(o.1, o.2)), h = simd_max(o.0, simd_max(o.1, o.2)); if l.x > hi.x || l.y > hi.y || l.z > hi.z || h.x < lo.x || h.y < lo.y || h.z < lo.z { continue }; for (a, b) in [(o.0, o.1), (o.1, o.2), (o.2, o.0)] { if let p = hit(a, b, t), inside(n, p) { note("structure", p) } } }
        for (m, q) in pan.enumerated() where ids[m] != ids[n] { for (a, b) in [(q.0, q.1), (q.1, q.2), (q.2, q.0)] { if let p = hit(a, b, t), inside(n, p) { note("another panel", p) } } } }
    // the ring turns, so test against the space it sweeps
    var top = [Float](repeating: -9, count: 200), bot = [Float](repeating: 9, count: 200); for k in stride(from: 0, to: ring.count, by: 3) { let r = (0..<3).map { hypot(ring[k + $0].x, ring[k + $0].z) }, y = (0..<3).map { ring[k + $0].y }; for b in Int(r.min()! * 100)...Int(r.max()! * 100) { top[b] = max(top[b], y.max()!); bot[b] = min(bot[b], y.min()!) } }
    var gap: Float = 9; for t in pan { for a in 0...12 { for b in 0...(12 - a) { let p = t.0 + (t.1 - t.0) * Float(a) / 12 + (t.2 - t.0) * Float(b) / 12, r = hypot(p.x, p.z); if r >= 2 { continue }; let k = Int(r * 100); if top[k] < -8 { continue }; if p.y < top[k] && p.y > bot[k] { note("turning ring", p) } else if p.y > top[k] { gap = min(gap, p.y - top[k]) } } } }
    for (k, n) in found.sorted(by: { $0.key < $1.key }) { print(k, "x\(n)") }
    print(found.isEmpty ? "no clipping" : "\(found.count) places clip", "- closest panel to ring from above: \(gap)")
} }
