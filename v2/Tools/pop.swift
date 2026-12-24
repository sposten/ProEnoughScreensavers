// <saver>-pop <resources> <from> <to>   plays the saver at 60 fps offscreen and lists frames where something switches on or off:
// a 16-pixel block that changes far more in one frame than in the frames on either side. Build with Tools/pop.sh.
import AppKit
import Metal
@main struct Pop { static func main() throws {
    let a = CommandLine.arguments, w = 640, h = 400, B = 16, bw = w / B, bh = h / B, dt = 1.0 / 60
    let dev = MTLCreateSystemDefaultDevice()!, r = try Renderer(device: dev, resources: URL(fileURLWithPath: a[1]))
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared; let tx = dev.makeTexture(descriptor: d)!
    var px = [UInt8](repeating: 0, count: w * h * 4), prev = [Float](), D: [[Float]] = [], hits: [(Double, Int, Float, Int)] = []; let i0 = Int(Double(a[2])! * 60), i1 = Int(Double(a[3])! * 60)
    for i in i0...i1 { autoreleasepool {
        let c = r.g.queue.makeCommandBuffer()!; r.draw(c, target: tx, t: Double(i) * dt, dt: dt, scale: 1, hdr: false); c.commit(); c.waitUntilCompleted()
        tx.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var m = [Float](repeating: 0, count: bw * bh * 3); px.withUnsafeBufferPointer { p in for y in 0..<h { for x in 0..<w { let q = ((y / B) * bw + x / B) * 3, s = (y * w + x) * 4; for k in 0..<3 { m[q + k] += Float(p[s + k]) / Float(B * B) } } } }
        if !prev.isEmpty { D.append((0..<bw * bh).map { b in (0..<3).map { abs(m[b * 3 + $0] - prev[b * 3 + $0]) }.max()! }) }; prev = m
        if D.count > 3 { D.removeFirst() }; if D.count == 3 { var n = 0, big: Float = 0, at = 0; for b in 0..<bw * bh { let j = D[1][b] - 2.5 * max(D[0][b], D[2][b]); if j > 2.5 { n += 1; if j > big { big = j; at = b } } }; if n > 0 { hits.append((Double(i - 1) * dt, n, big, at)) } }
    } }
    hits.sort { Float($0.1) * $0.2 > Float($1.1) * $1.2 }; print("\(a[2])-\(a[3]) s: \(hits.count) frames with a jump, \(hits.filter { $0.1 >= 3 }.count) of 3 blocks or more"); for q in hits.prefix(12) { print(String(format: "   t=%.2f  %d blocks, up to %.0f levels, at x %d%% y %d%%", q.0, q.1, q.2, q.3 % bw * 100 / bw, q.3 / bw * 100 / bh)) }
} }
