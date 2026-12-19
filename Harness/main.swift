import AppKit
import ScreenSaver
import SnowCore

final class HarnessView: NSView {
    private let renderer: SnowRenderer
    private var timer: Timer?

    init(renderer: SnowRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        wantsLayer = true
        layer = renderer.layer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var wantsUpdateLayer: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resize()
        if window != nil {
            timer = Timer.scheduledTimer(withTimeInterval: SnowSimulation.frameInterval, repeats: true) { [weak self] _ in
                self?.renderer.draw()
            }
            renderer.resetClock()
            renderer.draw()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    private func resize() {
        renderer.resize(bounds, scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var preferences: SnowPreferences?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let menu = NSMenu()
        let application = NSMenuItem()
        menu.addItem(application)
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Options...", action: #selector(showOptions), keyEquivalent: ",")
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "Quit SnowSaver", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        application.submenu = applicationMenu
        app.mainMenu = menu
        guard let defaults = ScreenSaverDefaults(forModuleWithName: "com.ATH0.meta.SnowSaver") else {
            let alert = NSAlert()
            alert.messageText = "Could not open SnowSaver preferences"
            alert.runModal()
            app.terminate(nil)
            return
        }
        SnowSettings.register(in: defaults)
        do {
            let simulation = SnowSimulation(settings: SnowSettings.load(from: defaults))
            let renderer = try SnowRenderer(simulation: simulation)
            renderer.onError = { NSLog("SnowSaver Harness: \($0)") }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "SnowSaver — Metal Debug Harness"
            window.contentMinSize = NSSize(width: 320, height: 240)
            window.contentView = HarnessView(renderer: renderer)
            window.center()
            window.makeKeyAndOrderFront(nil)
            self.window = window
            preferences = SnowPreferences(defaults: defaults) { settings in simulation.configure(settings) }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not start SnowSaver"
            alert.informativeText = String(describing: error)
            alert.runModal()
            app.terminate(nil)
        }
        app.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func showOptions() {
        guard let window, let sheet = preferences?.show() else { return }
        window.beginSheet(sheet)
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
