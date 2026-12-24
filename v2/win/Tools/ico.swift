// ico <picture> <out.ico>   centre-cropped rounded icon: 256 as PNG, 48/32/16 as 32-bit bitmaps
import AppKit
let a = CommandLine.arguments, src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!.cgImage!, m = min(src.width, src.height)
let crop = src.cropping(to: CGRect(x: (src.width - m) / 2, y: (src.height - m) / 2, width: m, height: m))!
func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
var parts: [(Int, Data)] = []
for n in [256, 48, 32, 16] {
    var px = [UInt8](repeating: 0, count: n * n * 4); let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let r = CGRect(x: 0, y: 0, width: n, height: n); c.interpolationQuality = .high; c.addPath(CGPath(roundedRect: r, cornerWidth: CGFloat(n) * 0.18, cornerHeight: CGFloat(n) * 0.18, transform: nil)); c.clip(); c.draw(crop, in: r)
    if n == 256 { parts.append((n, NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!)); continue }
    var d = le(UInt32(40)) + le(Int32(n)) + le(Int32(n * 2)) + le(UInt16(1)) + le(UInt16(32)) + Data(count: 24)
    for y in stride(from: n - 1, through: 0, by: -1) { d += Data(px[(y * n * 4)..<((y + 1) * n * 4)]) }
    d += Data(count: ((n + 31) / 32) * 4 * n); parts.append((n, d))
}
var o = le(UInt16(0)) + le(UInt16(1)) + le(UInt16(parts.count)), at = 6 + 16 * parts.count
for (n, d) in parts { o += Data([UInt8(n & 255), UInt8(n & 255), 0, 0]) + le(UInt16(1)) + le(UInt16(32)) + le(UInt32(d.count)) + le(UInt32(at)); at += d.count }
for (_, d) in parts { o += d }
try! o.write(to: URL(fileURLWithPath: a[2]))
