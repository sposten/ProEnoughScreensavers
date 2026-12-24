// The macOS screen saver view shared by all 2.0 savers. build.sh fills in __NAME__ / __TITLE__.
import AppKit
import Metal
import QuartzCore
import ScreenSaver

private final class MetalHostView: NSView {
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .never }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
}

struct SaverSettings {
    var hdr = true, peakNits = 1600, quality = 1   // quality: 0 battery saver, 1 full
    static func load(_ d: UserDefaults) -> SaverSettings {
        var s = SaverSettings()
        if d.object(forKey: "Hdr") != nil { s.hdr = d.bool(forKey: "Hdr") }
        if d.object(forKey: "PeakNits") != nil { s.peakNits = max(400, min(10000, d.integer(forKey: "PeakNits"))) }
        if d.object(forKey: "Quality") != nil { s.quality = max(0, min(1, d.integer(forKey: "Quality"))) }
        return s
    }
    func save(_ d: UserDefaults) { d.set(hdr, forKey: "Hdr"); d.set(peakNits, forKey: "PeakNits"); d.set(quality, forKey: "Quality"); d.synchronize() }
}

@objc(__NAME__View)
final class __NAME__View: ScreenSaverView {
    private let host: MetalHostView
    private var renderer: Renderer?
    private var settings: SaverSettings
    private var clock = 0.0, last = 0.0
    private var hdrActive = false
    private var failed: String?
    private var scale: Float = 1
    private var accum = 0.0, frames = 0
    private var stopObserver: NSObjectProtocol?
    static var defaults: UserDefaults { ScreenSaverDefaults(forModuleWithName: Bundle(for: __NAME__View.self).bundleIdentifier ?? "net.navesink.__NAME__") ?? .standard }

    override init?(frame: NSRect, isPreview: Bool) {
        host = MetalHostView(frame: NSRect(origin: .zero, size: frame.size))
        settings = SaverSettings.load(__NAME__View.defaults)
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 60.0
        wantsLayer = true
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        do {
            guard let dev = MTLCreateSystemDefaultDevice() else { throw SaverError.msg("no Metal GPU available") }
            renderer = try Renderer(device: dev, resources: Bundle(for: __NAME__View.self).resourceURL!)
            let ml = host.metalLayer
            ml.device = dev; ml.framebufferOnly = true; ml.isOpaque = true; ml.maximumDrawableCount = 3
            configureOutput()
        } catch { failed = "__TITLE__ could not start: \(error)"; NSLog("__NAME__: %@", failed!) }
        if !isPreview {
            // macOS 14+ keeps legacyScreenSaver alive (and drawing) after the saver is dismissed; quit with it.
            stopObserver = DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screensaver.willstop"), object: nil, queue: .main) { _ in exit(0) }
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    deinit { if let o = stopObserver { DistributedNotificationCenter.default().removeObserver(o) } }

    private func configureOutput() {
        let ml = host.metalLayer, screen = window?.screen ?? NSScreen.main
        hdrActive = settings.hdr && (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1
        renderer?.peakNits = Float(settings.peakNits)
        ml.pixelFormat = hdrActive ? .rgba16Float : .bgra8Unorm
        ml.colorspace = CGColorSpace(name: hdrActive ? CGColorSpace.itur_2100_PQ : CGColorSpace.sRGB)
        ml.wantsExtendedDynamicRangeContent = hdrActive
        ml.edrMetadata = hdrActive ? CAEDRMetadata.hdr10(minLuminance: 0.005, maxLuminance: Float(settings.peakNits), opticalOutputScale: 100) : nil
        updateDrawableSize()
    }
    private func updateDrawableSize() {
        let s = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        host.metalLayer.contentsScale = s
        let sz = CGSize(width: max(2, bounds.width * s), height: max(2, bounds.height * s))
        if host.metalLayer.drawableSize != sz { host.metalLayer.drawableSize = sz }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if renderer != nil { configureOutput() } }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); updateDrawableSize() }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); updateDrawableSize() }
    override func startAnimation() { super.startAnimation(); last = 0; if renderer != nil { configureOutput() } }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill(); rect.fill()
        if let f = failed { (f as NSString).draw(in: bounds.insetBy(dx: 20, dy: 20), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: isPreview ? 9 : 18)]) }
    }

    override func animateOneFrame() {
        guard let r = renderer, failed == nil else { needsDisplay = true; return }
        guard let drawable = host.metalLayer.nextDrawable(), let cmd = r.g.queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime(), real = last == 0 ? 1.0 / 60 : now - last
        last = now
        let dt = min(max(real, 1.0 / 240), 1.0 / 24)   // simulations stay stable through hiccups
        clock += dt
        r.step(cmd, t: clock, dt: dt)
        r.draw(cmd, target: drawable.texture, t: clock, dt: dt, scale: scale * (settings.quality == 0 ? 0.6 : 1), hdr: hdrActive)
        cmd.present(drawable); cmd.commit()
        // adaptive resolution: averaging under ~50 fps steps the render scale down (never back up)
        if clock > 2, real < 0.5 {
            accum += real; frames += 1
            if accum > 1.5 { if accum / Double(frames) > 1.0 / 50 && scale > 0.45 { scale = max(0.45, scale * 0.85) }; accum = 0; frames = 0 }
        }
    }

    override var hasConfigureSheet: Bool { true }
    override var configureSheet: NSWindow? {
        let s = ConfigSheet(settings: SaverSettings.load(__NAME__View.defaults)) { [weak self] new in
            new.save(__NAME__View.defaults)
            self?.settings = new; if self?.renderer != nil { self?.configureOutput() }
        }
        ConfigSheet.open = s   // the host may release this view while the sheet is up; buttons only weakly hold their target
        return s.window
    }
}

final class ConfigSheet: NSObject {
    static var open: ConfigSheet?
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 210), styleMask: [.titled], backing: .buffered, defer: false)
    private let quality = NSPopUpButton(), peak = NSTextField()
    private let hdr = NSButton(checkboxWithTitle: "HDR10 output on HDR (EDR) displays", target: nil, action: nil)
    private let onSave: (SaverSettings) -> Void
    init(settings s: SaverSettings, onSave: @escaping (SaverSettings) -> Void) {
        self.onSave = onSave
        super.init()
        window.title = "__TITLE__"
        let title = NSTextField(labelWithString: "__TITLE__"); title.font = .boldSystemFont(ofSize: 18)
        quality.addItems(withTitles: ["Battery saver", "Full"]); quality.selectItem(at: s.quality)
        hdr.state = s.hdr ? .on : .off
        peak.integerValue = s.peakNits; peak.alignment = .right; peak.widthAnchor.constraint(equalToConstant: 70).isActive = true
        func row(_ l: String, _ v: NSView) -> NSStackView {
            let t = NSTextField(labelWithString: l); t.alignment = .right; t.widthAnchor.constraint(equalToConstant: 130).isActive = true
            return NSStackView(views: [t, v])
        }
        let ok = NSButton(title: "OK", target: self, action: #selector(save)); ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(close)); cancel.keyEquivalent = "\u{1b}"
        let st = NSStackView(views: [title, row("Quality:", quality), hdr, row("HDR peak (nits):", peak), NSStackView(views: [cancel, ok])])
        st.orientation = .vertical; st.alignment = .leading; st.spacing = 12
        st.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        window.contentView = st
    }
    @objc private func save() {
        window.makeFirstResponder(nil)
        onSave(SaverSettings(hdr: hdr.state == .on, peakNits: max(400, min(10000, peak.integerValue)), quality: quality.indexOfSelectedItem))
        close()
    }
    @objc private func close() {
        if let p = window.sheetParent { p.endSheet(window) } else { NSApp.endSheet(window); window.orderOut(nil) }
        if ConfigSheet.open === self { ConfigSheet.open = nil }
    }
}
