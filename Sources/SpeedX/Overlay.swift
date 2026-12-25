import AppKit
import SwiftUI

/// Live values shown by the meter.
final class MeterModel: ObservableObject {
    @Published var down: Double = 0      // bytes per second
    @Published var up: Double = 0        // bytes per second
    @Published var latency: Double?      // milliseconds
    @Published var unit: SpeedUnit = Settings.unit
}

struct MeterView: View {
    @ObservedObject var model: MeterModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            row(symbol: "arrow.down", tint: .green, text: Format.speed(model.down, unit: model.unit))
            row(symbol: "arrow.up", tint: .blue, text: Format.speed(model.up, unit: model.unit))
            row(symbol: "timer", tint: latencyTint, text: Format.latency(model.latency))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: 132, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.15)))
        .opacity(0.9)
    }

    private var latencyTint: Color {
        guard let ms = model.latency else { return .gray }
        if ms < 50 { return .green }
        if ms < 150 { return .yellow }
        return .red
    }

    private func row(symbol: String, tint: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 12)
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }
}

/// A borderless, click-through panel that floats above everything, on every Space.
final class OverlayPanel: NSPanel {
    init(model: MeterModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 132, height: 70),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let host = NSHostingView(rootView: MeterView(model: model))
        host.frame.size = host.fittingSize
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Snaps the panel into the chosen corner of the main screen's usable area.
    func place(in corner: Corner, margin: CGFloat = 12) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let size = frame.size
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .topLeft:     x = area.minX + margin; y = area.maxY - size.height - margin
        case .topRight:    x = area.maxX - size.width - margin; y = area.maxY - size.height - margin
        case .bottomLeft:  x = area.minX + margin; y = area.minY + margin
        case .bottomRight: x = area.maxX - size.width - margin; y = area.minY + margin
        }
        setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }
}
