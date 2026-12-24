// Stage: a small world renderer for savers built from real geometry. Instanced meshes, two-cascade soft shadows, an optional
// mirror pass (ice, lagoon), point lights, ambient occlusion, fog with light shafts, and depth of field.
import Foundation
import Metal
import simd

struct Vtx { var p: F4, n: F4, c: F4 }                    // p.w material, n.w extra (0..1), c.w extra 2
struct Inst { var m: M44; var a: F4; init(_ m: M44, _ a: F4 = F4(1, 1, 1, 0)) { self.m = m; self.a = a } }

struct StageU {                                           // must match stage.metal
    var lvp0 = matrix_identity_float4x4, lvp1 = matrix_identity_float4x4
    var sun = F4(0.4, 0.8, 0.3, 1), sunCol = F4(3, 2.6, 2.1, 0), skyT = F4(0.2, 0.4, 0.9, 0), skyH = F4(0.7, 0.8, 1, 0), gnd = F4(0.2, 0.18, 0.15, 0)
    var fog = F4(0.004, 0.02, 0, 1)                       // density, height falloff, base height, shaft strength
    var fogCol = F4(0.6, 0.7, 0.9, 120)                   // w: how far shafts are traced
    var misc = F4(0, -1000, 1, 0)                         // light count, mirror height, ambient occlusion, 1 while drawing the mirror
    var dof = F4(10, 0, 0, 0)                             // focus distance, strength
    var L: (F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4, F4) =
        (F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4(), F4())
    mutating func lights(_ l: [(F3, Float, F3)]) {        // position, radius, colour (16 at most)
        misc.x = Float(min(16, l.count))
        withUnsafeMutableBytes(of: &L) { b in let q = b.bindMemory(to: F4.self); for (i, x) in l.prefix(16).enumerated() { q[i * 2] = F4(x.0, x.1); q[i * 2 + 1] = F4(x.2, 0) } }
    }
}

func T(_ x: Float, _ y: Float, _ z: Float) -> M44 { var m = matrix_identity_float4x4; m.columns.3 = F4(x, y, z, 1); return m }
func T(_ p: F3) -> M44 { T(p.x, p.y, p.z) }
func S(_ x: Float, _ y: Float, _ z: Float) -> M44 { M44(diagonal: F4(x, y, z, 1)) }
func S(_ k: Float) -> M44 { S(k, k, k) }
func R(_ a: Float, _ ax: F3) -> M44 { M44(simd_quatf(angle: a, axis: simd_normalize(ax))) }
func RX(_ a: Float) -> M44 { R(a, F3(1, 0, 0)) }
func RY(_ a: Float) -> M44 { R(a, F3(0, 1, 0)) }
func RZ(_ a: Float) -> M44 { R(a, F3(0, 0, 1)) }
/// Places an object at `p` with its -z axis along `d`.
func facing(_ p: F3, _ d: F3, _ up: F3 = F3(0, 1, 0), roll: Float = 0) -> M44 {
    let f = simd_normalize(d), r = simd_normalize(simd_cross(f, up)), u = simd_cross(r, f)
    return M44(columns: (F4(r, 0), F4(u, 0), F4(-f, 0), F4(p, 1))) * RZ(roll)
}
/// Smooth looping curve through rows of (time, values...); the last row's time is the loop length and repeats the first row's values.
func spline(_ k: [[Float]], _ t: Float) -> [Float] {
    let n = k.count - 1, L = k[n][0], s = t.truncatingRemainder(dividingBy: L); var i = 0; while i < n - 1 && k[i + 1][0] <= s { i += 1 }
    func row(_ j: Int) -> [Float] { let q = ((j % n) + n) % n; var r = k[q]; r[0] += L * Float((j - q) / n); return r }
    let a = row(i - 1), b = row(i), c = row(i + 1), d = row(i + 2), h = c[0] - b[0], u = (s - b[0]) / h, u2 = u * u, u3 = u2 * u
    return (1..<b.count).map { j in let m0 = (c[j] - a[j]) / (c[0] - a[0]) * h, m1 = (d[j] - b[j]) / (d[0] - b[0]) * h; return (2 * u3 - 3 * u2 + 1) * b[j] + (u3 - 2 * u2 + u) * m0 + (3 * u2 - 2 * u3) * c[j] + (u3 - u2) * m1 }
}
/// The same curve, not looped: it holds the first row before its time and the last row after it.
func path(_ k: [[Float]], _ t: Float) -> [Float] {
    let n = k.count - 1; if t <= k[0][0] { return Array(k[0].dropFirst()) }; if t >= k[n][0] { return Array(k[n].dropFirst()) }; var i = 0; while i < n - 1 && k[i + 1][0] <= t { i += 1 }
    let b = k[i], c = k[i + 1], h = c[0] - b[0], u = (t - b[0]) / h, u2 = u * u, u3 = u2 * u; func slope(_ j: Int, _ v: Int) -> Float { let a = k[max(0, j - 1)], d = k[min(n, j + 1)]; return (d[v] - a[v]) / (d[0] - a[0]) * h }
    return (1..<b.count).map { v in (2 * u3 - 3 * u2 + 1) * b[v] + (u3 - 2 * u2 + u) * slope(i, v) + (3 * u2 - 2 * u3) * c[v] + (u3 - u2) * slope(i + 1, v) }
}
struct Rng { var s: UInt64; init(_ s: UInt64) { self.s = s &* 0x9E3779B97F4A7C15 | 1 }
    mutating func f() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / Float(1 << 24) }
    mutating func f(_ a: Float, _ b: Float) -> Float { a + (b - a) * f() }
    mutating func i(_ n: Int) -> Int { min(n - 1, Int(f() * Float(n))) } }

final class Mesh {
    var v: [Vtx] = []; var x = matrix_identity_float4x4; var col = F4(1, 1, 1, 0), mat: Float = 0, ex: Float = 0
    func with(_ m: M44, _ f: () -> Void) { let k = x; x = x * m; f(); x = k }
    @discardableResult func paint(_ r: Float, _ g: Float, _ b: Float, _ m: Float = 0, ex: Float = 0, w: Float = 0) -> Mesh { col = F4(r, g, b, w); mat = m; self.ex = ex; return self }
    private func nrm(_ n: F3) -> F3 { let a = F3(x.columns.0.x, x.columns.0.y, x.columns.0.z), b = F3(x.columns.1.x, x.columns.1.y, x.columns.1.z), c = F3(x.columns.2.x, x.columns.2.y, x.columns.2.z)
        let q = n.x * a / max(simd_length_squared(a), 1e-12) + n.y * b / max(simd_length_squared(b), 1e-12) + n.z * c / max(simd_length_squared(c), 1e-12); let l = simd_length(q); return l > 0 ? q / l : F3(0, 1, 0) }
    func add(_ p: F3, _ n: F3, _ e: Float? = nil) { let q = x * F4(p, 1); v.append(Vtx(p: F4(q.x, q.y, q.z, mat), n: F4(nrm(n), e ?? ex), c: col)) }
    func tri(_ a: F3, _ b: F3, _ c: F3) { let n = simd_cross(b - a, c - a); let k = simd_length(n) > 0 ? simd_normalize(n) : F3(0, 1, 0); add(a, k); add(b, k); add(c, k) }
    func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3) { tri(a, b, c); tri(a, c, d) }
    /// A sculpted model from Tools/bake_mesh.py, added with the current transform and paint. tint may repaint by height (0 at the feet, 1 at the top).
    func load(_ url: URL, tint: ((Float) -> Void)? = nil) throws {
        let d = try Data(contentsOf: url); d.withUnsafeBytes { b in
            func U(_ o: Int) -> Int { Int(b.loadUnaligned(fromByteOffset: o, as: UInt32.self)) }; func F(_ o: Int) -> Float { b.loadUnaligned(fromByteOffset: o, as: Float.self) }
            let nv = U(0), ni = U(4), lo = F3(F(8), F(12), F(16)), sz = F3(F(20), F(24), F(28)), i0 = 32 + nv * 10; v.reserveCapacity(v.count + ni)
            for i in stride(from: 0, to: ni, by: 3) { let k = (0..<3).map { 32 + U(i0 + (i + $0) * 4) * 10 }; func u(_ o: Int, _ a: Int) -> Float { Float(b.loadUnaligned(fromByteOffset: o + a * 2, as: UInt16.self)) / 65535 }; tint?(max(u(k[0], 1), u(k[1], 1), u(k[2], 1)))
                for o in k { func s(_ a: Int) -> Float { Float(b.loadUnaligned(fromByteOffset: o + 6 + a, as: Int8.self)) / 127 }; add(lo + sz * F3(u(o, 0), u(o, 1), u(o, 2)), F3(s(0), s(1), s(2))) } }
        }
    }
    /// Box centred at (0,0,0) with full size s
    func box(_ s: F3, at p: F3 = F3()) {
        let h = s / 2
        func P(_ x: Float, _ y: Float, _ z: Float) -> F3 { p + F3(x, y, z) * h }
        quad(P(-1, -1, 1), P(1, -1, 1), P(1, 1, 1), P(-1, 1, 1)); quad(P(1, -1, -1), P(-1, -1, -1), P(-1, 1, -1), P(1, 1, -1))
        quad(P(1, -1, 1), P(1, -1, -1), P(1, 1, -1), P(1, 1, 1)); quad(P(-1, -1, -1), P(-1, -1, 1), P(-1, 1, 1), P(-1, 1, -1))
        quad(P(-1, 1, 1), P(1, 1, 1), P(1, 1, -1), P(-1, 1, -1)); quad(P(-1, -1, -1), P(1, -1, -1), P(1, -1, 1), P(-1, -1, 1))
    }
    /// Surface of revolution about y. prof: (radius, height), smooth normals unless `flat`.
    func lathe(_ prof: [F2], _ seg: Int = 16, flat: Bool = false, shape: ((Float, Float) -> Float)? = nil) {
        func pt(_ i: Int, _ j: Int) -> F3 { let a = Float(i % seg) / Float(seg) * 2 * .pi, r = prof[j].x * (shape?(a, prof[j].y) ?? 1); return F3(cos(a) * r, prof[j].y, -sin(a) * r) }
        func nr(_ i: Int, _ j: Int) -> F3 { let a = pt(i + 1, j) - pt((i + seg - 1) % seg, j), b = pt(i, min(j + 1, prof.count - 1)) - pt(i, max(j - 1, 0)); var n = simd_cross(a, b); if simd_length(n) < 1e-9 { n = F3(0, prof[j].y > prof[0].y ? 1 : -1, 0) }; return simd_normalize(n) }
        for j in 0..<prof.count - 1 { for i in 0..<seg {
            let a = pt(i, j), b = pt(i + 1, j), c = pt(i + 1, j + 1), d = pt(i, j + 1)
            if flat { quad(a, b, c, d); continue }
            let na = nr(i, j), nb = nr(i + 1, j), nc = nr(i + 1, j + 1), nd = nr(i, j + 1)
            add(a, na); add(b, nb); add(c, nc); add(a, na); add(c, nc); add(d, nd)
        } }
    }
    func cyl(_ r0: Float, _ r1: Float, _ h: Float, _ seg: Int = 12, cap: Bool = true) { lathe([F2(r0, 0), F2(r1, h)], seg); if cap { disc(r1, h, seg) } }
    func disc(_ r: Float, _ y: Float, _ seg: Int = 12) { for i in 0..<seg { let a = Float(i) / Float(seg) * 2 * .pi, b = Float(i + 1) / Float(seg) * 2 * .pi; tri(F3(0, y, 0), F3(cos(a) * r, y, -sin(a) * r), F3(cos(b) * r, y, -sin(b) * r)) } }
    func ball(_ r: Float, at p: F3 = F3(), _ seg: Int = 12) { with(T(p)) { lathe((0...seg / 2).map { let a = Float($0) / Float(seg / 2) * .pi - .pi / 2; return F2(max(cos(a), 0) * r, sin(a) * r) }, seg) } }
    /// Cylinder between two points
    func rod(_ a: F3, _ b: F3, _ r0: Float, _ r1: Float? = nil, _ seg: Int = 8) {
        let d = b - a, l = simd_length(d); if l < 1e-6 { return }
        with(T(a) * M44(simd_quatf(from: F3(0, 1, 0), to: d / l))) { lathe([F2(0, 0), F2(r0, 0), F2(r0, 0), F2(r1 ?? r0, l), F2(r1 ?? r0, l), F2(0, l)], seg) }
    }
    func tube(_ pts: [F3], _ r: (Int) -> Float, _ seg: Int = 8) { for i in 0..<pts.count - 1 { rod(pts[i], pts[i + 1], r(i), r(i + 1), seg) } }
    /// Height field y = h(x, z)
    func field(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ nx: Int, _ nz: Int, tint: ((F3) -> Void)? = nil, _ h: (Float, Float) -> Float) {
        let dx = (x1 - x0) / Float(nx), dz = (z1 - z0) / Float(nz); var y = [Float](repeating: 0, count: (nx + 3) * (nz + 3))
        for j in 0..<nz + 3 { for i in 0..<nx + 3 { y[j * (nx + 3) + i] = h(x0 + Float(i - 1) * dx, z0 + Float(j - 1) * dz) } }
        func p(_ i: Int, _ j: Int) -> (F3, F3) { let k = (j + 1) * (nx + 3) + i + 1; return (F3(x0 + Float(i) * dx, y[k], z0 + Float(j) * dz), F3((y[k - 1] - y[k + 1]) / dx, 2, (y[k - nx - 3] - y[k + nx + 3]) / dz)) }
        for j in 0..<nz { for i in 0..<nx { let a = p(i, j + 1), b = p(i + 1, j + 1), c = p(i + 1, j), d = p(i, j); for q in [a, b, c, a, c, d] { tint?(q.0); add(q.0, q.1) } } }
    }
    /// Flat cut-out of a polygon in the xy plane, thickness t along z
    func cutout(_ poly: [F2], _ t: Float) {
        var P = poly; var A: Float = 0; for i in 0..<P.count { let a = P[i], b = P[(i + 1) % P.count]; A += a.x * b.y - b.x * a.y }; if A < 0 { P.reverse() }
        var ix = Array(P.indices), guardN = 0
        func cr(_ a: F2, _ b: F2, _ c: F2) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        func face(_ a: F2, _ b: F2, _ c: F2) { let h = t / 2; for q in [a, b, c] { add(F3(q.x, q.y, h), F3(0, 0, 1)) }; for q in [c, b, a] { add(F3(q.x, q.y, -h), F3(0, 0, -1)) } }
        while ix.count > 3 && guardN < 20000 {
            var cut = false
            for k in ix.indices { guardN += 1
                let ia = ix[(k + ix.count - 1) % ix.count], ib = ix[k], ic = ix[(k + 1) % ix.count], a = P[ia], b = P[ib], c = P[ic]
                if cr(a, b, c) <= 1e-9 { continue }
                if ix.contains(where: { $0 != ia && $0 != ib && $0 != ic && cr(a, b, P[$0]) >= 0 && cr(b, c, P[$0]) >= 0 && cr(c, a, P[$0]) >= 0 }) { continue }
                face(a, b, c); ix.remove(at: k); cut = true; break
            }
            if !cut { ix.remove(at: 0) }
        }
        if ix.count == 3 { face(P[ix[0]], P[ix[1]], P[ix[2]]) }
        let m = mat; mat = m + 0.5                                                                      // .5: the raw cut edge
        for i in P.indices { let a = P[i], b = P[(i + 1) % P.count], h = t / 2; quad(F3(a.x, a.y, -h), F3(b.x, b.y, -h), F3(b.x, b.y, h), F3(a.x, a.y, h)) }
        mat = m
    }
}

/// Value noise and its fractal sum, for terrain
func vn2(_ x: Float, _ y: Float) -> Float { let i = floor(x), j = floor(y), u = x - i, v = y - j, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v); func q(_ p: Float, _ r: Float) -> Float { let s = sin(p * 127.1 + r * 311.7) * 43758.5453; return s - floor(s) }; return mix(mix(q(i, j), q(i + 1, j), a), mix(q(i, j + 1), q(i + 1, j + 1), a), b) }
func fb2(_ x: Float, _ y: Float, _ n: Int) -> Float { var s: Float = 0, a: Float = 0.5, p = x, q = y; for _ in 0..<n { s += a * vn2(p, q); let t = p * 1.6 + q * 1.2; q = q * 1.6 - p * 1.2 + 3.1; p = t; a *= 0.5 }; return s }

final class Group {
    let vb: MTLBuffer, count: Int, radius: Float; var inst: [Inst]; var shadow = true, mirror = true, on = true
    var glass = false                                     // drawn last, added as light by the scene's glass_fs
    var near: Float = -1e9                                // ...and those closer than this (for level-of-detail pairs)
    var low: Group?, lowAt: Float = 1e9; fileprivate var cap = 0   // a simpler mesh for instances past lowAt, for reflections and for the wide shadow map
    var rig: MTLBuffer?                                    // joints of a walking animal (Kit)
    let far: Float                                         // instances past this distance are skipped
    fileprivate var ib: [MTLBuffer?] = [nil, nil, nil]; fileprivate var nMain = 0, nMir = 0, nSh = (0, 0), off = (0, 0, 0, 0)
    /// Shares another group's mesh (fur shells, second material pass).
    init(sharing o: Group, far: Float) { rig = o.rig; vb = o.vb; count = o.count; radius = o.radius; inst = []; self.far = far; shadow = false; mirror = false }
    init(_ g: Gfx, _ m: Mesh, _ inst: [Inst], far: Float, shadow: Bool, mirror: Bool) {
        count = m.v.count; vb = g.device.makeBuffer(bytes: m.v, length: MemoryLayout<Vtx>.stride * max(1, count), options: .storageModeShared)!
        radius = m.v.reduce(0) { max($0, simd_length(F3($1.p.x, $1.p.y, $1.p.z))) }; self.inst = inst; self.far = far; self.shadow = shadow; self.mirror = mirror
    }
}

struct Spr { var a: F4, b: F4, c: F4 }                    // glow: a = centre+radius, b = (kind, age, seed, 0). streak: a = start+radius, b = end

final class Stage {
    let g: Gfx; var u = StageU(), groups: [Group] = [], f = FrameU()
    private let main: MTLRenderPipelineState, mirP: MTLRenderPipelineState, sh: MTLRenderPipelineState, skyP: MTLRenderPipelineState, skyM: MTLRenderPipelineState, half: MTLRenderPipelineState, comp: MTLRenderPipelineState
    var mirrorFX = false, mirExtra: ((MTLRenderCommandEncoder) -> Void)?          // sparks and a scene's own draws in the reflection too
    private var glowM: MTLRenderPipelineState!, boltM: MTLRenderPipelineState!, glassP: MTLRenderPipelineState?, glassM: MTLRenderPipelineState?
    var glows: [Spr] = [], bolts: [Spr] = []; private let glowP: MTLRenderPipelineState, boltP: MTLRenderPipelineState; private var sb: [MTLBuffer?] = [nil, nil, nil]
    let ds: MTLDepthStencilState, dsRead: MTLDepthStencilState, dsOff: MTLDepthStencilState, dsSh: MTLDepthStencilState
    private(set) var hdr: MTLTexture!, mir: MTLTexture, low: MTLTexture!, shadow: MTLTexture
    private var ms: MTLTexture!, dp: MTLTexture!, mdp: MTLTexture!, turn = 0
    var useMirror = false, shadowR: (Float, Float) = (30, 160), focus = F3(), shadowDepth: Float = 400

    private let noRig: MTLBuffer
    init(_ g: Gfx) throws {
        self.g = g; noRig = g.device.makeBuffer(length: 512, options: .storageModeShared)!; memset(noRig.contents(), 0, 512)
        main = try g.render("stage_vs", "stage_fs", depth: true, samples: 4); mirP = try g.render("stage_vs", "stage_fs", depth: true); skyP = try g.render("fsq_vs", "stage_sky", depth: true, samples: 4); skyM = try g.render("fsq_vs", "stage_sky", depth: true)
        func addP(_ v: String, _ fr: String) throws -> MTLRenderPipelineState { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = try g.function(v); d.fragmentFunction = try g.function(fr); let c = d.colorAttachments[0]!; c.pixelFormat = .rgba16Float; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one; d.depthAttachmentPixelFormat = .depth32Float; d.rasterSampleCount = 4; return try g.device.makeRenderPipelineState(descriptor: d) }
        glowP = try addP("spr_glow_vs", "spr_glow_fs"); boltP = try addP("spr_bolt_vs", "bolt_fs")
        half = try g.render("fsq_vs", "stage_half"); comp = try g.render("fsq_vs", "stage_comp")
        let p = MTLRenderPipelineDescriptor(); p.vertexFunction = try g.function("stage_shadow_vs"); p.depthAttachmentPixelFormat = .depth32Float; sh = try g.device.makeRenderPipelineState(descriptor: p)
        func d(_ c: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let x = MTLDepthStencilDescriptor(); x.depthCompareFunction = c; x.isDepthWriteEnabled = w; return g.device.makeDepthStencilState(descriptor: x)! }
        ds = d(.greater, true); dsRead = d(.greater, false); dsOff = d(.always, false); dsSh = d(.less, true)
        let t = MTLTextureDescriptor(); t.textureType = .type2DArray; t.pixelFormat = .depth32Float; t.arrayLength = 2; t.width = g.weak ? 1536 : 3072; t.height = t.width; t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private
        shadow = g.device.makeTexture(descriptor: t)!; mir = g.tex(4, 4)
        glowM = try pipe("spr_glow_vs", "spr_glow_fs", add: true, samples: 1); boltM = try pipe("spr_bolt_vs", "bolt_fs", add: true, samples: 1)
    }
    func glow(_ p: F3, _ r: Float, _ c: F3, kind: Float = 0, age: Float = 0, seed: Float = 0) { glows.append(Spr(a: F4(p, r), b: F4(kind, age, seed, 0), c: F4(simd_max(c, F3()), 0))) }
    func bolt(_ a: F3, _ b: F3, _ r: Float, _ c: F3) { bolts.append(Spr(a: F4(a, r), b: F4(b, 0), c: F4(simd_max(c, F3()), 0))) }
    @discardableResult func add(_ m: Mesh, _ i: [Inst] = [Inst(matrix_identity_float4x4)], far: Float = 1e9, shadow: Bool = true, mirror: Bool = true) -> Group { let q = Group(g, m, i, far: far, shadow: shadow, mirror: mirror); groups.append(q); return q }
    func useGlass() throws { glassP = try pipe("stage_vs", "glass_fs", add: true); glassM = try pipe("stage_vs", "glass_fs", add: true, samples: 1) }
    /// Pipelines for a scene's own draws inside the main pass (additive keeps the distance channel intact).
    func pipe(_ vs: String, _ fs: String, add: Bool = false, samples: Int = 4) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor(); d.vertexFunction = try g.function(vs); d.fragmentFunction = try g.function(fs); let c = d.colorAttachments[0]!; c.pixelFormat = .rgba16Float
        if add { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one }
        d.depthAttachmentPixelFormat = .depth32Float; d.rasterSampleCount = samples; return try g.device.makeRenderPipelineState(descriptor: d)
    }
    private func cascade(_ r: Float) -> M44 {
        let s = simd_normalize(F3(u.sun.x, u.sun.y, u.sun.z)), up = abs(s.y) > 0.95 ? F3(1, 0, 0) : F3(0, 1, 0), a = simd_normalize(simd_cross(up, s)), b = simd_cross(s, a)
        let px = 2 * r / Float(shadow.width), cx = (dot(focus, a) / px).rounded() * px, cy = (dot(focus, b) / px).rounded() * px, cz = dot(focus, s)   // snapped to texels so edges don't crawl
        return M44(rows: [F4(a / r, -cx / r), F4(b / r, -cy / r), F4(-s / shadowDepth, 0.5 + cz / shadowDepth), F4(0, 0, 0, 1)])
    }
    private func planes(_ m: M44) -> [F4] { let r = m.transpose, a = r.columns; return [a.3 + a.0, a.3 - a.0, a.3 + a.1, a.3 - a.1].map { $0 / simd_length(F3($0.x, $0.y, $0.z)) } }

    func render(_ cmd: MTLCommandBuffer, _ out: MTLTexture, _ frame: FrameU, _ extra: ((MTLRenderCommandEncoder) -> Void)? = nil) {
        f = frame; let w = out.width, h = out.height
        if hdr?.width != w || hdr?.height != h { hdr = g.tex(w, h); ms = g.tex(w, h, .rgba16Float, .renderTarget, samples: 4); dp = g.depth(w, h, samples: 4); low = g.tex(w / 2, h / 2); mir = g.tex(useMirror ? w / 2 : 4, useMirror ? h / 2 : 4); mdp = g.depth(mir.width, mir.height) }
        u.lvp0 = cascade(shadowR.0); u.lvp1 = cascade(shadowR.1)
        // the mirrored camera sees the world reflected about y = misc.y
        var fm = f; if useMirror { let y = u.misc.y, M = M44(rows: [F4(1, 0, 0, 0), F4(0, -1, 0, 2 * y), F4(0, 0, 1, 0), F4(0, 0, 0, 1)]); fm.vp = f.vp * M; fm.ivp = fm.vp.inverse; fm.eye.y = 2 * y - f.eye.y; fm.right.y *= -1; fm.up.y *= -1; fm.fwd.y *= -1; fm.res = F2(Float(mir.width), Float(mir.height)) }
        turn = (turn + 1) % 3; let pm = planes(f.vp), pr = planes(fm.vp), ps = [planes(u.lvp0), planes(u.lvp1)], eye = F3(f.eye.x, f.eye.y, f.eye.z)
        for q in groups { q.nMain = 0; q.nMir = 0; q.nSh = (0, 0) }
        for q in groups where q.on && !q.inst.isEmpty {
            let n = q.inst.count, need = MemoryLayout<Inst>.stride * n * 4, lo = q.low ?? q
            for z in q.low == nil ? [q] : [q, lo] { z.cap = n; if (z.ib[turn]?.length ?? 0) < need { z.ib[turn] = g.device.makeBuffer(length: need, options: .storageModeShared) } }
            let b = q.ib[turn]!.contents().bindMemory(to: Inst.self, capacity: n * 4), bl = lo.ib[turn]!.contents().bindMemory(to: Inst.self, capacity: n * 4); var k0 = 0, k1 = 0, k2 = 0, k3 = 0, kl = 0
            for i in q.inst {
                let c = F3(i.m.columns.3.x, i.m.columns.3.y, i.m.columns.3.z), sc = max(simd_length(i.m.columns.0), max(simd_length(i.m.columns.1), simd_length(i.m.columns.2))), r = q.radius * sc
                func vis(_ p: [F4]) -> Bool { for a in p where a.x * c.x + a.y * c.y + a.z * c.z + a.w < -r { return false }; return true }
                let d = simd_length(c - eye) - r; if d > q.far || d <= q.near { continue }
                if vis(pm) { if d > q.lowAt { bl[kl] = i; kl += 1 } else { b[k0] = i; k0 += 1 } }
                if useMirror && q.mirror && vis(pr) { bl[n + k1] = i; k1 += 1 }
                if q.shadow { if vis(ps[0]) { b[2 * n + k2] = i; k2 += 1 }; if vis(ps[1]) { bl[3 * n + k3] = i; k3 += 1 } }
            }
            q.nMain = k0; q.nSh.0 = k2; if lo !== q { lo.nMain = kl }; lo.nMir = k1; lo.nSh.1 = k3
        }
        let all = glows + bolts
        if !all.isEmpty { let len = MemoryLayout<Spr>.stride * all.count; if (sb[turn]?.length ?? 0) < len { sb[turn] = g.device.makeBuffer(length: len * 2, options: .storageModeShared) }; sb[turn]!.contents().copyMemory(from: all, byteCount: len) }
        func sprites(_ e: MTLRenderCommandEncoder, _ gp: MTLRenderPipelineState, _ bp: MTLRenderPipelineState) { if all.isEmpty { return }; e.setVertexBuffer(sb[turn]!, offset: 0, index: 2)
            if !glows.isEmpty { e.tris(gp, dsRead, 6, glows.count) }
            if !bolts.isEmpty { e.setVertexBufferOffset(MemoryLayout<Spr>.stride * glows.count, index: 2); e.tris(bp, dsRead, 6, bolts.count) } }
        let st = MemoryLayout<Inst>.stride
        func each(_ e: MTLRenderCommandEncoder, _ slot: Int, _ n: (Group) -> Int) { for q in groups { let c = n(q); if c == 0 { continue }; e.setVertexBuffer(q.rig ?? noRig, offset: 0, index: 5); e.setVertexBuffer(q.vb, offset: 0, index: 2); e.setVertexBuffer(q.ib[turn]!, offset: slot * q.cap * st, index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: q.count, instanceCount: c) } }
        for i in 0..<2 {
            let d = MTLRenderPassDescriptor(); d.depthAttachment.texture = shadow; d.depthAttachment.slice = i; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .store
            guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
            e.setRenderPipelineState(sh); e.setDepthStencilState(dsSh); e.setDepthClipMode(.clamp); e.setDepthBias(2, slopeScale: 2.2, clamp: 0.01); e.uni(f, 0); e.uni(u, 1); e.uni(Int32(i), 4)
            each(e, 2 + i) { i == 0 ? $0.nSh.0 : $0.nSh.1 }; e.endEncoding()
        }
        if useMirror {
            var um = u; um.misc.w = 1
            let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = mir; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .store; d.depthAttachment.texture = mdp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
            guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
            e.uni(fm, 0); e.uni(um, 1); e.setFragmentTexture(shadow, index: 0); e.setRenderPipelineState(skyM); e.setDepthStencilState(dsOff); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setRenderPipelineState(mirP); e.setDepthStencilState(ds); each(e, 1) { $0.glass ? 0 : $0.nMir }; mirExtra?(e); if let p = glassM { e.setRenderPipelineState(p); e.setDepthStencilState(dsRead); each(e, 1) { $0.glass ? $0.nMir : 0 } }; if mirrorFX { sprites(e, glowM, boltM) }; e.endEncoding()
        }
        let d = MTLRenderPassDescriptor(), c = d.colorAttachments[0]!
        c.texture = ms; c.resolveTexture = hdr; c.loadAction = .dontCare; c.storeAction = .multisampleResolve
        d.depthAttachment.texture = dp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
        e.uni(f, 0); e.uni(u, 1); e.setFragmentTexture(shadow, index: 0); e.setFragmentTexture(mir, index: 1)
        e.setRenderPipelineState(skyP); e.setDepthStencilState(dsOff); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.setRenderPipelineState(main); e.setDepthStencilState(ds); each(e, 0) { $0.glass ? 0 : $0.nMain }
        extra?(e); if let p = glassP { e.setRenderPipelineState(p); e.setDepthStencilState(dsRead); each(e, 0) { $0.glass ? $0.nMain : 0 } }
        sprites(e, glowP, boltP)
        glows.removeAll(keepingCapacity: true); bolts.removeAll(keepingCapacity: true); e.endEncoding()
        g.full(cmd, half, low) { e in e.uni(f, 0); e.uni(u, 1); e.setFragmentTexture(shadow, index: 0); e.setFragmentTexture(hdr, index: 1) }
        g.full(cmd, comp, out) { e in e.uni(f, 0); e.uni(u, 1); e.setFragmentTexture(hdr, index: 0); e.setFragmentTexture(low, index: 1) }
    }
}
extension MTLRenderCommandEncoder { func tris(_ p: MTLRenderPipelineState, _ d: MTLDepthStencilState, _ n: Int, _ i: Int = 1) { setRenderPipelineState(p); setDepthStencilState(d); drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: n, instanceCount: i) } }
extension SIMD4 where Scalar == Float { var v3: F3 { F3(x, y, z) } }
