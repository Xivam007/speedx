import Foundation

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

/// Saved preferences (UserDefaults).
enum Settings {
    private static let defaults = UserDefaults.standard

    static var corner: Corner {
        get { Corner(rawValue: defaults.string(forKey: "corner") ?? "") ?? .topRight }
        set { defaults.set(newValue.rawValue, forKey: "corner") }
    }

    static var unit: SpeedUnit {
        get { SpeedUnit(rawValue: defaults.string(forKey: "unit") ?? "") ?? .bits }
        set { defaults.set(newValue.rawValue, forKey: "unit") }
    }

    static var overlayVisible: Bool {
        get { defaults.object(forKey: "overlayVisible") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "overlayVisible") }
    }
}

enum Format {
    /// "12.4 Mbps", "850 Kbps", "1.2 MB/s" … from bytes per second.
    static func speed(_ bytesPerSecond: Double, unit: SpeedUnit) -> String {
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
        return "\(number) \(suffixes[index])"
    }

    static func latency(_ ms: Double?) -> String {
        guard let ms else { return "— ms" }
        return ms < 10 ? String(format: "%.1f ms", ms) : String(format: "%.0f ms", ms)
    }
}
