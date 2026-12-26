import SwiftUI

/// The Speed Test tab: a live gauge, the steps, the engine choice and the results.
struct SpeedTestView: View {
    @ObservedObject var state: AppState
    @ObservedObject var test: SpeedTestController

    var body: some View {
        VStack(spacing: 12) {
            hero
            engineNote
            results
        }
    }

    // MARK: Hero: gauge, steps, button

    private var hero: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.24),
                                              Color(red: 0.06, green: 0.22, blue: 0.36),
                                              Color(red: 0.07, green: 0.40, blue: 0.40)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(gaugeTint.opacity(0.28)).frame(width: 190).blur(radius: 50).offset(x: -95, y: 0)
            Circle().fill(Color.white.opacity(0.07)).frame(width: 150).blur(radius: 30).offset(x: 140, y: -70)
            HStack(alignment: .center, spacing: 20) {
                Gauge(speed: gaugeSpeed, tint: gaugeTint, progress: test.isRunning ? test.progress : nil,
                      caption: gaugeCaption, unit: state.unit, footnote: gaugeFootnote)
                    .frame(width: 178, height: 178)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("TEST WITH").font(.system(size: 9.5, weight: .bold)).tracking(1).foregroundStyle(.secondary)
                        Picker("", selection: $test.engine) {
                            ForEach(TestEngine.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        .disabled(test.isRunning)
                    }
                    steps
                    button
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 236)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
    }

    private var gaugeSpeed: Double? {
        switch test.phase {
        case .download, .upload: return test.liveSpeed
        case .connection, .latency: return 0
        default: return test.latest?.download
        }
    }

    private var gaugeTint: Color { test.phase == .upload ? Palette.up : Palette.down }

    private var gaugeCaption: String {
        switch test.phase {
        case .download: return "DOWNLOAD"
        case .upload: return "UPLOAD"
        case .connection, .latency: return "GETTING READY"
        default: return test.latest == nil ? "READY" : "DOWNLOAD"
        }
    }

    private var gaugeFootnote: String? {
        if test.isRunning { return "\(Int((test.progress * 100).rounded()))%" }
        guard let r = test.latest else { return nil }
        return "↑ " + Format.speed(r.upload, unit: state.unit)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            StepRow(title: "Connection", state: stepState(1))
            StepRow(title: "Latency & jitter", state: stepState(2))
            StepRow(title: "Download", state: stepState(3))
            StepRow(title: "Upload", state: stepState(4))
            if case .failed(let message) = test.phase {
                Text(message)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stepState(_ n: Int) -> StepRow.State {
        let current: Int
        switch test.phase {
        case .idle: return .pending
        case .failed: return n < test.failedStep ? .done : n == test.failedStep ? .failed : .pending
        case .done: return .done
        case .connection: current = 1
        case .latency: current = 2
        case .download: current = 3
        case .upload: current = 4
        }
        return n < current ? .done : n == current ? .active : .pending
    }

    @ViewBuilder private var button: some View {
        if test.isRunning {
            Button { test.cancel() } label: {
                Text("Cancel").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        } else {
            Button { test.start() } label: {
                Label(test.phase.isFailed ? "Try Again" : test.latest == nil ? "Start Test" : "Test Again",
                      systemImage: test.phase.isFailed ? "arrow.clockwise" : "bolt.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.down.opacity(0.9))
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: The line under the hero

    private var engineNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: test.engine == .mlab ? "eye" : "apple.logo")
                .font(.system(size: 10.5, weight: .semibold))
            Text(test.isRunning && !test.server.isEmpty ? "Testing against \(test.server)." : test.engine.detail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .animation(.snappy, value: test.engine)
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(test.isRunning && test.latest != nil ? "PREVIOUS TEST" : "RESULTS")
                    .font(.system(size: 10.5, weight: .bold)).tracking(1.1)
                    .foregroundStyle(.secondary)
                Spacer()
                if let r = test.latest {
                    Text("\(r.engine.title) · \(Self.when(r.date))")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            if let r = test.latest {
                ResultGrid(r: r, unit: state.unit)
                    .opacity(test.isRunning ? 0.45 : 1)
                footer(r)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
                    Text("Run a test to see your download and upload speed, latency (quiet and busy), jitter, packet loss and your Wi-Fi or Ethernet link.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 14)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18)
    }

    private func footer(_ r: SpeedTestResult) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Server: \(r.server)", systemImage: "server.rack")
            if let p = test.previous {
                Label("Before: ↓ \(Format.speed(p.download, unit: state.unit))  ↑ \(Format.speed(p.upload, unit: state.unit))  ·  \(p.engine.title), \(Self.when(p.date))",
                      systemImage: "clock.arrow.circlepath")
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter()
        f.doesRelativeDateFormatting = true
        f.dateStyle = Calendar.current.isDateInToday(d) || Calendar.current.isDateInYesterday(d) ? .medium : .short
        f.timeStyle = .short
        return f.string(from: d)
    }
}

// MARK: - Gauge

private struct Gauge: View {
    var speed: Double?          // bytes per second; nil = nothing yet
    var tint: Color
    var progress: Double?       // shown as an outer ring while running
    var caption: String
    var unit: SpeedUnit
    var footnote: String?

    var body: some View {
        let fraction = Level.fraction(speed ?? 0)
        let parts = speed.map { Format.speedParts($0, unit: unit) }
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(135))
                .padding(12)
            Circle().trim(from: 0, to: 0.75 * fraction)
                .stroke(LinearGradient(colors: [tint.opacity(0.65), tint], startPoint: .bottomLeading, endPoint: .topTrailing),
                        style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(135))
                .shadow(color: tint.opacity(0.7), radius: 8)
                .padding(12)
            if let progress {
                Circle().trim(from: 0, to: progress)
                    .stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1)
            }
            VStack(spacing: 1) {
                Text(caption)
                    .font(.system(size: 9.5, weight: .bold)).tracking(1.2)
                    .foregroundStyle(tint)
                Text(parts?.value ?? "—")
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(parts?.unit ?? " ")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 118)
            if let footnote {
                Text(footnote)
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
                    .offset(y: 70)
            }
        }
    }
}

private struct StepRow: View {
    enum State { case pending, active, done, failed }
    var title: String
    var state: State

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                switch state {
                case .pending:
                    Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                case .active:
                    ProgressView().controlSize(.mini)
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.down)
                case .failed:
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.4))
                }
            }
            .frame(width: 14, height: 14)
            Text(title)
                .font(.system(size: 12, weight: state == .active ? .semibold : .medium))
                .foregroundStyle(state == .pending ? .secondary : .primary)
        }
    }
}

// MARK: - Result grid

private struct ResultGrid: View {
    let r: SpeedTestResult
    let unit: SpeedUnit

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                speedTile("Download", "arrow.down", Palette.down, r.download)
                speedTile("Upload", "arrow.up", Palette.up, r.upload)
            }
            HStack(spacing: 8) {
                Tile(label: "Latency", symbol: "timer", tint: Palette.latency(r.idleLatency),
                     value: Format.latency(r.idleLatency), detail: "When the line is quiet")
                Tile(label: "Under load", symbol: "waveform.path.ecg", tint: color(Grading.loaded(r.loadedWorst)),
                     value: Format.latency(r.loadedWorst), detail: "↓ \(Format.latency(r.loadedDown))  ·  ↑ \(Format.latency(r.loadedUp))",
                     grade: Grading.loaded(r.loadedWorst))
            }
            HStack(spacing: 8) {
                Tile(label: "Jitter & loss", symbol: "chart.xyaxis.line", tint: color(Grading.stability(jitter: r.jitter, loss: r.loss)),
                     value: Format.latency(r.jitter), detail: "\(Self.percent(r.loss)) packet loss",
                     grade: Grading.stability(jitter: r.jitter, loss: r.loss))
                Tile(label: "Connection", symbol: r.link.kind.symbol, tint: .primary,
                     value: r.link.kind == .ethernet ? "Ethernet (LAN)" : r.link.kind.title,
                     detail: r.link.interface + (r.link.expensive ? " · metered" : ""))
            }
            linkTile
        }
    }

    private func speedTile(_ label: String, _ symbol: String, _ tint: Color, _ bytes: Double) -> some View {
        let p = Format.speedParts(bytes, unit: unit)
        let other = Format.speed(bytes, unit: unit == .bits ? .bytes : .bits)
        return VStack(alignment: .leading, spacing: 3) {
            TileHeader(label: label, symbol: symbol, tint: tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(p.value).font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                Text(p.unit).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
            }
            Text("= \(other)").font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
        .tileBackground()
    }

    @ViewBuilder private var linkTile: some View {
        if let w = r.link.wifi {
            Tile(label: "Wi-Fi link", symbol: "dot.radiowaves.left.and.right", tint: color(w.signalGrade),
                 value: "\(w.rssi) dBm · \(w.signalTitle) signal",
                 detail: "\(w.band) · channel \(w.channel) · \(Int(w.txRate.rounded())) Mbps link rate · \(w.standard) · noise \(w.noise) dBm",
                 grade: w.signalGrade)
        } else if let s = r.link.linkSpeedMbps {
            Tile(label: "Ethernet link", symbol: "cable.connector.horizontal", tint: .primary,
                 value: s >= 1000 ? String(format: "%g Gbps", s / 1000) : "\(Int(s)) Mbps",
                 detail: "Speed the cable link negotiated")
        } else {
            Tile(label: "Link", symbol: "link", tint: .secondary, value: "—", detail: "No link details for this connection")
        }
    }

    private func color(_ g: Grade?) -> Color {
        switch g {
        case .good: return Color(red: 0.25, green: 0.82, blue: 0.45)
        case .fair: return Color(red: 1.00, green: 0.72, blue: 0.20)
        case .poor: return Color(red: 1.00, green: 0.38, blue: 0.36)
        case nil: return .secondary
        }
    }

    static func percent(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v == 0 || v >= 10 ? String(format: "%.0f%%", v) : String(format: "%.1f%%", v)
    }
}

private struct TileHeader: View {
    var label: String
    var symbol: String
    var tint: Color
    var grade: Grade? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(tint)
            Text(label.uppercased()).font(.system(size: 9.5, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let grade {
                Text(grade.title)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(Capsule().fill(tint.opacity(0.16)))
            }
        }
    }
}

private struct Tile: View {
    var label: String
    var symbol: String
    var tint: Color
    var value: String
    var detail: String
    var grade: Grade? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            TileHeader(label: label, symbol: symbol, tint: tint, grade: grade)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(detail)
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .tileBackground()
    }
}

private extension View {
    func tileBackground() -> some View {
        padding(.horizontal, 11).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}
