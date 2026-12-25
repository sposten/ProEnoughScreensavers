// Development viewer: MS="rider,bike" turntable; MW="rider 1.4 3.6" a figure moving at those speeds past a ruled floor.
import Foundation
import Metal
import simd
typealias SceneType = DevScene
final class DevScene: WorldScene {
    var ms: [RModel] = [], floor: Field!, hs: [(Human, Steps, Float, Route)] = []; let env = ProcessInfo.processInfo.environment
    override func build() throws {
        let f = Mesh(); f.paint(0.30, 0.30, 0.31, 21); f.box(F3(60, 0.1, 60), at: F3(0, -0.05, 0)); f.paint(0.05, 0.05, 0.05, 0); for i in -30...30 { f.box(F3(60, 0.004, 0.02), at: F3(0, 0, Float(i) * 0.5)); f.box(F3(0.02, 0.004, 60), at: F3(Float(i) * 0.5, 0, 0)) }; floor = w.scatter(w.model(f), [T(0, 0, 0)])
        for n in (env["MS"] ?? "").split(separator: ",") { ms.append(try w.model(String(n))) }
        let mw = (env["MW"] ?? "").split(separator: " ").map(String.init); if mw.count > 1 { let h = Human(try w.model(mw[0])); for (k, s) in mw.dropFirst().enumerated() { let v = Float(s)!, r: Route = { t in T(-3 + v * t, 0, -Float(k) * 1.6) * RY(-.pi / 2) }; hs.append((h, h.plan(r, 20), v, r)) } }
        if env["SLIP"] != nil { for (h, st, v, r) in hs { var worst: Float = 0, stretch: Float = 0, jerk: Float = 0; var lastTorso: [F3] = []; for (i, l) in h.legs.enumerated() { var prev: F3?; for k in 0..<1200 { let t = Float(k) / 120 + 1; let (p, X) = h.stride(st, r, t); let toe = (X * p.g[l.toe!]).pos, an = (X * p.g[l.c]).pos; let (F, heel, sw) = st.foot(i, t, lift: h.legLen * 0.1, roll: 0.55); if sw == nil { if let q = prev { worst = max(worst, simd_length(toe - q)) }; prev = toe } else { prev = nil }; _ = F; _ = heel; stretch = max(stretch, simd_length(an - (X * p.g[l.a]).pos) / h.legLen); if i == 0 { lastTorso.append((X * p.g[h.chest]).pos) } } }; for k in 2..<lastTorso.count { jerk = max(jerk, simd_length(lastTorso[k] - lastTorso[k - 1] * 2 + lastTorso[k - 2]) * 14400 / 9.8) }; print("v \(v): toe slip per frame while planted \(worst * 1000) mm, leg extension max \(stretch), chest acceleration max \(jerk) g") } }
        let yaw = Float(env["YAW"] ?? "0.6")!, el = Float(env["EL"] ?? "0.22")!, z = Float(env["ZOOM"] ?? "1")!
        acts = [Act(1000) { [unowned self] t in w.show(floor); var x: Float = 0, R: Float = 0.1, top: Float = 0
            if !hs.isEmpty { for (h, st, v, r) in hs { let (p, X) = h.stride(st, r, t, seed: v); w.put(h.m, X, a: F4(0.3, 0.75, 0.12, 0.06), pose: p) }; let c = r0(t); return Cam(eye: F3(c, 1.3, 5.2 / z), look: F3(c, 0.95, 0), fov: 0.6) }
            for m in ms { x += max(m.hi.x - m.lo.x, m.hi.z - m.lo.z) * 0.55; w.put(m, T(x, -min(0, m.lo.y), 0) * RY(yaw + t * 0.0), a: F4(0.3, 0.75, 0.12, 0.06), pose: m.names.isEmpty ? nil : { var p = Pose(m); p.solve(); return p }()); x += max(m.hi.x - m.lo.x, m.hi.z - m.lo.z) * 0.55; R = max(R, m.hi.y - m.lo.y); top = max(top, m.hi.y - m.lo.y) }
            let c = F3(x / 2, top * 0.5, 0), d = max(x / aspect * 1.02, R * 1.12) / 2 / tan(0.25) / z + x * 0.05; return Cam(eye: c + F3(0, sin(el), cos(el)) * d, look: c, fov: 0.5) }]
    }
    func r0(_ t: Float) -> Float { let v = hs.map { $0.2 }; return -3 + (v.reduce(0, +) / Float(v.count)) * t }
    override func setup(_ t: Float) { w.u.sun = F4(0.45, 0.75, 0.55, 0); w.u.sunCol = F4(2.6, 2.35, 2.0, 0); w.u.skyT = F4(0.34, 0.44, 0.62, 0); w.u.skyH = F4(0.42, 0.42, 0.42, 0); w.u.gnd = F4(0.16, 0.14, 0.12, 0); w.u.fog = F4(0.0001, 0.02, 0, 0); w.u.mb.x = Float(env["MB"] ?? "0")!; w.focus = F3(0, 0, 0); w.radii = (6, 30, 100) }
}
