// compare <dir with pc/ and mac/> <out.png> [cols]   side-by-side sheet (PC left, Mac right) and mean difference per frame
import AppKit
let a = CommandLine.arguments, d = URL(fileURLWithPath: a[1]), names = try! FileManager.default.contentsOfDirectory(atPath: d.appendingPathComponent("pc").path).filter { $0.hasSuffix("png") }.sorted()
func load(_ p: String) -> (CGImage, [UInt8], Int, Int) {
    let i = NSBitmapImageRep(data: try! Data(contentsOf: d.appendingPathComponent(p)))!.cgImage!, w = i.width, h = i.height; var b = [UInt8](repeating: 0, count: w * h * 4)
    CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return (i, b, w, h)
}
let cw = 480, ch = 270, cols = a.count > 3 ? Int(a[3])! : 2, rows = (names.count + cols - 1) / cols
let c = CGContext(data: nil, width: cols * cw * 2, height: rows * ch, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.interpolationQuality = .high
for (k, n) in names.enumerated() {
    let p = load("pc/" + n), m = load("mac/" + n); var s = 0, big = 0, count = 0
    for i in 0..<p.1.count where i % 4 != 3 { let e = abs(Int(p.1[i]) - Int(m.1[i])); s += e; count += 1; if e > 24 { big += 1 } }
    print(n, String(format: "mean diff %.2f / 255, %.2f%% of samples off by more than 24", Double(s) / Double(count), 100 * Double(big) / Double(count)))
    let x = (k % cols) * cw * 2, y = (rows - 1 - k / cols) * ch; c.draw(p.0, in: CGRect(x: x, y: y, width: cw, height: ch)); c.draw(m.0, in: CGRect(x: x + cw, y: y, width: cw, height: ch))
}
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
