import AppKit

public final class SnowPreferences: NSObject {
    private let defaults: UserDefaults
    private let changed: (SnowSettings) -> Void
    private var panel: NSWindow?
    private var controls: [String: NSSlider] = [:]
    private var color: NSColorWell?

    public init(defaults: UserDefaults, changed: @escaping (SnowSettings) -> Void) {
        self.defaults = defaults
        self.changed = changed
        super.init()
    }

    public func show() -> NSWindow {
        if let panel { return panel }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 340),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "SnowSaver Options"
        window.isReleasedWhenClosed = false
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        let settings = SnowSettings.load(from: defaults)
        for (key, title, minimum, maximum) in [
            ("flakes", "Snowflakes", 1.0, 1000.0),
            ("size", "Snowflake size", 0.05, 5.0),
            ("depth", "Depth of field", 1.0, 80.0),
            ("fog", "Fog", 0.0, 1.0)
        ] {
            let slider = NSSlider(value: minimum, minValue: minimum, maxValue: maximum, target: nil, action: nil)
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
            controls[key] = slider
            let label = NSTextField(labelWithString: title)
            label.widthAnchor.constraint(equalToConstant: 110).isActive = true
            let row = NSStackView(views: [label, slider])
            row.orientation = .horizontal
            row.spacing = 12
            stack.addArrangedSubview(row)
        }
        let color = NSColorWell()
        color.widthAnchor.constraint(equalToConstant: 70).isActive = true
        self.color = color
        let colorLabel = NSTextField(labelWithString: "Sky")
        colorLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let colorRow = NSStackView(views: [colorLabel, color])
        colorRow.orientation = .horizontal
        colorRow.spacing = 12
        stack.addArrangedSubview(colorRow)
        apply(settings)
        let reset = NSButton(title: "Reset to Defaults", target: self, action: #selector(reset))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        let ok = NSButton(title: "OK", target: self, action: #selector(save))
        ok.keyEquivalent = "\r"
        cancel.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, cancel, ok])
        buttons.orientation = .horizontal
        buttons.spacing = 12
        stack.addArrangedSubview(buttons)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        window.contentView = NSView()
        if let view = window.contentView {
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
                stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
                stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            ])
        }
        panel = window
        return window
    }

    @objc private func reset() {
        apply(.defaults)
    }

    private func apply(_ settings: SnowSettings) {
        controls["flakes"]?.doubleValue = Double(settings.flakes)
        controls["size"]?.doubleValue = Double(settings.size)
        controls["depth"]?.doubleValue = Double(settings.depth)
        controls["fog"]?.doubleValue = Double(settings.fog)
        color?.color = NSColor(deviceRed: CGFloat(settings.sky.x), green: CGFloat(settings.sky.y),
                               blue: CGFloat(settings.sky.z), alpha: 1)
    }

    @objc private func cancel() {
        close()
    }

    @objc private func save() {
        guard let flakes = controls["flakes"], let size = controls["size"],
              let depth = controls["depth"], let fog = controls["fog"],
              let color = color?.color.usingColorSpace(.deviceRGB) else { return }
        let settings = SnowSettings(flakes: Int(flakes.doubleValue.rounded()), size: Float(size.doubleValue),
                                    depth: Float(depth.doubleValue), fog: Float(fog.doubleValue),
                                    sky: SIMD3(Float(color.redComponent), Float(color.greenComponent),
                                               Float(color.blueComponent))).sanitized
        settings.save(to: defaults)
        if !defaults.synchronize() { NSLog("SnowSaver: could not synchronize preferences") }
        changed(settings)
        NotificationCenter.default.post(name: Notification.Name("PreferencesChanged"), object: nil)
        close()
    }

    private func close() {
        guard let panel else { return }
        if let parent = panel.sheetParent {
            parent.endSheet(panel)
        } else {
            panel.close()
        }
        self.panel = nil
        controls.removeAll()
        color = nil
    }
}
