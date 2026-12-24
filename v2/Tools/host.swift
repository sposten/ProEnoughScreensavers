// host <X.saver> [seconds]   loads the built bundle the way macOS does and runs it in a small corner window that
// never takes focus and ignores input. Reports real frames per second, any start-up failure, and the Options sheet.
import AppKit
import ScreenSaver
let a = CommandLine.arguments, secs = a.count > 2 ? Double(a[2])! : 4
guard let b = Bundle(path: a[1]), b.load(), let cls = b.principalClass as? ScreenSaverView.Type else { print("FAIL could not load \(a[1])"); exit(1) }
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let r = NSRect(x: 20, y: 60, width: 640, height: 400), w = NSWindow(contentRect: r, styleMask: [.borderless], backing: .buffered, defer: false)
w.ignoresMouseEvents = true; w.level = .floating
guard let v = cls.init(frame: NSRect(origin: .zero, size: r.size), isPreview: false) else { print("FAIL init"); exit(1) }
w.contentView = v; w.orderFrontRegardless(); v.startAnimation()
var n = 0, t0 = CACurrentMediaTime()
let tm = Timer(timeInterval: v.animationTimeInterval, repeats: true) { _ in v.animateOneFrame(); n += 1 }
RunLoop.main.add(tm, forMode: .common)
DispatchQueue.main.asyncAfter(deadline: .now() + secs) {
    let kids = Dictionary(uniqueKeysWithValues: Mirror(reflecting: v).children.compactMap { c in c.label.map { ($0, c.value) } })
    let failed = kids["failed"] as? String, scale = kids["scale"] ?? "?", hdr = kids["hdrActive"] ?? "?"
    let sheet = v.configureSheet?.title ?? "none"
    print("\(failed == nil ? "OK  " : "FAIL") \(type(of: v))  \(String(format: "%.1f", Double(n) / (CACurrentMediaTime() - t0))) fps, scale \(scale), hdr \(hdr), options sheet '\(sheet)' \(failed ?? "")")
    exit(failed == nil ? 0 : 1)
}
app.run()
