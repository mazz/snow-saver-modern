import AppKit
import QuartzCore
import ScreenSaver
import SnowCore

@objc(SnowSaverView)
public final class SnowSaverView: ScreenSaverView {
    private var renderer: SnowRenderer?
    private var preferences: SnowPreferences?
    private var observer: NSObjectProtocol?

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        wantsLayer = true
        let module = "com.ATH0.meta.SnowSaver"
        guard let defaults = ScreenSaverDefaults(forModuleWithName: module) else {
            NSLog("SnowSaver: could not open preferences for \(module)")
            return nil
        }
        SnowSettings.register(in: defaults)
        let simulation = SnowSimulation(settings: SnowSettings.load(from: defaults))
        do {
            let renderer = try SnowRenderer(simulation: simulation)
            renderer.onError = { NSLog("SnowSaver: \($0)") }
            self.renderer = renderer
            layer = renderer.layer
            resize()
        } catch {
            NSLog("SnowSaver: \(error)")
        }
        animationTimeInterval = SnowSimulation.frameInterval
        preferences = SnowPreferences(defaults: defaults) { [weak self] settings in
            self?.renderer?.simulation.configure(settings)
        }
        if isPreview {
            observer = NotificationCenter.default.addObserver(forName: Notification.Name("PreferencesChanged"),
                                                               object: nil, queue: .main) { [weak self] _ in
                self?.renderer?.simulation.configure(SnowSettings.load(from: defaults))
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    public override var wantsUpdateLayer: Bool { true }

    public override func startAnimation() {
        super.startAnimation()
        renderer?.resetClock()
        renderer?.draw()
    }

    public override func stopAnimation() {
        super.stopAnimation()
        renderer?.resetClock()
    }

    public override func animateOneFrame() {
        renderer?.draw()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resize()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resize()
    }

    public override var hasConfigureSheet: Bool { true }

    public override var configureSheet: NSWindow? {
        preferences?.show()
    }

    private func resize() {
        renderer?.resize(bounds, scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }
}
