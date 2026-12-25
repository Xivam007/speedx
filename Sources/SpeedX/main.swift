import AppKit
import ServiceManagement

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

// `SpeedX --selftest` checks the counters and latency without showing any UI.
if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run())
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = MeterModel()
    private var panel: OverlayPanel!
    private var statusItem: NSStatusItem!
    private var meter = RateMeter()
    private var timer: Timer?
    private var latencyTimer: Timer?
    private let latencyQueue = DispatchQueue(label: "speedx.latency")
    private var latencyBusy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = OverlayPanel(model: model)
        panel.place(in: Settings.corner)
        if Settings.overlayVisible { panel.orderFrontRegardless() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "SpeedX")
        statusItem.menu = buildMenu()

        _ = meter.sample()  // first reading only sets the baseline
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        latencyTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pingOnce() }
        pingOnce()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func tick() {
        guard let rate = meter.sample() else { return }
        model.down = rate.down
        model.up = rate.up
    }

    private func pingOnce() {
        guard !latencyBusy else { return }
        latencyBusy = true
        latencyQueue.async { [weak self] in
            let ms = Latency.measure()
            DispatchQueue.main.async {
                self?.model.latency = ms
                self?.latencyBusy = false
            }
        }
    }

    @objc private func screensChanged() { panel.place(in: Settings.corner) }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let show = NSMenuItem(title: "Show Meter", action: #selector(toggleOverlay(_:)), keyEquivalent: "")
        show.target = self
        show.state = Settings.overlayVisible ? .on : .off
        menu.addItem(show)
        menu.addItem(.separator())

        let cornerMenu = NSMenu()
        for corner in Corner.allCases {
            let item = NSMenuItem(title: corner.title, action: #selector(chooseCorner(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = corner.rawValue
            item.state = corner == Settings.corner ? .on : .off
            cornerMenu.addItem(item)
        }
        let cornerItem = NSMenuItem(title: "Corner", action: nil, keyEquivalent: "")
        cornerItem.submenu = cornerMenu
        menu.addItem(cornerItem)

        let unitMenu = NSMenu()
        for unit in SpeedUnit.allCases {
            let item = NSMenuItem(title: unit.title, action: #selector(chooseUnit(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = unit.rawValue
            item.state = unit == Settings.unit ? .on : .off
            unitMenu.addItem(item)
        }
        let unitItem = NSMenuItem(title: "Units", action: nil, keyEquivalent: "")
        unitItem.submenu = unitMenu
        menu.addItem(unitItem)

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

    private func refreshMenu() { statusItem.menu = buildMenu() }

    @objc private func toggleOverlay(_ sender: NSMenuItem) {
        Settings.overlayVisible.toggle()
        if Settings.overlayVisible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        refreshMenu()
    }

    @objc private func chooseCorner(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let corner = Corner(rawValue: raw) else { return }
        Settings.corner = corner
        panel.place(in: corner)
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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
