import AppKit
import SwiftUI

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

// `SpeedX --selftest` checks the counters and latency without showing any UI.
if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run())
}

// `SpeedX --speedtest apple|mlab` runs one speed test in the terminal and prints the result.
if let i = CommandLine.arguments.firstIndex(of: "--speedtest") {
    let name = CommandLine.arguments.dropFirst(i + 1).first ?? "apple"
    SpeedTestCLI.run(TestEngine(rawValue: name) ?? .apple)
}

// After the command-line modes, so --selftest and --speedtest never change saved settings.
Settings.migrateNotchPosition()

/// `SpeedX --demo` plays made-up traffic (for screenshots); nothing is measured.
let demoMode = CommandLine.arguments.contains("--demo")
/// `SpeedX --hidden` starts with only the meter, without opening the window.
let startHidden = CommandLine.arguments.contains("--hidden")
/// `SpeedX --speed-tab` opens the window on the Speed Test tab.
let startOnSpeedTab = CommandLine.arguments.contains("--speed-tab")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = MeterModel()
    private lazy var state = AppState(meter: model)
    private var panel: OverlayPanel!
    private lazy var notch = NotchController(state: state, meter: model)
    private var window: MainWindowController!
    private var statusItem: NSStatusItem!
    private var meter = RateMeter()
    private var timer: Timer?
    private var latencyTimer: Timer?
    private let latencyQueue = DispatchQueue(label: "speedx.latency")
    private var latencyBusy = false
    private var demoTick = 0.0

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(state.hideFromDock ? .accessory : .regular)
        NSApp.mainMenu = buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = OverlayPanel(model: model)
        notch.onOpenWindow = { [weak self] in self?.showSpeedTestOrWindow() }
        applyPlacement()

        state.onLayoutChange = { [weak self] in DispatchQueue.main.async { self?.applyPlacement() } }
        state.onOpacityChange = { [weak self] in self?.panel.alphaValue = self?.state.opacity ?? 1 }
        state.onVisibilityChange = { [weak self] in self?.applyPlacement() }
        state.onDockChange = { [weak self] in self?.applyDockPolicy() }
        if startOnSpeedTab { state.tab = .speedTest }
        // `--start-test apple|mlab` opens the Speed Test tab and starts a test right away.
        if let i = CommandLine.arguments.firstIndex(of: "--start-test") {
            let engine = TestEngine(rawValue: CommandLine.arguments.dropFirst(i + 1).first ?? "") ?? state.test.engine
            state.tab = .speedTest
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.state.test.start(engine, askIfMetered: false) }
        }

        // Speed test: the overlay says "test" meanwhile; a notification if the window isn't in front.
        state.test.onRunningChange = { [weak self] running in
            withAnimation(.snappy) { self?.model.testing = running }
            self?.statusItem.button?.image = NSImage(systemSymbolName: running ? "bolt.horizontal.circle.fill" : "speedometer",
                                                     accessibilityDescription: "SpeedX")
        }
        state.test.onFinish = { [weak self] result in
            guard let self else { return }
            let inFront = NSApp.isActive && (self.window.window?.isVisible ?? false) && self.state.tab == .speedTest
            if self.notch.isShown {
                if !inFront { self.notch.showResult(result) }     // the result slides out of the notch
            } else if !inFront {
                self.state.test.notify(result, unit: self.state.unit)
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "SpeedX")
        let menu = NSMenu()
        menu.delegate = self   // rebuilt each time it opens, so it always matches the window
        statusItem.menu = menu
        // SPEEDX_PRINT_MENU=1 prints the menu-bar menu (titles, ticks, enabled) and quits: a check without clicking.
        if ProcessInfo.processInfo.environment["SPEEDX_PRINT_MENU"] != nil {
            menuNeedsUpdate(menu)
            func dump(_ m: NSMenu, _ indent: String) {
                for item in m.items where !item.isSeparatorItem {
                    let enabled = item.submenu != nil || item.view != nil || item.action != nil
                    print(indent + (item.state == .on ? "✓ " : "  ") + (item.view != nil ? "[slider]" : item.title) + (enabled ? "" : "  (disabled)"))
                    if let sub = item.submenu { dump(sub, indent + "    ") }
                }
            }
            dump(menu, "")
            exit(0)
        }
        // For screenshots of the menu: SPEEDX_OPEN_MENU=1 opens it a moment after launch.
        if ProcessInfo.processInfo.environment["SPEEDX_OPEN_MENU"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.statusItem.button?.performClick(nil) }
        }

        // For screenshots of the notch: SPEEDX_ISLAND=open holds it open, =result shows the last test.
        switch ProcessInfo.processInfo.environment["SPEEDX_ISLAND"] {
        case "open"?:
            notch.pinned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.notch.setHovering(true) }
        case "result"?:
            if let r = state.test.latest {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.notch.island.banner = r }
            }
        default: break
        }

        window = MainWindowController(state: state)
        if !startHidden && !launchedAsLoginItem() { window.show() }

        if demoMode { prefillDemo() } else { _ = meter.sample() }  // first reading only sets the baseline
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        latencyTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pingOnce() }
        pingOnce()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Clicking the app (Dock, Finder, Launchpad, Spotlight) while it runs opens the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    /// Closing the window keeps the meter running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        state.refreshLaunchAtLogin()
    }

    @objc private func showWindow() { window.show() }

    private func applyDockPolicy() {
        NSApp.setActivationPolicy(state.hideFromDock ? .accessory : .regular)
        // Switching policy can push the window behind other apps; bring it back.
        DispatchQueue.main.async { self.window.show() }
    }

    private func launchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// The corner meter or the notch island, whichever Position says, if the meter is on.
    private func applyPlacement() {
        let inNotch = state.style == .notch
        if state.overlayVisible && inNotch { notch.show() } else { notch.hide() }
        if state.overlayVisible && !inNotch {
            panel.fitToContent()
            panel.place(in: state.corner, scale: state.size.scale)
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    private func showSpeedTestOrWindow() {
        if state.test.latest != nil || state.test.isRunning { state.tab = .speedTest }
        window.show()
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

    @objc private func screensChanged() { applyPlacement() }

    // MARK: Main menu (top of the screen while SpeedX is in front)

    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About SpeedX", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…", action: #selector(showWindow), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide SpeedX", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SpeedX", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return main
    }

    // MARK: Menu-bar icon menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        state.refreshLaunchAtLogin()

        let open = NSMenuItem(title: "Open SpeedX…", action: #selector(showWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        addSpeedTestItems(to: menu)
        menu.addItem(.separator())

        let show = NSMenuItem(title: "Show Meter", action: #selector(toggleOverlay), keyEquivalent: "")
        show.target = self
        show.state = state.overlayVisible ? .on : .off
        menu.addItem(show)
        menu.addItem(.separator())

        // Position is locked while the Style is Notch.
        let inNotch = state.style == .notch
        menu.addItem(submenu(inNotch ? "Position (Notch style)" : "Position",
                             Corner.allCases.map { ($0.title, $0.rawValue, $0 == state.corner) },
                             action: inNotch ? nil : #selector(chooseCorner(_:))))
        menu.addItem(submenu("Style", MeterStyle.allCases.map { ($0.title, $0.rawValue, $0 == state.style) },
                             action: #selector(chooseStyle(_:))))
        menu.addItem(submenu("Size", MeterSize.allCases.map { ($0.title, $0.rawValue, $0 == state.size) },
                             action: #selector(chooseSize(_:))))
        menu.addItem(submenu("Units", SpeedUnit.allCases.map { ($0.title, $0.rawValue, $0 == state.unit) },
                             action: #selector(chooseUnit(_:))))

        let opacity = NSMenuItem()
        opacity.view = OpacitySliderView(value: state.opacity) { [weak self] value in
            self?.state.opacity = value
        }
        menu.addItem(.separator())
        menu.addItem(opacity)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = state.launchAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SpeedX", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func submenu(_ title: String, _ options: [(String, String, Bool)], action: Selector?) -> NSMenuItem {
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

    // MARK: Speed test in the menu

    private func addSpeedTestItems(to menu: NSMenu) {
        let test = state.test
        if test.isRunning {
            let speed = (test.phase == .download || test.phase == .upload) ? " · " + Format.speed(test.liveSpeed, unit: state.unit) : ""
            let status = NSMenuItem(title: "\(test.phase.title)\(speed) (\(Int((test.progress * 100).rounded()))%)", action: #selector(showSpeedTest), keyEquivalent: "")
            status.target = self
            status.image = NSImage(systemSymbolName: "bolt.horizontal.circle.fill", accessibilityDescription: nil)
            menu.addItem(status)
            let cancel = NSMenuItem(title: "Cancel Speed Test", action: #selector(cancelSpeedTest), keyEquivalent: "")
            cancel.target = self
            menu.addItem(cancel)
        } else {
            let sub = NSMenu()
            for engine in TestEngine.allCases {
                let item = NSMenuItem(title: engine == .apple ? "With Apple" : "With M-Lab (open data)", action: #selector(runSpeedTest(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = engine.rawValue
                item.state = engine == test.engine ? .on : .off
                sub.addItem(item)
            }
            let parent = NSMenuItem(title: "Test Internet Speed", action: nil, keyEquivalent: "")
            parent.image = NSImage(systemSymbolName: "bolt.horizontal.circle", accessibilityDescription: nil)
            parent.submenu = sub
            menu.addItem(parent)
        }
        if let r = test.latest {
            let last = NSMenuItem(title: "", action: #selector(showSpeedTest), keyEquivalent: "")
            last.target = self
            let line = "Last test  ↓ \(Format.speed(r.download, unit: state.unit))   ↑ \(Format.speed(r.upload, unit: state.unit))   \(Format.latency(r.idleLatency))"
            let when = "\(r.engine.title) · \(SpeedTestView.when(r.date)) · \(r.link.kind == .ethernet ? "Ethernet" : r.link.kind.title)"
            let text = NSMutableAttributedString(string: line + "\n", attributes: [.font: NSFont.menuFont(ofSize: 0)])
            text.append(NSAttributedString(string: when, attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                                                                      .foregroundColor: NSColor.secondaryLabelColor]))
            last.attributedTitle = text
            menu.addItem(last)
        }
    }

    @objc private func runSpeedTest(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let engine = TestEngine(rawValue: raw) else { return }
        showSpeedTest()
        state.test.start(engine)
    }

    @objc private func showSpeedTest() {
        state.tab = .speedTest
        window.show()
    }

    @objc private func cancelSpeedTest() { state.test.cancel() }

    @objc private func toggleOverlay() { state.overlayVisible.toggle() }

    @objc private func chooseCorner(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let corner = Corner(rawValue: raw) else { return }
        state.corner = corner
    }

    @objc private func chooseStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = MeterStyle(rawValue: raw) else { return }
        state.style = style
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = MeterSize(rawValue: raw) else { return }
        state.size = size
    }

    @objc private func chooseUnit(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let unit = SpeedUnit(rawValue: raw) else { return }
        state.unit = unit
    }

    @objc private func toggleLogin() { state.setLaunchAtLogin(!state.launchAtLogin) }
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
app.run()
