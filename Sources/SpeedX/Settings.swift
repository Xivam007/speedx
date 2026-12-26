import Foundation
import CoreGraphics

enum Corner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }
}

enum SpeedUnit: String, CaseIterable {
    case bits, bytes

    var title: String {
        switch self {
        case .bits: return "Bits (Mbps)"
        case .bytes: return "Bytes (MB/s)"
        }
    }
}

enum MeterStyle: String, CaseIterable {
    case compact, full, tile, dial, notch

    var title: String {
        switch self {
        case .compact: return "Compact"
        case .full: return "Full"
        case .tile: return "Tile"
        case .dial: return "Dial"
        case .notch: return "Notch"
        }
    }
}

enum MeterSize: String, CaseIterable {
    case small, medium, large, extraLarge

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    var shortTitle: String {
        switch self {
        case .small: return "S"
        case .medium: return "M"
        case .large: return "L"
        case .extraLarge: return "XL"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.82
        case .medium: return 1.0
        case .large: return 1.25
        case .extraLarge: return 1.55
        }
    }
}

/// Saved preferences (UserDefaults).
enum Settings {
    private static let defaults = UserDefaults.standard

    /// 0.7.0 had Notch under Position; it's a Style now. Run once at launch.
    static func migrateNotchPosition() {
        guard defaults.string(forKey: "corner") == "notch" else { return }
        defaults.set(MeterStyle.notch.rawValue, forKey: "style")
        defaults.removeObject(forKey: "corner")
    }

    static var corner: Corner {
        get { Corner(rawValue: defaults.string(forKey: "corner") ?? "") ?? .topRight }
        set { defaults.set(newValue.rawValue, forKey: "corner") }
    }

    static var unit: SpeedUnit {
        get { SpeedUnit(rawValue: defaults.string(forKey: "unit") ?? "") ?? .bits }
        set { defaults.set(newValue.rawValue, forKey: "unit") }
    }

    /// Compact (one slim line) is the default; Full adds labels and the graph.
    static var style: MeterStyle {
        get { MeterStyle(rawValue: defaults.string(forKey: "style") ?? "") ?? .compact }
        set { defaults.set(newValue.rawValue, forKey: "style") }
    }

    static var size: MeterSize {
        get { MeterSize(rawValue: defaults.string(forKey: "size") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "size") }
    }

    /// Whole-meter opacity, 0.3 … 1.0.
    static var opacity: Double {
        get { min(1, max(0.3, defaults.object(forKey: "opacity") as? Double ?? 1)) }
        set { defaults.set(min(1, max(0.3, newValue)), forKey: "opacity") }
    }

    /// Menu-bar only: no Dock icon or app switcher entry.
    static var hideFromDock: Bool {
        get { defaults.bool(forKey: "hideFromDock") }
        set { defaults.set(newValue, forKey: "hideFromDock") }
    }

    static var overlayVisible: Bool {
        get { defaults.object(forKey: "overlayVisible") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "overlayVisible") }
    }

    /// The engine picked last time for the speed test.
    static var testEngine: TestEngine {
        get { TestEngine(rawValue: defaults.string(forKey: "testEngine") ?? "") ?? .apple }
        set { defaults.set(newValue.rawValue, forKey: "testEngine") }
    }

    /// Past speed-test results, newest first (at most 10).
    static var testHistory: [SpeedTestResult] {
        get {
            guard let data = defaults.data(forKey: "testHistory") else { return [] }
            return (try? JSONDecoder().decode([SpeedTestResult].self, from: data)) ?? []
        }
        set { defaults.set(try? JSONEncoder().encode(Array(newValue.prefix(10))), forKey: "testHistory") }
    }
}

enum Format {
    /// "12.4 Mbps", "850 Kbps", "1.2 MB/s" … from bytes per second.
    static func speed(_ bytesPerSecond: Double, unit: SpeedUnit) -> String {
        let p = speedParts(bytesPerSecond, unit: unit)
        return "\(p.value) \(p.unit)"
    }

    /// The number and the unit separately, so they can be styled apart.
    static func speedParts(_ bytesPerSecond: Double, unit: SpeedUnit) -> (value: String, unit: String) {
        let (value, suffixes): (Double, [String]) = unit == .bits
            ? (bytesPerSecond * 8, ["bps", "Kbps", "Mbps", "Gbps"])
            : (bytesPerSecond, ["B/s", "KB/s", "MB/s", "GB/s"])
        var scaled = value
        var index = 0
        while scaled >= 1000, index < suffixes.count - 1 {
            scaled /= 1000
            index += 1
        }
        let number = (index == 0 || scaled >= 100) ? String(format: "%.0f", scaled) : String(format: "%.1f", scaled)
        return (number, suffixes[index])
    }

    static func latency(_ ms: Double?) -> String {
        guard let ms else { return "— ms" }
        return ms < 10 ? String(format: "%.1f ms", ms) : String(format: "%.0f ms", ms)
    }
}
