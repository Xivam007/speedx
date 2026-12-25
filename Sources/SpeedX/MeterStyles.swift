import SwiftUI

// The Tile and Dial meter styles: solid dark faces with neon accents.

enum Neon {
    static let lime = Color(red: 0.66, green: 0.95, blue: 0.20)
    static let limeDim = Color(red: 0.30, green: 0.33, blue: 0.24)
    static let purple = Color(red: 0.64, green: 0.47, blue: 1.00)
    static let tickDim = Color.white.opacity(0.14)

    static func latency(_ ms: Double?) -> Color {
        guard let ms else { return .gray }
        if ms < 50 { return lime }
        if ms < 150 { return Color(red: 1.00, green: 0.76, blue: 0.22) }
        return Color(red: 1.00, green: 0.36, blue: 0.36)
    }
}

/// How full a level meter is for a speed, on a log scale:
/// 1 KB/s and below = empty, 125 MB/s (1 Gbps) = full.
enum Level {
    static func fraction(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 1_000 else { return 0 }
        return min(1, log10(bytesPerSecond / 1_000) / log10(125_000))
    }
}

/// Dark rounded face with a graphite rim, shared by Tile and Dial.
struct DarkFace<S: InsettableShape>: View {
    let shape: S
    let s: CGFloat

    var body: some View {
        shape
            .fill(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.055)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.inset(by: 1.6 * s).strokeBorder(Color.black.opacity(0.9), lineWidth: 1 * s))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.07)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 1.6 * s))
            .shadow(color: .black.opacity(0.35), radius: 7 * s, y: 3 * s)
    }
}

/// A single glowing line of the last minute of values.
struct NeonLine: View {
    var values: [Double]
    var color: Color
    var lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            let peak = max(values.max() ?? 0, 64_000)   // idle noise stays flat
            var path = Path()
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(values.count - 1)
            func point(_ i: Int) -> CGPoint {
                CGPoint(x: CGFloat(i) * step,
                        y: size.height - lineWidth - CGFloat(values[i] / peak) * (size.height - lineWidth * 2))
            }
            path.move(to: point(0))
            for i in 1..<values.count {
                let a = point(i - 1), b = point(i)
                path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
                if i == values.count - 1 { path.addLine(to: b) }
            }
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: lineWidth * 2))
                glow.stroke(path, with: .color(color.opacity(0.7)), style: style)
            }
            context.stroke(path, with: .color(color), style: style)
        }
    }
}

// MARK: - Tile

/// Square card: big download number, vertical level bars, graph, upload and latency footer.
struct TileMeter: View {
    @ObservedObject var model: MeterModel
    let s: CGFloat

    var body: some View {
        let down = Format.speedParts(model.down, unit: model.unit)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 15 * s, weight: .semibold))
                        .foregroundStyle(Neon.lime)
                        .shadow(color: Neon.lime.opacity(0.6), radius: 3 * s)
                    Text(down.value)
                        .font(.system(size: 50 * s, weight: .bold).monospacedDigit())
                        .tracking(-1.5 * s)
                        .lineLimit(1).minimumScaleFactor(0.45)
                        .contentTransition(.numericText())
                        .foregroundStyle(.white)
                        .padding(.top, 1 * s)
                    Text(down.unit)
                        .font(.system(size: 14 * s, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.top, -4 * s)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                LevelBars(fraction: Level.fraction(model.down), count: 12, s: s)
            }
            NeonLine(values: model.downHistory, color: Neon.lime, lineWidth: 1.5 * s)
                .frame(height: 18 * s)
                .padding(.top, 8 * s)
            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(height: max(0.5, 0.6 * s))
                .padding(.horizontal, -6 * s)
                .padding(.vertical, 8 * s)
            HStack(spacing: 5 * s) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(Neon.purple)
                Text(Format.speed(model.up, unit: model.unit))
                    .font(.system(size: 12.5 * s, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                Spacer(minLength: 4 * s)
                Circle().fill(Neon.latency(model.latency)).frame(width: 6 * s, height: 6 * s)
                    .shadow(color: Neon.latency(model.latency).opacity(0.7), radius: 2.5 * s)
                Text(Format.latency(model.latency))
                    .font(.system(size: 12.5 * s, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 15 * s)
        .padding(.top, 14 * s)
        .padding(.bottom, 13 * s)
        .frame(width: 176 * s, height: 176 * s)
        .background(DarkFace(shape: RoundedRectangle(cornerRadius: 34 * s, style: .continuous), s: s))
    }
}

/// Vertical stack of bars that light up from the bottom.
struct LevelBars: View {
    var fraction: Double
    var count: Int
    let s: CGFloat

    var body: some View {
        let lit = Int((fraction * Double(count)).rounded(.up))
        VStack(spacing: 4.4 * s) {
            ForEach(0..<count, id: \.self) { i in
                let on = (count - i) <= lit
                Capsule()
                    .fill(on ? Neon.lime : Neon.limeDim)
                    .frame(width: 15 * s, height: 2.8 * s)
                    .shadow(color: on ? Neon.lime.opacity(0.75) : .clear, radius: 3 * s)
            }
        }
        .padding(.top, 2 * s)
        .animation(.snappy(duration: 0.3), value: lit)
    }
}

// MARK: - Dial

/// Round gauge: download ticks fill up the left side, upload ticks the right side.
struct DialMeter: View {
    @ObservedObject var model: MeterModel
    let s: CGFloat

    var body: some View {
        let d = 184 * s
        let down = Format.speedParts(model.down, unit: model.unit)
        let up = Format.speedParts(model.up, unit: model.unit)
        ZStack {
            DarkFace(shape: Circle(), s: s)
            DialTicks(down: Level.fraction(model.down), up: Level.fraction(model.up), s: s)
                .animation(.snappy(duration: 0.4), value: model.down)
            VStack(spacing: 0) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 15 * s, weight: .semibold))
                    .foregroundStyle(Neon.lime)
                    .shadow(color: Neon.lime.opacity(0.6), radius: 3 * s)
                Text(down.value)
                    .font(.system(size: 46 * s, weight: .medium).monospacedDigit())
                    .tracking(-1 * s)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                Text(down.unit)
                    .font(.system(size: 13 * s, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, -3 * s)
                HStack(spacing: 7 * s) {
                    HStack(spacing: 3 * s) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10.5 * s, weight: .semibold))
                            .foregroundStyle(Neon.purple)
                        Text(up.value)
                            .font(.system(size: 11.5 * s, weight: .medium).monospacedDigit())
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)
                        // The unit is only repeated (small) when it differs from the big number's.
                        if up.unit != down.unit {
                            Text(up.unit)
                                .font(.system(size: 8.5 * s, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    HStack(spacing: 4 * s) {
                        Circle().fill(Neon.latency(model.latency)).frame(width: 5.5 * s, height: 5.5 * s)
                            .shadow(color: Neon.latency(model.latency).opacity(0.7), radius: 2.5 * s)
                        Text(Format.latency(model.latency))
                            .font(.system(size: 11.5 * s, weight: .regular).monospacedDigit())
                            .contentTransition(.numericText())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The ring is narrower this low down; keep the line inside the ticks.
                .frame(maxWidth: d * 0.58)
                .padding(.top, 7 * s)
            }
            .frame(width: d * 0.64)
        }
        .frame(width: d, height: d)
    }
}

/// The ring of ticks. Clock positions: download fills 7 → 12 o'clock,
/// upload fills 12 → 5 o'clock, the bottom stays dim.
struct DialTicks: View {
    var down: Double
    var up: Double
    let s: CGFloat
    private let count = 72

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = size.width / 2 - 11 * s
            let inner = outer - 8 * s
            var lime = Path(), purple = Path(), dim = Path()
            for i in 0..<count {
                let deg = Double(i) / Double(count) * 360   // 0 = 12 o'clock, clockwise
                let a = deg * .pi / 180
                var tick = Path()
                tick.move(to: CGPoint(x: c.x + inner * sin(a), y: c.y - inner * cos(a)))
                tick.addLine(to: CGPoint(x: c.x + outer * sin(a), y: c.y - outer * cos(a)))
                if deg >= 210, (deg - 210) / 150 < down {
                    lime.addPath(tick)
                } else if deg < 150, deg / 150 < up {
                    purple.addPath(tick)
                } else {
                    dim.addPath(tick)
                }
            }
            let style = StrokeStyle(lineWidth: 2.6 * s, lineCap: .round)
            context.stroke(dim, with: .color(Neon.tickDim), style: style)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 3 * s))
                glow.stroke(lime, with: .color(Neon.lime.opacity(0.8)), style: style)
                glow.stroke(purple, with: .color(Neon.purple.opacity(0.8)), style: style)
            }
            context.stroke(lime, with: .color(Neon.lime), style: style)
            context.stroke(purple, with: .color(Neon.purple), style: style)
        }
    }
}
