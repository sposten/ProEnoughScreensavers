// Check scene, not a saver: KIT="trex,wolf,..." COLS=6 VIEW=side|front. Side view: travel direction (-z) points RIGHT. t = page.
import Foundation
import Metal
import simd
typealias SceneType = SheetScene
final class SheetScene: Scene {
    static let usesStage = true, usesKit = true
    let g: Gfx, st: Stage, kit: Kit; var ms: [Model] = [], people: [Actor] = []; let look = Look(exposure: 1.0, bloom: 0.08); var maxPixels: Int { 9_000_000 }
    static let R = Float(ProcessInfo.processInfo.environment["RUN"] ?? "0")!
    let cols = Int(ProcessInfo.processInfo.environment["COLS"] ?? "7")!, front = ProcessInfo.processInfo.environment["VIEW"] == "front", fur = Int(ProcessInfo.processInfo.environment["FUR"] ?? "0")!
    init(_ g: Gfx) throws { self.g = g; st = try Stage(g); kit = Kit(g, st)
        for n in (ProcessInfo.processInfo.environment["KIT"] ?? "").split(separator: ",") { if n == "people" { people = [Actor(kit, Costume(hat: 1)), Actor(kit, Costume(top: F3(0.1, 0.2, 0.5), hair: F3(0.5, 0.25, 0.08), hairStyle: 2)), Actor(kit, Costume(hair: F3(0.6, 0.6, 0.62), beard: F3(0.75, 0.75, 0.78), robe: F3(0.12, 0.10, 0.40), cape: F3(0.10, 0.08, 0.3), hat: 3, hatColor: F3(0.12, 0.10, 0.40))), Actor(kit, Costume(cape: F3(0.6, 0.04, 0.03), hat: 5, armor: true)), Actor(kit, Costume(skin: F3(0.25, 0.13, 0.08), top: F3(0.8, 0.5, 0.1), hairStyle: 5, scale: 0.75)), Actor(kit, Costume(top: F3(0.05, 0.25, 0.6), legs: F3(0.05, 0.25, 0.6), hairStyle: 4, cape: F3(0.7, 0.05, 0.03), mask: F3(0.6, 0.05, 0.03))), Actor(kit, Costume(top: F3(0.55, 0.05, 0.2), hairStyle: 3, robe: F3(0.55, 0.05, 0.2)))] } else { ms.append(try kit.model(String(n), lowAt: 1e6, shells: fur)) } } 
        let m = Mesh(); m.paint(0.32, 0.33, 0.35, 1); m.box(F3(400, 0.1, 400), at: F3(0, -30, 0)); st.add(m) }
    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        let n = ms.count + people.count, rows = (n + cols - 1) / cols, W: Float = 2.5; var f = FrameU(); f.t = t; f.res = F2(Float(out.width), Float(out.height)); let as_ = f.res.x / f.res.y, hh = max(Float(rows) * W / 2, Float(cols) * W / 2 / as_), c = F3(0, 0, 0)
        let dir = front ? F3(0.25, 0.22, -1) : F3(1, 0.20, 0.0), eye = c + simd_normalize(dir) * hh / tan(0.10); f.camera(eye: eye, look: c, fovY: 0.2, aspect: as_, near: 1); kit.begin(eye + simd_normalize(dir) * (-hh / tan(0.10) + 6))
        let right = simd_normalize(simd_cross(-dir, F3(0, 1, 0)))
        for i in 0..<n { let p = right * (Float(i % cols) - Float(cols - 1) / 2) * W + F3(0, (Float(rows - 1) / 2 - Float(i / cols)) * W, 0)
            if i < ms.count { let m = ms[i]; let flat = m.near.inst; _ = flat; m.put(T(p - F3(0, m.size.y / 2 * 0.9, 0)), seed: 0.3, phase: t * 2 * .pi, morph: 0.2 * sin(t * 2), run: Self.R) } else { let k = i - ms.count; let q = k % 3 == 0 ? Pose.walk(t * 1.2) : (k % 3 == 1 ? Pose.wave(t, 1) : Pose.dance(t, 2)); let _ = q; people[k].put(T(p - F3(0, 1.0, 0)) * S(1.2), Self.R < 0 ? q : Pose.walk((t + Float(k) / Float(people.count)) * Pose.stride(Self.R), run: Self.R)) } }
        var u = StageU(); u.sun = F4(simd_normalize(front ? F3(0.5, 0.8, -0.6) : F3(0.7, 0.8, -0.3)), 1); u.sunCol = F4(2.6, 2.4, 2.1, 0); u.skyT = F4(0.35, 0.45, 0.65, 0); u.skyH = F4(0.35, 0.38, 0.45, 0); u.gnd = F4(0.16, 0.14, 0.13, 0); u.fog = F4(0, 0, 0, 0); u.misc = F4(0, -1000, 0, 0); st.u = u; st.focus = c; st.shadowR = (hh * 2, hh * 3); st.shadowDepth = 300; st.render(cmd, out, f)
    }
}
