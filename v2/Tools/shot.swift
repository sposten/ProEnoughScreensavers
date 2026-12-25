// <saver>-shot <resources> <outdir> <w> <h> <t1,t2,...>   renders frames offscreen; simulations run at 60 Hz from t=0.
// Prints GPU time per frame (step + draw + grade) and HDR light levels.
import AppKit
import Metal
@main struct Shot { static func main() throws {
    let a = CommandLine.arguments
    guard a.count >= 6, let w = Int(a[3]), let h = Int(a[4]) else { print("usage: shot <resources> <outdir> <w> <h> <t,t,..>"); exit(2) }
    let out = URL(fileURLWithPath: a[2]); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let dev = MTLCreateSystemDefaultDevice()!, r = try Renderer(device: dev, resources: URL(fileURLWithPath: a[1]))
    func tex(_ f: MTLPixelFormat) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared; return dev.makeTexture(descriptor: d)!
    }
    let sdr = tex(.bgra8Unorm), hdr = tex(.rgba16Float), dt = 1.0 / 60
    func submit(_ body: (MTLCommandBuffer) -> Void) -> Double {
        let c = r.g.queue.makeCommandBuffer()!; body(c); c.commit(); c.waitUntilCompleted()
        if let e = c.error { print("GPU error: \(e)"); exit(1) }
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }
    var i = 0
    for ts in a[5].split(separator: ",") {
        let n = Int(Double(ts)! * 60)
        while i < n { i += 1; let t = Double(i) * dt; autoreleasepool { _ = submit { r.step($0, t: t, dt: dt) } } }
        let t = Double(i) * dt
        _ = submit { r.draw($0, target: sdr, t: t, dt: dt, scale: 1, hdr: false) }
        let ms = submit { r.draw($0, target: hdr, t: t, dt: dt, scale: 1, hdr: true) }
        i += 1; let st = submit { r.step($0, t: Double(i) * dt, dt: dt) }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        sdr.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(String(format: "t%07.0f.png", Double(ts)! * 1000)))
        var hp = [Float16](repeating: 0, count: w * h * 4)
        hdr.getBytes(&hp, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var peak: Float16 = 0, nan = 0
        for (q, v) in hp.enumerated() where q % 4 != 3 { if v.isNaN { nan += 1 } else { peak = max(peak, v) } }
        let p = pow(Double(peak), 1 / 78.84375), nits = 10000 * pow(max(p - 0.8359375, 0) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125)
        print("t=\(ts)  gpu draw \(String(format: "%.1f", ms)) ms, sim \(String(format: "%.1f", st)) ms, peak \(Int(nits)) nits, NaN \(nan)")
    }
} }
