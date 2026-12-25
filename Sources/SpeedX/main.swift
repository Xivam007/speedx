import AppKit
import ServiceManagement
import SwiftUI

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

// `SpeedX --selftest` checks the counters and latency without showing any UI.
if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run())
}

/// `SpeedX --demo` plays made-up traffic (for screenshots); nothing is measured.
let demoMode = CommandLine.arguments.contains("--demo")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = MeterModel()
    private var panel: OverlayPanel!
    private var statusItem: NSStatusItem!
    private var meter = RateMeter()
    private var timer: Timer?
    private var latencyTimer: Timer?
    private let latencyQueue = DispatchQueue(label: "speedx.latency")
    private var latencyBusy = false
    private var demoTick = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = OverlayPanel(model: model)
        placePanel()
        if Settings.overlayVisible { panel.orderFrontRegardless() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "SpeedX")
        statusItem.menu = buildMenu()

        if demoMode { prefillDemo() } else { _ = meter.sample() }  // first reading only sets the baseline
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        latencyTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pingOnce() }
        pingOnce()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func placePanel() {
        panel.fitToContent()
        panel.place(in: Settings.corner, scale: Settings.size.scale)
    }

    private func tick() {
        let rate: (down: Double, up: Double)?
        if demoMode { rate = demoRate() } else { rate = meter.sample() }
        guard let rate else { return }
        withAnimation(.snappy(duration: 0.35)) {
            model.push(down: rate.down, up: rate.up)
        }
    }

    private func pingOnce() {
        if demoMode {
            withAnimation(.snappy) { model.latency = 18 + Double.random(in: 0...9) }
            return
        }
        guard !latencyBusy else { return }
        latencyBusy = true
        latencyQueue.async { [weak self] in
            let ms = Latency.measure()
            DispatchQueue.main.async {
                withAnimation(.snappy) { self?.model.latency = ms }
                self?.latencyBusy = false
            }
        }
    }

    // MARK: Demo traffic

    private func demoRate() -> (down: Double, up: Double) {
        demoTick += 1
        let t = demoTick
        let down = 5_200_000 + 2_600_000 * sin(t / 4) + 1_400_000 * sin(t / 1.7) + Double.random(in: 0...600_000)
        let up = 520_000 + 260_000 * sin(t / 3 + 1) + Double.random(in: 0...90_000)
        return (max(0, down), max(0, up))
    }

    private func prefillDemo() {
        for _ in 0..<MeterModel.historyLength {
            let r = demoRate()
            model.push(down: r.down, up: r.up)
        }
    }

    @objc private func screensChanged() { placePanel() }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let show = NSMenuItem(title: "Show Meter", action: #selector(toggleOverlay(_:)), keyEquivalent: "")
        show.target = self
        show.state = Settings.overlayVisible ? .on : .off
        menu.addItem(show)
        menu.addItem(.separator())

        menu.addItem(submenu("Corner", Corner.allCases.map { ($0.title, $0.rawValue, $0 == Settings.corner) },
                             action: #selector(chooseCorner(_:))))
        menu.addItem(submenu("Size", MeterSize.allCases.map { ($0.title, $0.rawValue, $0 == Settings.size) },
                             action: #selector(chooseSize(_:))))
        menu.addItem(submenu("Units", SpeedUnit.allCases.map { ($0.title, $0.rawValue, $0 == Settings.unit) },
                             action: #selector(chooseUnit(_:))))

        let opacity = NSMenuItem()
        opacity.view = OpacitySliderView(value: Settings.opacity) { [weak self] value in
            Settings.opacity = value
            self?.panel.alphaValue = value
        }
        menu.addItem(.separator())
        menu.addItem(opacity)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        let about = NSMenuItem(title: "SpeedX \(appVersion) on GitHub", action: #selector(openGitHub), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(NSMenuItem(title: "Quit SpeedX", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func submenu(_ title: String, _ options: [(String, String, Bool)], action: Selector) -> NSMenuItem {
        let sub = NSMenu()
        for (label, raw, selected) in options {
            let item = NSMenuItem(title: label, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = raw
            item.state = selected ? .on : .off
            sub.addItem(item)
        }
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = sub
        return parent
    }

    private func refreshMenu() { statusItem.menu = buildMenu() }

    @objc private func toggleOverlay(_ sender: NSMenuItem) {
        Settings.overlayVisible.toggle()
        if Settings.overlayVisible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        refreshMenu()
    }

    @objc private func chooseCorner(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let corner = Corner(rawValue: raw) else { return }
        Settings.corner = corner
        placePanel()
        refreshMenu()
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = MeterSize(rawValue: raw) else { return }
        Settings.size = size
        model.size = size
        DispatchQueue.main.async { self.placePanel() }  // after SwiftUI has laid out the new size
        refreshMenu()
    }

    @objc private func chooseUnit(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let unit = SpeedUnit(rawValue: raw) else { return }
        Settings.unit = unit
        model.unit = unit
        refreshMenu()
    }

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        refreshMenu()
    }

    @objc private func openGitHub() {
        NSWorkspace.shared.open(URL(string: "https://github.com/Xivam007/speedx")!)
    }
}

/// "Opacity" label and slider shown inside the menu.
final class OpacitySliderView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let slider: NSSlider
    private let onChange: (Double) -> Void

    init(value: Double, onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        slider = NSSlider(value: value, minValue: 0.3, maxValue: 1.0, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 230, height: 46))
        slider.target = self
        slider.action = #selector(changed)
        slider.isContinuous = true
        slider.controlSize = .small
        label.font = .menuFont(ofSize: 0)
        label.textColor = .labelColor
        label.frame = NSRect(x: 21, y: 25, width: 190, height: 16)
        slider.frame = NSRect(x: 19, y: 5, width: 196, height: 18)
        addSubview(label)
        addSubview(slider)
        updateLabel()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateLabel() {
        label.stringValue = "Opacity  \(Int((slider.doubleValue * 100).rounded()))%"
    }

    @objc private func changed() {
        updateLabel()
        onChange(slider.doubleValue)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
