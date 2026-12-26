import AppKit
import ServiceManagement

/// Every user setting in one place, shared by the window and the menu-bar menu.
/// Changing a value saves it and tells the app to apply it.
enum WindowTab: String, CaseIterable { case meter, speedTest }

final class AppState: ObservableObject {
    let meter: MeterModel
    let test = SpeedTestController()
    @Published var tab: WindowTab = .meter

    @Published var corner = Settings.corner {
        didSet { Settings.corner = corner; onLayoutChange?() }
    }
    @Published var style = Settings.style {
        didSet { Settings.style = style; meter.style = style; onLayoutChange?() }
    }
    @Published var size = Settings.size {
        didSet { Settings.size = size; meter.size = size; onLayoutChange?() }
    }
    @Published var unit = Settings.unit {
        didSet { Settings.unit = unit; meter.unit = unit }
    }
    @Published var opacity = Settings.opacity {
        didSet { Settings.opacity = opacity; onOpacityChange?() }
    }
    @Published var overlayVisible = Settings.overlayVisible {
        didSet { Settings.overlayVisible = overlayVisible; onVisibilityChange?() }
    }
    @Published var hideFromDock = Settings.hideFromDock {
        didSet { Settings.hideFromDock = hideFromDock; onDockChange?() }
    }
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    var onLayoutChange: (() -> Void)?
    var onOpacityChange: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    var onDockChange: (() -> Void)?

    init(meter: MeterModel) {
        self.meter = meter
        meter.size = size
        meter.unit = unit
        meter.style = style
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
