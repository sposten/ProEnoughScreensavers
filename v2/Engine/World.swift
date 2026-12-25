// World: the renderer behind the round-five savers. Models come from Blender (Models5/*.mdl) with skeletons; every frame the scene is described
// twice, now and one frame earlier, so all motion has a true velocity for the shutter. Shaders: world.metal.
import Foundation
import Metal
import simd

struct WI { var m: M44, q: M44, a: F4, k: SIMD4<Int32> }
struct LampU { var p = F4(), c = F4(), d = F4(0, -1, 0, -2) }
struct WU {
    var sm = (matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4), pvp = matrix_identity_float4x4
    var sun = F4(0.4, 0.8, 0.3, 1), sunCol = F4(3, 2.6, 2.1, 0), skyT = F4(0.2, 0.4, 0.9, 0), skyH = F4(0.7, 0.8, 1, 0), gnd = F4(0.2, 0.18, 0.15, 0)
    var fog = F4(0.002, 0.02, 0, 0.6), fogCol = F4(0.6, 0.7, 0.9, 200), misc = F4(0, 0, 0.5, 0), dof = F4(10, 0, 0, 0), mb = F4(0.5, 0.4, 0, 0), med = F4(0, 24, 0, 0), w0 = F4(), w1 = F4(), w2 = F4(), w3 = F4(0.3, 0.2, 0.1, 0)
}
typealias Q = simd_quatf
func q(_ a: Float, _ x: F3) -> Q { Q(angle: a, axis: simd_normalize(x)) }
func qx(_ a: Float) -> Q { Q(angle: a, axis: F3(1, 0, 0)) }; func qy(_ a: Float) -> Q { Q(angle: a, axis: F3(0, 1, 0)) }; func qz(_ a: Float) -> Q { Q(angle: a, axis: F3(0, 0, 1)) }
extension simd_float4x4 { var pos: F3 { columns.3.v3 }; var rot3: simd_float3x3 { simd_float3x3(columns.0.v3, columns.1.v3, columns.2.v3) }; func pt(_ p: F3) -> F3 { (self * F4(p, 1)).v3 }; func dir(_ d: F3) -> F3 { (self * F4(d, 0)).v3 }
    init(_ r: simd_float3x3, _ p: F3) { self.init(columns: (F4(r.columns.0, 0), F4(r.columns.1, 0), F4(r.columns.2, 0), F4(p, 1))) } }
func basis(_ f: F3, _ u: F3) -> simd_float3x3 { let a = simd_normalize(f); var c = simd_cross(a, u); if simd_length(c) < 1e-5 { c = simd_cross(a, F3(0.3, 0.1, 0.9)) }; c = simd_normalize(c); return simd_float3x3(a, simd_cross(c, a), c) }
/// The turn that takes direction a (with side b) to c (with side d)
func turn(_ a: F3, _ b: F3, _ c: F3, _ d: F3) -> simd_float3x3 { basis(c, d) * basis(a, b).transpose }
func nlerp(_ a: F3, _ b: F3, _ k: Float) -> F3 { simd_normalize(mix(a, b, k)) }
func bez(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ t: Float) -> F3 { let u = 1 - t; let p = a * (u * u * u) + b * (3 * u * u * t); return p + c * (3 * u * t * t) + d * (t * t * t) }
/// Smooth noise in -1...1 with continuous speed; for hand-held cameras and idle sway
func wob(_ t: Float, _ s: Float) -> Float { let i = floor(t), f = t - i, k = f * f * f * (f * (f * 6 - 15) + 10); return mix(hash1(i * 1.7 + s * 31.3), hash1((i + 1) * 1.7 + s * 31.3), k) * 2 - 1 }

// ---------------------------------------------------------------- models
final class RModel {
    struct Lod { let vb: MTLBuffer, ib: MTLBuffer, n: Int }
    var lods: [Lod] = [], radius: Float = 1, lo = F3(), hi = F3(), names: [String] = [], parent: [Int] = [], bind: [F3] = [], index: [String: Int] = [:]
    var glass = false, shadow = true, lodAt: [Float] = [9, 30], far: Float = 1e9            // distances in radii
    fileprivate var cur: [WI] = [], old: [WI] = []
    func b(_ n: String) -> Int { guard let i = index[n] else { fatalError("no bone \(n) in \(names)") }; return i }
}
/// Joint angles over a model's skeleton. Every joint's rest frame is the model's own (-z ahead, y up, x right), so a turn about x always bends forward or back.
struct Pose {
    let m: RModel; var r: [Q], off: [F3], g: [M44], scale: [Float]
    init(_ m: RModel) { self.m = m; let n = m.names.count; r = Array(repeating: Q(ix: 0, iy: 0, iz: 0, r: 1), count: n); off = Array(repeating: F3(), count: n); g = Array(repeating: matrix_identity_float4x4, count: n); scale = Array(repeating: 1, count: n) }
    subscript(_ n: String) -> Q { get { r[m.b(n)] } set { r[m.b(n)] = newValue } }
    mutating func local(_ i: Int) { let p = m.parent[i], o = m.bind[i] - (p < 0 ? F3() : m.bind[p]) + off[i]; var l = M44(r[i]); l.columns.3 = F4(o, 1); if scale[i] != 1 { l.columns.0 *= scale[i]; l.columns.1 *= scale[i]; l.columns.2 *= scale[i] }; g[i] = p < 0 ? l : g[p] * l }
    mutating func solve() { for i in g.indices { local(i) } }
    func child(_ i: Int, of a: Int) -> Bool { var j = i; while j >= 0 { if j == a { return true }; j = m.parent[j] }; return false }
    mutating func refresh(below a: Int) { for i in (a + 1)..<max(a + 1, g.count) where child(i, of: a) { local(i) } }
    /// Two-bone reach: puts joint c at `to` (model space), bending b towards `pole`. end: orientation of c in model space.
    mutating func reach(_ a: Int, _ b: Int, _ c: Int, _ to: F3, _ pole: F3, end: simd_float3x3? = nil, poleRest: F3) {
        let H = g[a].pos, l1 = simd_length(m.bind[b] - m.bind[a]), l2 = simd_length(m.bind[c] - m.bind[b]); var d = to - H; let L = simd_length(d); if L < 1e-5 { return }; d /= L
        let soft = (l1 + l2) * 0.995, dd = min(max(L, abs(l1 - l2) * 1.02 + 1e-4), soft), x = (l1 * l1 - l2 * l2 + dd * dd) / (2 * dd), h = (max(0, l1 * l1 - x * x)).squareRoot(); var pl = pole - d * dot(pole, d); if simd_length(pl) < 1e-4 { pl = F3(0, 1, 0) - d * d.y }; pl = simd_normalize(pl)
        let K = H + d * x + pl * h, E = H + d * dd, r1 = turn(m.bind[b] - m.bind[a], poleRest, K - H, pl), r2 = turn(m.bind[c] - m.bind[b], poleRest, E - K, pl)
        g[a] = M44(r1, H); g[b] = M44(r2, K); g[c] = M44(end ?? r2, E)
        for i in (a + 1)..<g.count where i != b && i != c && child(i, of: a) { local(i) }
    }
    /// Bends a chain of joints so it runs along points (model space): tails, necks, tentacles.
    mutating func lay(_ chain: [Int], _ pts: [F3], up: F3 = F3(0, 1, 0)) { for (k, i) in chain.enumerated() { let n = min(k + 1, pts.count - 1), a = pts[min(k, pts.count - 1)], b = k + 1 < pts.count ? pts[n] : a + (a - pts[max(0, pts.count - 2)]); let rest = k + 1 < chain.count ? m.bind[chain[k + 1]] - m.bind[i] : m.bind[i] - m.bind[chain[max(0, k - 1)]]; g[i] = M44(turn(rest, F3(0, 1, 0), b - a, up), a) } ; if let f = chain.first { for i in (f + 1)..<max(f + 1, g.count) where !chain.contains(i) && child(i, of: f) { local(i) } } }
}

/// Things that never move, cut into cells so only what is in view is drawn.
final class Field { fileprivate struct Cell { var at: Int, n: Int, c: F3, r: Float }; fileprivate let m: RModel, ib: MTLBuffer; fileprivate var cells: [Cell] = []; var shadow = true
    fileprivate init(_ m: RModel, _ b: MTLBuffer) { self.m = m; ib = b } }

final class World {
    let g: Gfx; var u = WU(), f = FrameU(), lamps: [LampU] = [], spot: (F3, F3, Float, Float)?     // eye, direction, half angle, reach: the shadowed lamp
    var radii: (Float, Float, Float) = (18, 70, 300), focus = F3(), depth: Float = 900, pass = 1, prevFrame = FrameU(), envInside = false
    private var models: [RModel] = [], shown: [Field] = [], bones: [F4] = [], puffs: [Puff] = [], glows: [Spr] = [], bolts: [Spr] = []
    struct Puff { var a: F4, b: F4, c: F4, d: F4 }
    private let main: MTLRenderPipelineState, glassP: MTLRenderPipelineState, sky: MTLRenderPipelineState, sh: MTLRenderPipelineState, env: MTLRenderPipelineState, half: MTLRenderPipelineState, comp: MTLRenderPipelineState, lens: MTLRenderPipelineState, puffP: MTLRenderPipelineState, glowP: MTLRenderPipelineState, boltP: MTLRenderPipelineState
    private let ds: MTLDepthStencilState, dsRead: MTLDepthStencilState, dsOff: MTLDepthStencilState, dsSh: MTLDepthStencilState, shadow: MTLTexture, envT: MTLTexture, det: MTLTexture, vol: MTLTexture
    private var hdr: MTLTexture!, velo: MTLTexture!, ms: MTLTexture!, msv: MTLTexture!, dp: MTLTexture!, hv: MTLTexture!, ha: MTLTexture!, pt: MTLTexture!, ct: MTLTexture!, turnN = 0, bufs: [[MTLBuffer?]] = [[nil, nil, nil], [nil, nil, nil], [nil, nil, nil]]
    var tris = 0

    init(_ g: Gfx) throws {
        self.g = g
        func mrt(_ v: String, _ fr: String, blend: Bool = false) throws -> MTLRenderPipelineState { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = try g.function(v); d.fragmentFunction = try g.function(fr); let c = d.colorAttachments[0]!; c.pixelFormat = .rgba16Float; d.colorAttachments[1].pixelFormat = .rg16Float; if blend { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one; d.colorAttachments[1].writeMask = [] }; d.depthAttachmentPixelFormat = .depth32Float; d.rasterSampleCount = 4; return try g.device.makeRenderPipelineState(descriptor: d) }
        main = try mrt("world_vs", "world_fs"); glassP = try mrt("world_vs", "world_glass_fs", blend: true); sky = try mrt("fsq_vs", "world_sky"); env = try g.render("fsq_vs", "world_env"); comp = try g.render("fsq_vs", "world_comp"); lens = try g.render("fsq_vs", "world_lens")
        let p = MTLRenderPipelineDescriptor(); p.vertexFunction = try g.function("world_shadow_vs"); p.depthAttachmentPixelFormat = .depth32Float; sh = try g.device.makeRenderPipelineState(descriptor: p)
        let h = MTLRenderPipelineDescriptor(); h.vertexFunction = try g.function("fsq_vs"); h.fragmentFunction = try g.function("world_half"); h.colorAttachments[0].pixelFormat = .rgba16Float; h.colorAttachments[1].pixelFormat = .r16Float; half = try g.device.makeRenderPipelineState(descriptor: h)
        func bl(_ v: String, _ fr: String, over: Bool) throws -> MTLRenderPipelineState { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = try g.function(v); d.fragmentFunction = try g.function(fr); let c = d.colorAttachments[0]!; c.pixelFormat = .rgba16Float; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = over ? .oneMinusSourceAlpha : .one; c.sourceAlphaBlendFactor = over ? .one : .zero; c.destinationAlphaBlendFactor = over ? .oneMinusSourceAlpha : .one; return try g.device.makeRenderPipelineState(descriptor: d) }
        puffP = try bl("puff_vs", "puff_fs", over: true); glowP = try bl("wglow_vs", "wglow_fs", over: false); boltP = try bl("wbolt_vs", "wbolt_fs", over: false)
        func d(_ c: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let x = MTLDepthStencilDescriptor(); x.depthCompareFunction = c; x.isDepthWriteEnabled = w; return g.device.makeDepthStencilState(descriptor: x)! }
        ds = d(.greater, true); dsRead = d(.greater, false); dsOff = d(.always, false); dsSh = d(.less, true)
        let t = MTLTextureDescriptor(); t.textureType = .type2DArray; t.pixelFormat = .depth32Float; t.arrayLength = 4; t.width = g.weak ? 1280 : 2560; t.height = t.width; t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private; shadow = g.device.makeTexture(descriptor: t)!
        envT = g.tex(256, 128, mips: true)
        let e = MTLTextureDescriptor(); e.textureType = .type2DArray; e.pixelFormat = .rgba16Float; let dn = g.weak ? 512 : 1024; e.width = dn; e.height = dn; e.arrayLength = 16; e.mipmapLevelCount = 9; e.usage = [.shaderRead, .shaderWrite]; e.storageMode = .private; det = g.device.makeTexture(descriptor: e)!
        let v = MTLTextureDescriptor(); v.textureType = .type3D; v.pixelFormat = .r8Unorm; v.width = 128; v.height = 128; v.depth = 128; v.usage = [.shaderRead, .shaderWrite]; v.storageMode = .private; vol = g.device.makeTexture(descriptor: v)!
        let cmd = g.queue.makeCommandBuffer()!; g.run(cmd, try g.compute("dt_make"), MTLSize(width: dn, height: dn, depth: 16)) { $0.setTexture(det, index: 0) }; g.run(cmd, try g.compute("vol_make"), MTLSize(width: 128, height: 128, depth: 128)) { $0.setTexture(vol, index: 0) }
        let b = cmd.makeBlitCommandEncoder()!; b.generateMipmaps(for: det); b.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()
    }
    // ---- loading
    func model(_ name: String) throws -> RModel {
        let url = g.resources.appendingPathComponent(name + ".mdl"), raw = try Data(contentsOf: url), hn = raw.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        guard let j = try JSONSerialization.jsonObject(with: raw.subdata(in: 4..<4 + hn)) as? [String: Any], let L = j["lods"] as? [[Int]] else { throw SaverError.msg("bad model " + name) }
        let d = try (raw.subdata(in: 4 + hn..<raw.count) as NSData).decompressed(using: .zlib) as Data, m = RModel(); func v3(_ a: Any?) -> F3 { let q = (a as? [NSNumber] ?? [0, 0, 0]).map { $0.floatValue }; return F3(q[0], q[1], q[2]) }
        for b in j["bones"] as? [[Any]] ?? [] { m.index[b[0] as! String] = m.names.count; m.names.append(b[0] as! String); m.parent.append((b[1] as! NSNumber).intValue); m.bind.append(v3(b[2])) }
        m.radius = (j["r"] as! NSNumber).floatValue; m.lo = v3(j["lo"]); m.hi = v3(j["hi"]); var o = 0
        d.withUnsafeBytes { p in for l in L { let nv = l[0] * 32, ni = l[1] * 4; m.lods.append(.init(vb: g.device.makeBuffer(bytes: p.baseAddress! + o, length: nv, options: .storageModeShared)!, ib: g.device.makeBuffer(bytes: p.baseAddress! + o + nv, length: ni, options: .storageModeShared)!, n: l[1])); o += nv + ni } }
        models.append(m); return m
    }
    static func enc(_ c: Float) -> UInt8 { let x = min(max(c, 0), 1); return UInt8((x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5) }
    static func oct(_ n: F3) -> UInt32 { let s = abs(n.x) + abs(n.y) + abs(n.z); var a = n.x / s, b = n.y / s; if n.z < 0 { let x = (1 - abs(b)) * (a >= 0 ? 1 : -1), y = (1 - abs(a)) * (b >= 0 ? 1 : -1); a = x; b = y }; return UInt32((a * 0.5 + 0.5) * 65535 + 0.5) | UInt32((b * 0.5 + 0.5) * 65535 + 0.5) << 16 }
    private func pack(_ v: Vtx, _ p: UnsafeMutableRawPointer) { p.storeBytes(of: v.p.x, as: Float.self); (p + 4).storeBytes(of: v.p.y, as: Float.self); (p + 8).storeBytes(of: v.p.z, as: Float.self); (p + 12).storeBytes(of: World.oct(v.n.v3), as: UInt32.self); let b = (p + 16).assumingMemoryBound(to: UInt8.self); b[0] = World.enc(v.c.x); b[1] = World.enc(v.c.y); b[2] = World.enc(v.c.z); b[3] = v.c.w <= 0 ? 255 : UInt8(min(v.c.w, 1) * 255); b[4] = UInt8(v.p.w); b[5] = 128; b[6] = 255; b[7] = UInt8(min(max(v.n.w, 0), 1) * 255); for i in 8..<16 { b[i] = 0 }; b[12] = 255 }
    /// A model from triangles built in Swift. paint(r, g, b, material, ex: extra, w: cover for glass)
    func model(_ m: Mesh, low: Mesh? = nil) -> RModel { let r = RModel(); for q in [m] + (low.map { [$0] } ?? []) { let n = q.v.count, vb = g.device.makeBuffer(length: max(1, n) * 32, options: .storageModeShared)!; for (i, v) in q.v.enumerated() { pack(v, vb.contents() + i * 32) }; var ix = (0..<UInt32(n)).map { $0 }; if ix.isEmpty { ix = [0] }; r.lods.append(.init(vb: vb, ib: g.device.makeBuffer(bytes: ix, length: ix.count * 4, options: .storageModeShared)!, n: n)) }; bound(r, m.v.map { $0.p.v3 }); models.append(r); return r }
    private func bound(_ r: RModel, _ p: [F3]) { r.lo = p.reduce(F3(repeating: 1e9), simd_min); r.hi = p.reduce(F3(repeating: -1e9), simd_max); r.radius = max(1e-3, p.reduce(0) { max($0, simd_length_squared($1)) }.squareRoot()) }
    func scatter(_ m: RModel, _ at: [M44], cell: Float = 40, _ a: ((Int) -> F4)? = nil) -> Field {
        var by: [SIMD2<Int32>: [Int]] = [:]; for (i, x) in at.enumerated() { by[SIMD2(Int32(floor(x.pos.x / cell)), Int32(floor(x.pos.z / cell))), default: []].append(i) }
        let b = g.device.makeBuffer(length: max(1, at.count) * MemoryLayout<WI>.stride, options: .storageModeShared)!, p = b.contents().bindMemory(to: WI.self, capacity: max(1, at.count)), fl = Field(m, b); var n = 0
        for k in by.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) { let ids = by[k]!, c = ids.reduce(F3()) { $0 + at[$1].pos } / Float(ids.count); var r: Float = 0; for i in ids { p[n + 0] = WI(m: at[i], q: at[i], a: a?(i) ?? F4(hash1(Float(i)), 0, 0, 0), k: SIMD4(-1, -1, 0, 0)); n += 1; r = max(r, simd_length(at[i].pos - c) + m.radius * max(simd_length(at[i].columns.0), max(simd_length(at[i].columns.1), simd_length(at[i].columns.2)))) }; fl.cells.append(.init(at: n - ids.count, n: ids.count, c: c, r: r)) }
        return fl
    }
    /// Ground from a height function, in tiles with a coarse version for the distance.
    func ground(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, step s: Float, tile: Int = 32, _ h: (Float, Float) -> Float, _ c: (F3, F3) -> (F3, Float, Float)) -> [Field] {   // c: position, normal -> colour, material, extra
        let tile = (tile + 3) / 4 * 4; var out: [Field] = []; let nx = Int(((x1 - x0) / s / Float(tile)).rounded(.up)), nz = Int(((z1 - z0) / s / Float(tile)).rounded(.up)), W = nx * tile + 3, H = nz * tile + 3; var y = [Float](repeating: 0, count: W * H); for j in 0..<H { for i in 0..<W { y[j * W + i] = h(x0 + Float(i - 1) * s, z0 + Float(j - 1) * s) } }
        for tz in 0..<nz { for tx in 0..<nx { let r = RModel(); var P: [F3] = []; let ox = x0 + (Float(tx) + 0.5) * Float(tile) * s, oz = z0 + (Float(tz) + 0.5) * Float(tile) * s
            for st in [1, 4] { let n = tile / st, w = n + 3, vb = g.device.makeBuffer(length: w * w * 32, options: .storageModeShared)!; var ix: [UInt32] = []
                for j in 0..<w { for i in 0..<w { let ii = min(max(i - 1, 0), n) * st, jj = min(max(j - 1, 0), n) * st, k = (tz * tile + jj + 1) * W + tx * tile + ii + 1, edge = i == 0 || j == 0 || i == w - 1 || j == w - 1; let p = F3(x0 + Float(tx * tile + ii) * s, y[k], z0 + Float(tz * tile + jj) * s), nn = simd_normalize(F3(y[k - 1] - y[k + 1], 2 * s, y[k - W] - y[k + W])), q = c(p, nn); let l = F3(p.x - ox, p.y - (edge ? s * 2.5 : 0), p.z - oz); if st == 1 { P.append(l) }; pack(Vtx(p: F4(l, q.1), n: F4(nn, q.2), c: F4(q.0, 0)), vb.contents() + (j * w + i) * 32) } }
                for j in 0..<w - 1 { for i in 0..<w - 1 { let a = UInt32(j * w + i), b = a + 1, cc = a + UInt32(w), d = cc + 1; ix += (i + j) % 2 == 0 ? [a, cc, b, b, cc, d] : [a, cc, d, a, d, b] } }; r.lods.append(.init(vb: vb, ib: g.device.makeBuffer(bytes: ix, length: ix.count * 4, options: .storageModeShared)!, n: ix.count)) }
            bound(r, P); r.lodAt = [2.6]; models.append(r); out.append(scatter(r, [T(ox, 0, oz)], cell: 1e6)) } }
        return out
    }
    // ---- one frame
    func put(_ m: RModel, _ x: M44, a: F4 = F4(), mat: Int = 0, pose: Pose? = nil) {
        var k = Int32(-1); if let p = pose { k = Int32(bones.count / 3); for (i, q) in p.g.enumerated() { let s = q * T(-m.bind[i]), t = s.transpose; bones.append(t.columns.0); bones.append(t.columns.1); bones.append(t.columns.2) } }
        let i = WI(m: x, q: x, a: a, k: SIMD4(k, k, Int32(mat), 0)); if pass == 0 { m.old.append(i) } else { m.cur.append(i) }
    }
    func show(_ f: Field) { if pass == 1 { shown.append(f) } }; func show(_ f: [Field]) { if pass == 1 { shown += f } }
    func glow(_ p: F3, _ r: Float, _ c: F3) { if pass == 1 { glows.append(Spr(a: F4(p, r), b: F4(), c: F4(simd_max(c, F3()), 0))) } }
    func bolt(_ a: F3, _ b: F3, _ r: Float, _ c: F3) { if pass == 1 { bolts.append(Spr(a: F4(a, r), b: F4(b, 0), c: F4(simd_max(c, F3()), 0))) } }
    /// kind 0 smoke or dust, 1 a solid clod, 2 fire that turns to smoke. age 0...1.
    func puff(_ p: F3, _ r: Float, _ c: F3, _ alpha: Float, kind: Int = 0, seed: Float = 0, spin: Float = 0, age: Float = 0, stretch: F3 = F3()) { if pass == 1 && alpha > 0.004 && r > 0 { puffs.append(Puff(a: F4(p, r), b: F4(Float(kind), seed, spin, age), c: F4(c, min(alpha, 1)), d: F4(stretch, 0))) } }
    func lamp(_ p: F3, _ r: Float, _ c: F3, size: Float = 1, dir: F3? = nil, cone: Float = 0.8) { if pass == 1 && lamps.count < 32 { lamps.append(LampU(p: F4(p, r), c: F4(c, size), d: dir.map { F4(simd_normalize($0), cos(cone)) } ?? F4(0, -1, 0, -2))) } }
    func begin(_ p: Int) { pass = p; if p == 0 { for m in models { m.cur.removeAll(keepingCapacity: true); m.old.removeAll(keepingCapacity: true) }; shown.removeAll(keepingCapacity: true); bones.removeAll(keepingCapacity: true); puffs.removeAll(keepingCapacity: true); glows.removeAll(keepingCapacity: true); bolts.removeAll(keepingCapacity: true); lamps.removeAll(keepingCapacity: true); spot = nil } }
    private func cascade(_ r: Float) -> M44 { let s = simd_normalize(u.sun.v3), up = abs(s.y) > 0.95 ? F3(1, 0, 0) : F3(0, 1, 0), a = simd_normalize(simd_cross(up, s)), b = simd_cross(s, a), px = 2 * r / Float(shadow.width), cx = (dot(focus, a) / px).rounded() * px, cy = (dot(focus, b) / px).rounded() * px, cz = dot(focus, s); return M44(rows: [F4(a / r, -cx / r), F4(b / r, -cy / r), F4(-s / depth, 0.5 + cz / depth), F4(0, 0, 0, 1)]) }
    private func planes(_ m: M44) -> [F4] { let a = m.transpose.columns; return [a.3 + a.0, a.3 - a.0, a.3 + a.1, a.3 - a.1].map { $0 / max(1e-9, simd_length($0.v3)) } }
    private func buffer(_ k: Int, _ n: Int) -> MTLBuffer { if (bufs[k][turnN]?.length ?? 0) < n { bufs[k][turnN] = g.device.makeBuffer(length: n * 3 / 2 + 4096, options: .storageModeShared) }; return bufs[k][turnN]! }

    func render(_ cmd: MTLCommandBuffer, _ out: MTLTexture) {
        let w = out.width, h = out.height; turnN = (turnN + 1) % 3
        if hdr?.width != w || hdr?.height != h { hdr = g.tex(w, h); velo = g.tex(w, h, .rg16Float); ms = g.tex(w, h, .rgba16Float, .renderTarget, samples: 4); msv = g.tex(w, h, .rg16Float, .renderTarget, samples: 4); dp = g.depth(w, h, samples: 4); hv = g.tex(w / 2, h / 2); ha = g.tex(w / 2, h / 2, .r16Float); pt = g.tex(w / 2, h / 2); ct = g.tex(w, h) }
        f.res = F2(Float(w), Float(h)); u.pvp = prevFrame.vp; u.sun = F4(simd_normalize(u.sun.v3), 1); u.sm.0 = cascade(radii.0); u.sm.1 = cascade(radii.1); u.sm.2 = cascade(radii.2); u.misc.x = Float(lamps.count); u.misc.y = spot == nil ? 0 : 1
        if let s = spot, let i = lamps.indices.min(by: { simd_length(lamps[$0].p.v3 - s.0) < simd_length(lamps[$1].p.v3 - s.0) }) { lamps.swapAt(0, i) }        // the shadowed lamp comes first
        if let s = spot { let fw = simd_normalize(s.1), r = simd_normalize(simd_cross(fw, abs(fw.y) > 0.95 ? F3(1, 0, 0) : F3(0, 1, 0))), v = simd_cross(r, fw), k = tan(s.2), n: Float = 0.15, z = s.3; let V = M44(rows: [F4(r, -dot(r, s.0)), F4(v, -dot(v, s.0)), F4(fw, -dot(fw, s.0)), F4(0, 0, 0, 1)]); u.sm.3 = M44(rows: [F4(1 / k, 0, 0, 0), F4(0, 1 / k, 0, 0), F4(0, 0, z / (z - n), -z * n / (z - n)), F4(0, 0, 1, 0)]) * V }
        let eye = f.eye.v3, P = [planes(f.vp), planes(u.sm.0), planes(u.sm.1), planes(u.sm.2), planes(u.sm.3)], sunOn = u.sunCol.x + u.sunCol.y + u.sunCol.z > 0.001, st = MemoryLayout<WI>.stride
        struct Draw { var m: RModel, l: Int, b: MTLBuffer, o: Int, n: Int }; var draws: [[Draw]] = Array(repeating: [], count: 5); tris = 0
        func vis(_ p: [F4], _ c: F3, _ r: Float) -> Bool { for a in p where a.x * c.x + a.y * c.y + a.z * c.z + a.w < -r { return false }; return true }
        let total = models.reduce(0) { $0 + $1.cur.count }, ib = buffer(0, max(1, total) * st * 5), ip = ib.contents().bindMemory(to: WI.self, capacity: max(1, total) * 5); var at = 0; let passes = sunOn ? (spot == nil ? [0, 1, 2, 3] : [0, 1, 2, 3, 4]) : (spot == nil ? [0] : [0, 4])
        for m in models where !m.cur.isEmpty {
            let same = m.old.count == m.cur.count; if same { for i in m.cur.indices { m.cur[i].q = m.old[i].m; if m.old[i].k.x >= 0 { m.cur[i].k.y = m.old[i].k.x } } }
            let info = m.cur.map { i -> (F3, Float, Int) in let sc = max(simd_length(i.m.columns.0), max(simd_length(i.m.columns.1), simd_length(i.m.columns.2))), c = i.m.pos, r = m.radius * sc * (i.k.x >= 0 ? 1.35 : 1), d = simd_length(c - eye); var l = 0; while l < m.lods.count - 1 && l < m.lodAt.count && d / max(r, 1e-4) > m.lodAt[l] { l += 1 }; return (c, r, d > m.far + r ? -1 : l) }
            for p in passes { if p > 0 && (!m.shadow || m.glass) { continue }; for l in m.lods.indices { let s0 = at; for (i, q) in info.enumerated() where q.2 >= 0 && (p < 2 || p == 4 ? q.2 : min(m.lods.count - 1, q.2 + 1)) == l && vis(P[p], q.0, q.1) { ip[at] = m.cur[i]; at += 1 }; if at > s0 { draws[p].append(Draw(m: m, l: l, b: ib, o: s0 * st, n: at - s0)) } } }
        }
        for s in shown { for c in s.cells { let d = max(0, simd_length(c.c - eye) - c.r); if d > s.m.far { continue }; var l = 0; while l < s.m.lods.count - 1 && l < s.m.lodAt.count && d / s.m.radius > s.m.lodAt[l] { l += 1 }; for p in passes { if p > 0 && (!s.shadow || !s.m.shadow || s.m.glass) { continue }; if vis(P[p], c.c, c.r) { draws[p].append(Draw(m: s.m, l: p > 1 && p < 4 ? min(s.m.lods.count - 1, l + 1) : l, b: s.ib, o: c.at * st, n: c.n)) } } } }
        for d in draws[0] { tris += d.m.lods[d.l].n / 3 * d.n }
        let bb = buffer(1, max(16, bones.count * 16)); if !bones.isEmpty { bb.contents().copyMemory(from: bones, byteCount: bones.count * 16) }
        lamps.withUnsafeBufferPointer { _ in }
        // uniforms with the lamp table behind them
        let ub = MemoryLayout<WU>.stride, uLen = ub + 32 * MemoryLayout<LampU>.stride, off1 = (uLen + 255) & ~255, nP = puffs.count, nG = glows.count, nB = bolts.count, off2 = off1 + (max(1, nP) * 64 + 255) & ~255, tot = off2 + max(1, nG + nB) * 48
        let xb = buffer(2, tot + 256); withUnsafeBytes(of: &u) { xb.contents().copyMemory(from: $0.baseAddress!, byteCount: ub) }; if !lamps.isEmpty { (xb.contents() + ub).copyMemory(from: lamps, byteCount: lamps.count * MemoryLayout<LampU>.stride) }
        if nP > 0 { let e = eye, s = puffs.map { ($0, simd_length_squared($0.a.v3 - e)) }.sorted { $0.1 > $1.1 }.map { $0.0 }; (xb.contents() + off1).copyMemory(from: s, byteCount: nP * 64) }; if nG + nB > 0 { let s = glows + bolts; (xb.contents() + off2).copyMemory(from: s, byteCount: s.count * 48) }
        func bind(_ e: MTLRenderCommandEncoder) { e.uni(f, 0); e.setVertexBuffer(xb, offset: 0, index: 1); e.setFragmentBuffer(xb, offset: 0, index: 1) }
        func go(_ e: MTLRenderCommandEncoder, _ k: Int, _ keep: (RModel) -> Bool) { e.setVertexBuffer(bb, offset: 0, index: 4); for d in draws[k] where keep(d.m) { let l = d.m.lods[d.l]; e.setVertexBuffer(l.vb, offset: 0, index: 2); e.setVertexBuffer(d.b, offset: d.o, index: 3); e.drawIndexedPrimitives(type: .triangle, indexCount: l.n, indexType: .uint32, indexBuffer: l.ib, indexBufferOffset: 0, instanceCount: d.n) } }
        for i in 0..<4 where passes.contains(i + 1) {
            let d = MTLRenderPassDescriptor(); d.depthAttachment.texture = shadow; d.depthAttachment.slice = i; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .store
            guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }; bind(e); e.setRenderPipelineState(sh); e.setDepthStencilState(dsSh); if i < 3 { e.setDepthClipMode(.clamp) }; e.setDepthBias(2, slopeScale: 2.2, clamp: 0.01); e.setCullMode(.none); var c = Int32(i); e.setVertexBytes(&c, length: 4, index: 5); go(e, i + 1) { _ in true }; e.endEncoding()
        }
        // the sky as a small panorama with blurred copies, for reflections
        do { let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = envT; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .store; let e = cmd.makeRenderCommandEncoder(descriptor: d)!; e.uni(f, 0); var v = u; v.misc.w = envInside ? 2 : 1; let n = ub; withUnsafeBytes(of: &v) { e.setFragmentBytes($0.baseAddress!, length: n, index: 1) }; e.setRenderPipelineState(env); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding(); let b = cmd.makeBlitCommandEncoder()!; b.generateMipmaps(for: envT); b.endEncoding() }
        let d = MTLRenderPassDescriptor(); for (i, t) in [(ms!, hdr!), (msv!, velo!)].enumerated() { d.colorAttachments[i].texture = t.0; d.colorAttachments[i].resolveTexture = t.1; d.colorAttachments[i].loadAction = .dontCare; d.colorAttachments[i].storeAction = .multisampleResolve }
        d.depthAttachment.texture = dp; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .dontCare
        guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }; bind(e); e.setFragmentTexture(shadow, index: 0); e.setFragmentTexture(envT, index: 1); e.setFragmentTexture(det, index: 2); e.setFragmentTexture(vol, index: 3)
        e.setRenderPipelineState(sky); e.setDepthStencilState(dsOff); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.setRenderPipelineState(main); e.setDepthStencilState(ds); go(e, 0) { !$0.glass }
        if draws[0].contains(where: { $0.m.glass }) { e.setRenderPipelineState(glassP); e.setDepthStencilState(dsRead); go(e, 0) { $0.glass } }; e.endEncoding()
        let hd = MTLRenderPassDescriptor(); for (i, t) in [hv!, ha!].enumerated() { hd.colorAttachments[i].texture = t; hd.colorAttachments[i].loadAction = .dontCare; hd.colorAttachments[i].storeAction = .store }
        let he = cmd.makeRenderCommandEncoder(descriptor: hd)!; bind(he); he.setRenderPipelineState(half); he.setFragmentTexture(shadow, index: 0); he.setFragmentTexture(hdr, index: 1); he.setFragmentTexture(vol, index: 3); he.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); he.endEncoding()
        let pd = MTLRenderPassDescriptor(); pd.colorAttachments[0].texture = pt; pd.colorAttachments[0].loadAction = .clear; pd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); pd.colorAttachments[0].storeAction = .store
        let pe = cmd.makeRenderCommandEncoder(descriptor: pd)!; if nP > 0 { bind(pe); pe.setVertexBuffer(xb, offset: off1, index: 2); pe.setVertexTexture(shadow, index: 0); pe.setFragmentTexture(hdr, index: 1); pe.setFragmentTexture(vol, index: 3); pe.setRenderPipelineState(puffP); pe.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: nP) }; pe.endEncoding()
        g.pass(cmd, ct) { e in bind(e); e.setRenderPipelineState(comp); e.setFragmentTexture(hdr, index: 0); e.setFragmentTexture(hv, index: 1); e.setFragmentTexture(ha, index: 2); e.setFragmentTexture(pt, index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if nG + nB > 0 { e.setFragmentTexture(hdr, index: 0); e.setVertexBuffer(xb, offset: off2, index: 2); if nG > 0 { e.setRenderPipelineState(glowP); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: nG) }; if nB > 0 { e.setVertexBufferOffset(off2 + nG * 48, index: 2); e.setRenderPipelineState(boltP); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: nB) } } }
        g.pass(cmd, out) { e in bind(e); e.setRenderPipelineState(lens); e.setFragmentTexture(ct, index: 0); e.setFragmentTexture(velo, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
    }
}

// ---------------------------------------------------------------- scenes
struct Cam { var eye = F3(), look = F3(), fov: Float = 0.8, roll: Float = 0
    func shake(_ t: Float, _ a: Float, _ s: Float = 0) -> Cam { var c = self; let d = simd_length(look - eye) * a; c.eye += F3(wob(t * 1.3, s), wob(t * 1.7, s + 1), wob(t * 1.1, s + 2)) * d * 0.4; c.look += F3(wob(t * 1.9, s + 3), wob(t * 2.3, s + 4), wob(t * 1.6, s + 5)) * d; c.roll += wob(t * 1.2, s + 6) * a * 0.6; return c }
    static func lerp(_ a: Cam, _ b: Cam, _ k: Float) -> Cam { Cam(eye: mix(a.eye, b.eye, k), look: mix(a.look, b.look, k), fov: mix(a.fov, b.fov, k), roll: mix(a.roll, b.roll, k)) } }
/// keys: (time, eye xyz, look xyz, fov)
func rail(_ k: [[Float]], _ t: Float) -> Cam { let r = path(k, t); return Cam(eye: F3(r[0], r[1], r[2]), look: F3(r[3], r[4], r[5]), fov: r[6]) }
struct Act { let len: Float, run: (Float) -> Cam, fade: Float; init(_ l: Float, fade: Float = 0, _ r: @escaping (Float) -> Cam) { len = l; run = r; self.fade = fade } }

/// A story in acts. Each act places everything for its own time s and returns the camera. `fade` dips to black at the act's start.
class WorldScene: Scene {
    static var usesWorld: Bool { true }
    let g: Gfx, w: World; var acts: [Act] = [], look = Look(exposure: 1.0, bloom: 0.14, saturation: 1.06, vignette: 0.38, aberration: 0.0012, grain: 0.012), exposure: Float = 1, aspect: Float = 1.6
    var maxPixels: Int { g.weak ? 1_100_000 : 3_700_000 }
    var cycle: Float { acts.reduce(0) { $0 + $1.len } }
    required init(_ g: Gfx) throws { self.g = g; w = try World(g); try build() }
    func build() throws {}
    /// Light and air shared by all acts, before each act's own changes
    func setup(_ t: Float) {}
    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        aspect = Float(out.width) / Float(out.height); let c = cycle, T = t.truncatingRemainder(dividingBy: c); var i = 0, s0: Float = 0; while i < acts.count - 1 && T >= s0 + acts[i].len { s0 += acts[i].len; i += 1 }; let s = T - s0, a = acts[i]
        for p in 0...1 { let q = p == 0 ? max(0, s - 1.0 / 60) : s; w.begin(p); w.u = WU(); w.radii = (18, 70, 300); w.depth = 900; w.envInside = false; w.focus = F3(1e9, 0, 0); exposure = 1; setup(s0 + q); let k = a.run(q); var F = FrameU(); F.t = s0 + q; F.dt = 1.0 / 60
            var up = F3(0, 1, 0); let fw = simd_normalize(k.look - k.eye); if abs(fw.y) > 0.999 { up = F3(0, 0, -1) }; up = Q(angle: k.roll, axis: fw).act(up); F.camera(eye: k.eye, look: k.look, up: up, fovY: k.fov / max(1, 1.25 / aspect), aspect: aspect); if w.focus.x > 1e8 { w.focus = k.eye + fw * w.radii.0 * 0.8 }; if p == 0 { w.prevFrame = F } else { w.f = F } }
        let nx = i + 1 < acts.count ? acts[i + 1] : acts[0]; var e = exposure; if a.fade > 0 { e *= smooth(0, a.fade, s) }; if nx.fade > 0 { e *= 1 - smooth(a.len - nx.fade, a.len - 0.02, s) }; look.exposure = max(e, 0.0001)
        w.render(cmd, out)
    }
}
