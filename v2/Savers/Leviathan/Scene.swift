// Leviathan: giants made of points of light. Every point is a particle with its own physics, pulled towards a
// living body; when the pull lets go the creature dissolves into the current and the next one gathers.
import Foundation
import Metal
import simd

typealias SceneType = LeviathanScene

struct Rib { var pos: F4; var right: F4; var up: F4 }        // one cross-section of the body; pos.w = arc position
struct Body { var kind: Float; var form: Float; var dissolve: Float; var scale: Float; var flap: Float; var speed: Float; var a: Float = 0, b: Float = 0; var c0: F4; var c1: F4; var c2: F4 }

final class LeviathanScene: Scene {
    static let ribs = 64, segment: Float = 30, speed: Float = 2.6
    private struct Creature { let name: String; let half: Float; let c0, c1, c2: F3; let cam: Float }
    // c0 body light, c1 rim light, c2 pulses. Blue against amber throughout, never red against green.
    private let zoo = [
        Creature(name: "whale", half: 5.2, c0: F3(0.10, 0.34, 1.0), c1: F3(0.45, 0.85, 1.25), c2: F3(1.5, 0.75, 0.22), cam: 11.8),
        Creature(name: "phoenix", half: 4.6, c0: F3(1.15, 0.36, 0.06), c1: F3(1.4, 0.85, 0.38), c2: F3(0.45, 0.6, 1.7), cam: 10.8),
        Creature(name: "manta", half: 4.6, c0: F3(0.36, 0.20, 1.1), c1: F3(0.40, 0.90, 1.3), c2: F3(1.4, 0.55, 1.2), cam: 9.0),
        Creature(name: "dragon", half: 10.5, c0: F3(0.95, 0.50, 0.12), c1: F3(0.40, 0.75, 1.4), c2: F3(1.7, 1.15, 0.5), cam: 10.5),
    ]
    let g: Gfx
    private let count: Int, seaCount: Int
    private let sim: MTLComputePipelineState
    private let pts: MTLRenderPipelineState, sea: MTLRenderPipelineState, sky: MTLRenderPipelineState
    private let state: MTLBuffer
    private var clouds: [MTLBuffer] = [], scales: [Float] = []
    private var prev: [Rib] = [], now: [Rib] = [], lastIdx = -1
    private var body: Body, frame = FrameU(), n: Float = 0
    private var camPos = F3(9, 2, 6), camLook = F3(0, 2, 0), camInit = false
    var look = Look(exposure: 1.0, bloom: 0.20, saturation: 1.25, vignette: 0.5, aberration: 0.0018, grain: 0.012)
    var maxPixels: Int { g.weak ? 1_600_000 : 4_600_000 }

    init(_ g: Gfx) throws {
        self.g = g
        count = g.weak ? 350_000 : 1_500_000; seaCount = g.weak ? 250_000 : 900_000
        sim = try g.compute("lev_sim")
        pts = try g.render("lev_vs", "pt_fs", blend: .add); sea = try g.render("sea_vs", "pt_fs", blend: .add); sky = try g.render("fsq_vs", "sky_fs")
        guard let b = g.device.makeBuffer(length: count * 32, options: .storageModePrivate) else { throw SaverError.msg("out of memory") }
        state = b
        for c in zoo {
            let d = try Data(contentsOf: g.resources.appendingPathComponent(c.name + ".bin"))
            scales.append(d.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
            clouds.append(d.withUnsafeBytes { g.device.makeBuffer(bytes: $0.baseAddress! + 8, length: d.count - 8, options: .storageModeShared)! })
        }
        body = Body(kind: 0, form: 0, dissolve: 0, scale: 1, flap: 0, speed: Self.speed, c0: F4(), c1: F4(), c2: F4())
    }

    /// Where the creature's nose is at local time s, before the forward drift.
    private func path(_ k: Int, _ s: Float) -> F3 {
        let v = Self.speed
        switch k {
        case 0: // cruise just under the surface, one huge breach, dive again
            let u = (s - 15.5) / 3.0
            return F3(1.2 * sin(s * 0.22), -0.4 + 0.7 * sin(s * 0.5) + 6.6 * exp(-u * u) - 2.2 * exp(-pow((s - 10) / 2.2, 2)) - 2.4 * exp(-pow((s - 21) / 2.4, 2)), v * s)
        case 1: return F3(2.6 * sin(s * 0.42), 3.6 + 1.3 * sin(s * 0.61 + 1), v * s)
        case 2: return F3(3.2 * sin(s * 0.45), 1.75 + 1.25 * sin(s * 0.52 + 0.5), v * s)
        default: return F3(3.6 * sin(s * 0.92), 4.0 + 2.5 * sin(s * 1.16 + 0.8), v * s)
        }
    }
    private func ribs(_ k: Int, _ s: Float) -> [Rib] {
        let L = 2 * zoo[k].half, R = Self.ribs, base = F3(0, 0, Self.speed * s - zoo[k].half)
        var out: [Rib] = [], at = s, p = path(k, s), acc: Float = 0
        for i in 0..<R {
            let want = L * Float(i) / Float(R - 1)
            var guardN = 0
            while acc < want && guardN < 400 { let q = path(k, at - 0.02); acc += simd_length(q - p); p = q; at -= 0.02; guardN += 1 }
            let h: Float = 0.12, f = simd_normalize(path(k, at + h) - path(k, at - h))
            let turn = path(k, at + 0.35).x - 2 * path(k, at).x + path(k, at - 0.35).x      // bank into turns
            let roll = max(-0.9, min(0.9, -turn * (k == 0 ? 2.0 : 5.5))) + (k == 0 ? 0.9 * exp(-pow((s - 16.4) / 1.8, 2)) : 0)
            var r = simd_normalize(simd_cross(F3(0, 1, 0), f)); var u = simd_cross(f, r)
            let c = cos(roll), sn = sin(roll); (r, u) = (r * c + u * sn, u * c - r * sn)
            out.append(Rib(pos: F4(p - base, want), right: F4(r, 0), up: F4(u, 0)))
        }
        return out
    }

    func step(_ cmd: MTLCommandBuffer, t: Float, dt: Float) {
        let S = Self.segment, idx = Int(t / S), k = idx % zoo.count, s = t - Float(idx) * S, c = zoo[k]
        prev = now; now = ribs(k, s)
        if idx != lastIdx { prev = now; lastIdx = idx }
        body = Body(kind: Float(k), form: min(s / 5.5, 2), dissolve: max(0, (s - (S - 4.5)) / 4.5), scale: c.half * scales[k],
                    flap: s, speed: Self.speed, a: c.half, b: Float(idx), c0: F4(c.c0, 1), c1: F4(c.c1, 1), c2: F4(c.c2, 1))
        frame.t = t; frame.dt = dt; n += 1; frame.frame = n
        g.run(cmd, sim, MTLSize(width: count, height: 1, depth: 1)) { e in
            e.uni(frame, 0); e.uni(body, 1)
            e.setBytes(now, length: MemoryLayout<Rib>.stride * now.count, index: 2); e.setBytes(prev, length: MemoryLayout<Rib>.stride * prev.count, index: 3)
            e.setBuffer(clouds[k], offset: 0, index: 4); e.setBuffer(state, offset: 0, index: 5); e.uni(UInt32(count), 6)
        }
        // camera: a slow orbit round the body, easing between framings
        let mid = now[Int(Float(Self.ribs) * (k == 3 ? 0.36 : 0.42))].pos
        var a = 0.9 + t * 0.105 + 0.5 * sin(t * 0.13)
        if k == 0 { let w = remainder(1.05 - a, 2 * .pi); a += w * smooth(6, 12, s) * (1 - smooth(20, 27, s)) }   // see the breach in profile
        let d = c.cam * (1 + 0.22 * sin(t * 0.19 + 1)) * (1 + 0.35 * body.dissolve)
        let eye = F3(sin(a) * d, max(0.55, 1.7 + 1.5 * sin(t * 0.16 + 2) + (k == 3 ? 1.2 : 0)), cos(a) * d)
        let look = F3(mid.x * 0.7, max(0.9, mid.y * 0.86 + 0.5), mid.z * 0.7)
        let e = camInit ? 1 - exp(-dt * 1.5) : 1; camInit = true
        camPos += (eye - camPos) * e; camLook += (look - camLook) * e
    }

    func draw(_ cmd: MTLCommandBuffer, _ out: MTLTexture, t: Float, dt: Float) {
        if now.isEmpty { return }
        frame.res = F2(Float(out.width), Float(out.height))
        frame.camera(eye: camPos, look: camLook, fovY: 0.86, aspect: Float(out.width) / Float(out.height))
        frame.p0 = F4(simd_length(camLook - camPos), Float(count), Float(seaCount), 1500_000 / Float(count))
        g.pass(cmd, out) { e in
            e.uni(frame, 0); e.uni(body, 1)
            e.setVertexBytes(now, length: MemoryLayout<Rib>.stride * now.count, index: 2)
            e.setRenderPipelineState(sky); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setRenderPipelineState(sea); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: seaCount)
            e.setRenderPipelineState(pts); e.setVertexBuffer(clouds[Int(body.kind)], offset: 0, index: 4); e.setVertexBuffer(state, offset: 0, index: 5)
            e.uni(Float(1), 7); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            e.uni(Float(-1), 7); e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count / 3)
        }
    }
}
