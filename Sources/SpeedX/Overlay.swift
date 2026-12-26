import AppKit
import SwiftUI

/// Live values shown by the meter.
final class MeterModel: ObservableObject {
    static let historyLength = 60

    @Published var down: Double = 0      // bytes per second
    @Published var up: Double = 0        // bytes per second
    @Published var latency: Double?      // milliseconds
    @Published var unit: SpeedUnit = Settings.unit
    @Published var size: MeterSize = Settings.size
    @Published var style: MeterStyle = Settings.style
    @Published var downHistory: [Double] = Array(repeating: 0, count: historyLength)
    @Published var upHistory: [Double] = Array(repeating: 0, count: historyLength)
    /// A speed test is running: the latency slot says "test" (the traffic shown is the test's).
    @Published var testing = false

    var latencyText: String { testing ? "test" : Format.latency(latency) }
    var latencyTint: Color { testing ? Palette.testing : Palette.latency(latency) }
    var neonLatencyTint: Color { testing ? Palette.testing : Neon.latency(latency) }

    func push(down: Double, up: Double) {
        self.down = down
        self.up = up
        downHistory.append(down); downHistory.removeFirst(downHistory.count - Self.historyLength)
        upHistory.append(up); upHistory.removeFirst(upHistory.count - Self.historyLength)
    }
}

enum Palette {
    static let down = Color(red: 0.20, green: 0.84, blue: 0.62)   // mint
    static let up = Color(red: 0.42, green: 0.58, blue: 1.00)     // periwinkle
    static let testing = Color(red: 0.95, green: 0.62, blue: 1.00) // orchid, only during a speed test

    static func latency(_ ms: Double?) -> Color {
        guard let ms else { return .gray }
        if ms < 50 { return Color(red: 0.25, green: 0.82, blue: 0.45) }
        if ms < 150 { return Color(red: 1.00, green: 0.75, blue: 0.20) }
        return Color(red: 1.00, green: 0.35, blue: 0.35)
    }
}

extension View {
    /// Liquid Glass on macOS 26+, frosted material on older systems.
    func glassCard(radius: CGFloat) -> some View {
        glass(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// The same glass in any shape (all meter styles share it, so they look equally see-through).
    @ViewBuilder func glass<S: InsettableShape>(in shape: S) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
    }
}

struct MeterView: View {
    @ObservedObject var model: MeterModel
    /// Fixed scale for previews; nil follows the chosen meter size.
    var scaleOverride: CGFloat? = nil
    private var s: CGFloat { scaleOverride ?? model.size.scale }

    /// Space around the card so the glass edge and shadow aren't clipped by the window.
    static func outerPadding(_ scale: CGFloat) -> CGFloat { 10 * scale }

    var body: some View {
        Group {
            switch model.style {
            case .compact: compactCard
            case .full: fullCard
            case .tile: TileMeter(model: model, s: s)
            case .dial: DialMeter(model: model, s: s)
            }
        }
        .padding(Self.outerPadding(s))
        .fixedSize()
    }

    // MARK: Compact: one slim line

    private var compactCard: some View {
        HStack(spacing: 10 * s) {
            compactReading(symbol: "arrow.down", tint: Palette.down, bytes: model.down)
            compactReading(symbol: "arrow.up", tint: Palette.up, bytes: model.up)
            HStack(spacing: 4 * s) {
                Circle().fill(model.latencyTint).frame(width: 5.5 * s, height: 5.5 * s)
                    .shadow(color: model.latencyTint.opacity(0.8), radius: 2.5 * s)
                Text(model.latencyText)
                    .font(.system(size: 11.5 * s, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
            }
            .frame(width: 50 * s, alignment: .leading)
        }
        .lineLimit(1)
        .padding(.leading, 11 * s)
        .padding(.trailing, 9 * s)
        .padding(.vertical, 6 * s)
        .glassCard(radius: 13 * s)
    }

    private func compactReading(symbol: String, tint: Color, bytes: Double) -> some View {
        let parts = Format.speedParts(bytes, unit: model.unit)
        return HStack(alignment: .firstTextBaseline, spacing: 3 * s) {
            Image(systemName: symbol)
                .font(.system(size: 9 * s, weight: .black))
                .foregroundStyle(tint)
            Text(parts.value)
                .font(.system(size: 13 * s, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(.primary)
            Text(parts.unit)
                .font(.system(size: 9 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
        // Fixed width so the pill doesn't change size every second.
        .frame(width: 72 * s, alignment: .leading)
    }

    // MARK: Full: labels, big numbers and the graph

    private var fullCard: some View {
        VStack(alignment: .leading, spacing: 9 * s) {
            HStack(alignment: .top, spacing: 12 * s) {
                reading(label: "DOWN", symbol: "arrow.down", tint: Palette.down, bytes: model.down)
                reading(label: "UP", symbol: "arrow.up", tint: Palette.up, bytes: model.up)
            }
            HStack(alignment: .center, spacing: 9 * s) {
                Sparkline(down: model.downHistory, up: model.upHistory, lineWidth: 1.4 * s)
                    .frame(height: 20 * s)
                latencyPill
            }
        }
        .padding(.horizontal, 14 * s)
        .padding(.top, 11 * s)
        .padding(.bottom, 12 * s)
        .frame(width: 232 * s, alignment: .leading)
        .glassCard(radius: 20 * s)
    }

    private func reading(label: String, symbol: String, tint: Color, bytes: Double) -> some View {
        let parts = Format.speedParts(bytes, unit: model.unit)
        return VStack(alignment: .leading, spacing: 2 * s) {
            HStack(spacing: 3 * s) {
                Image(systemName: symbol).font(.system(size: 8 * s, weight: .black))
                Text(label).font(.system(size: 9 * s, weight: .bold)).tracking(1 * s)
            }
            .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 3 * s) {
                Text(parts.value)
                    .font(.system(size: 24 * s, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                Text(parts.unit)
                    .font(.system(size: 10.5 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var latencyPill: some View {
        let tint = model.latencyTint
        return HStack(spacing: 4 * s) {
            Circle().fill(tint).frame(width: 6 * s, height: 6 * s)
                .shadow(color: tint.opacity(0.8), radius: 3 * s)
            Text(model.latencyText)
                .font(.system(size: 11 * s, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 8 * s)
        .padding(.vertical, 4 * s)
        .background(Capsule().fill(tint.opacity(0.16)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.75 * s))
        .fixedSize()
    }
}

/// The last minute of download (filled) and upload (line), on one shared scale.
struct Sparkline: View {
    var down: [Double]
    var up: [Double]
    var lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            // Never scale below ~0.5 Mbps, so idle noise stays a flat line.
            let peak = max(down.max() ?? 0, up.max() ?? 0, 64_000)
            func path(_ values: [Double], closed: Bool) -> Path {
                var p = Path()
                guard values.count > 1 else { return p }
                let step = size.width / CGFloat(values.count - 1)
                let inset = lineWidth / 2
                func point(_ i: Int) -> CGPoint {
                    let y = size.height - inset - CGFloat(values[i] / peak) * (size.height - lineWidth)
                    return CGPoint(x: CGFloat(i) * step, y: y)
                }
                p.move(to: point(0))
                for i in 1..<values.count {
                    let a = point(i - 1), b = point(i)
                    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    p.addQuadCurve(to: mid, control: a)
                    if i == values.count - 1 { p.addLine(to: b) }
                }
                if closed {
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    p.addLine(to: CGPoint(x: 0, y: size.height))
                    p.closeSubpath()
                }
                return p
            }
            let fill = Gradient(colors: [Palette.down.opacity(0.45), Palette.down.opacity(0.02)])
            context.fill(path(down, closed: true),
                         with: .linearGradient(fill, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path(down, closed: false), with: .color(Palette.down),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            context.stroke(path(up, closed: false), with: .color(Palette.up),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A borderless, click-through panel that floats above everything, on every Space.
final class OverlayPanel: NSPanel {
    private let host: NSHostingView<MeterView>

    init(model: MeterModel) {
        host = NSHostingView(rootView: MeterView(model: model))
        super.init(contentRect: NSRect(x: 0, y: 0, width: 250, height: 110),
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
        alphaValue = Settings.opacity
        contentView = host
        fitToContent()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fitToContent() {
        host.layoutSubtreeIfNeeded()
        setContentSize(host.fittingSize)
    }

    /// Snaps the panel into the chosen corner of the main screen's usable area.
    func place(in corner: Corner, scale: CGFloat) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let size = frame.size
        // The view already has transparent padding; this tops it up to ~14 pt from the edge.
        let margin = max(0, 14 - MeterView.outerPadding(scale))
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .notch: return      // the notch has its own window (NotchController)
        case .topLeft:     x = area.minX + margin; y = area.maxY - size.height - margin
        case .topRight:    x = area.maxX - size.width - margin; y = area.maxY - size.height - margin
        case .bottomLeft:  x = area.minX + margin; y = area.minY + margin
        case .bottomRight: x = area.maxX - size.width - margin; y = area.minY + margin
        }
        setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }
}
