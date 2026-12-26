import AppKit
import SwiftUI

// The notch island: the meter split around the MacBook's notch, in black so it looks like part
// of the hardware. Hovering grows it into a small panel with a Test button; a running speed test
// shows its progress in the "ears"; a finished test slides out for a few seconds.
// macOS has no Dynamic Island API: this is a borderless window drawn over the notch.

/// Where the notch is, or where a pretend one goes on screens without one.
struct NotchGeometry: Equatable {
    var notchWidth: CGFloat     // 0 on screens without a notch
    var height: CGFloat         // the notch's height, or the menu bar's
    var hasNotch: Bool { notchWidth > 0 }

    /// The built-in display when it has a notch, otherwise the main screen.
    static func current() -> (screen: NSScreen, geometry: NotchGeometry, centerX: CGFloat)? {
        // SPEEDX_NO_NOTCH=1 pretends there's no notch, to check the pill that other screens get.
        let pretend = ProcessInfo.processInfo.environment["SPEEDX_NO_NOTCH"] != nil
        let notched = pretend ? nil : NSScreen.screens.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil }
        guard let screen = notched ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        if notched != nil, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return (screen, NotchGeometry(notchWidth: width, height: screen.safeAreaInsets.top),
                    screen.frame.minX + left.width + width / 2)
        }
        let bar = screen.frame.maxY - screen.visibleFrame.maxY      // 0 when the menu bar hides itself
        return (screen, NotchGeometry(notchWidth: 0, height: min(max(bar, 24), 32)), screen.frame.midX)
    }

    /// A notch of the same proportions for the preview in the window.
    static let preview = NotchGeometry(notchWidth: 118, height: 28)
}

/// What the island is doing right now.
final class IslandState: ObservableObject {
    @Published var hovering = false
    @Published var banner: SpeedTestResult?     // a test that just finished, shown for a few seconds
    @Published var link: LinkInfo?
    var open: Bool { hovering || banner != nil }
}

/// Sizes, derived from the notch and the chosen meter size (which only nudges the text).
struct IslandLayout {
    let geometry: NotchGeometry
    let scale: CGFloat

    init(_ geometry: NotchGeometry, size: MeterSize) {
        self.geometry = geometry
        // Small … Extra Large becomes 0.92 … 1.12: the ears can't grow much taller than the notch.
        scale = min(max(0.92 + (size.scale - 1) * 0.36, 0.9), 1.14)
    }

    var earWidth: CGFloat { (geometry.hasNotch ? 86 : 84) * scale }
    var gap: CGFloat { geometry.hasNotch ? geometry.notchWidth : 10 }
    var shoulder: CGFloat { geometry.hasNotch ? 6 : 0 }
    var closedWidth: CGFloat { gap + 2 * earWidth + 2 * shoulder }
    var openWidth: CGFloat { max(closedWidth + 36, 404) }
    var openHeight: CGFloat { geometry.height + 124 }
    /// The window is always big enough for the open island plus its shadow.
    var windowSize: CGSize { CGSize(width: openWidth + 60, height: openHeight + 40) }
}

// MARK: - Shape

/// Flat across the top, concave "shoulders" where it meets the screen edge, rounded bottom corners.
struct NotchShape: Shape {
    var shoulder: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, bottomRadius) }
        set { shoulder = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let s = min(shoulder, w / 4), r = min(bottomRadius, h / 2, (w - 2 * s) / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: s, y: s), control: CGPoint(x: s, y: 0))
        p.addLine(to: CGPoint(x: s, y: h - r))
        p.addQuadCurve(to: CGPoint(x: s + r, y: h), control: CGPoint(x: s, y: h))
        p.addLine(to: CGPoint(x: w - s - r, y: h))
        p.addQuadCurve(to: CGPoint(x: w - s, y: h - r), control: CGPoint(x: w - s, y: h))
        p.addLine(to: CGPoint(x: w - s, y: s))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - s, y: 0))
        p.closeSubpath()
        return p
    }
}

// MARK: - The island

struct NotchIslandView: View {
    let layout: IslandLayout
    @ObservedObject var island: IslandState
    @ObservedObject var meter: MeterModel
    @ObservedObject var test: SpeedTestController
    var onOpenWindow: () -> Void = {}

    private var unit: SpeedUnit { meter.unit }
    private var g: NotchGeometry { layout.geometry }
    private var k: CGFloat { layout.scale }
    private var open: Bool { island.open }
    private let dim = Color.white.opacity(0.55)

    var body: some View {
        let w = open ? layout.openWidth : layout.closedWidth
        let h = open ? layout.openHeight : g.height
        VStack(spacing: 0) {
            ears.frame(height: g.height)
            if open {
                panel
                    .padding(.horizontal, layout.shoulder + 18)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .frame(width: w, height: h, alignment: .top)
        .background(NotchShape(shoulder: layout.shoulder, bottomRadius: open ? 24 : (g.hasNotch ? 11 : g.height / 2))
            .fill(Color.black))
        .clipShape(NotchShape(shoulder: layout.shoulder, bottomRadius: open ? 24 : (g.hasNotch ? 11 : g.height / 2)))
        .shadow(color: .black.opacity(open ? 0.5 : 0), radius: 16, y: 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: open)
        .animation(.snappy, value: test.isRunning)
    }

    // MARK: Ears

    private var ears: some View {
        HStack(spacing: 0) {
            Group { if test.isRunning { progressEar } else { reading("arrow.down", Palette.down, meter.down) } }
                .frame(width: layout.earWidth)
            Color.clear.frame(width: layout.gap)
            Group { if test.isRunning { liveEar } else { upEar } }
                .frame(width: layout.earWidth)
        }
        .padding(.horizontal, layout.shoulder)
        .padding(.top, g.hasNotch ? 1 : 0)
    }

    private func reading(_ symbol: String, _ tint: Color, _ bytes: Double) -> some View {
        let parts = Format.speedParts(bytes, unit: unit)
        return HStack(alignment: .firstTextBaseline, spacing: 3 * k) {
            Image(systemName: symbol).font(.system(size: 9.5 * k, weight: .black)).foregroundStyle(tint)
            Text(parts.value)
                .font(.system(size: 13 * k, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(.white)
            Text(parts.unit).font(.system(size: 9 * k, weight: .semibold, design: .rounded)).foregroundStyle(dim)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private var upEar: some View {
        HStack(spacing: 6 * k) {
            reading("arrow.up", Palette.up, meter.up)
            Circle().fill(meter.latencyTint).frame(width: 6 * k, height: 6 * k)
                .shadow(color: meter.latencyTint.opacity(0.9), radius: 3 * k)
        }
    }

    private var progressEar: some View {
        HStack(spacing: 5 * k) {
            ProgressRing(progress: test.progress, tint: Palette.testing, lineWidth: 2.2 * k)
                .frame(width: 13 * k, height: 13 * k)
            Text("\(Int((test.progress * 100).rounded()))%")
                .font(.system(size: 12.5 * k, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(.white)
        }
    }

    @ViewBuilder private var liveEar: some View {
        switch test.phase {
        case .download: reading("arrow.down", Palette.down, test.liveSpeed)
        case .upload: reading("arrow.up", Palette.up, test.liveSpeed)
        default:
            HStack(spacing: 4 * k) {
                Image(systemName: "bolt.fill").font(.system(size: 9.5 * k, weight: .black)).foregroundStyle(Palette.testing)
                Text(test.phase == .latency ? "ping" : "test")
                    .font(.system(size: 12.5 * k, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            }
        }
    }

    // MARK: Panel

    @ViewBuilder private var panel: some View {
        if test.isRunning {
            testingPanel
        } else if let r = island.banner {
            resultPanel(r)
        } else {
            livePanel
        }
    }

    private var livePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                big("arrow.down", Palette.down, meter.down)
                big("arrow.up", Palette.up, meter.up)
                Spacer(minLength: 0)
                latencyPill
            }
            Sparkline(down: meter.downHistory, up: meter.upHistory, lineWidth: 1.5)
                .frame(height: 28)
            HStack(spacing: 8) {
                connectionLabel
                Spacer(minLength: 4)
                EngineSwitch(engine: $test.engine)
                Button { test.start() } label: {
                    Label("Test", systemImage: "bolt.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(Capsule().fill(Palette.down))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .help("Run a speed test with \(test.engine.title)")
                iconButton("gearshape.fill", help: "Open SpeedX", action: onOpenWindow)
            }
        }
    }

    private var testingPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(test.phase.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(test.runningEngine.title) · \(Int((test.progress * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(dim)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(LinearGradient(colors: [Palette.down, Palette.testing], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * test.progress))
                }
            }
            .frame(height: 5)
            HStack(alignment: .firstTextBaseline) {
                let upload = test.phase == .upload
                let parts = Format.speedParts(test.liveSpeed, unit: unit)
                Image(systemName: upload ? "arrow.up" : "arrow.down")
                    .font(.system(size: 14, weight: .black)).foregroundStyle(upload ? Palette.up : Palette.down)
                Text(test.phase == .download || upload ? parts.value : "—")
                    .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text(test.phase == .download || upload ? parts.unit : "")
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(dim)
                Spacer()
                Button("Cancel") { test.cancel() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
            }
            if !test.server.isEmpty {
                Text("Testing against \(test.server)")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(dim).lineLimit(1)
            }
        }
    }

    private func resultPanel(_ r: SpeedTestResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.down)
                Text("Speed test done").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(r.engine.title) · \(r.link.kind.title)")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(dim)
            }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                big("arrow.down", Palette.down, r.download, size: 26)
                big("arrow.up", Palette.up, r.upload, size: 26)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                chip("Latency \(Format.latency(r.idleLatency))", tint: .white)
                if let worst = r.loadedWorst, let grade = Grading.loaded(worst) {
                    chip("Under load \(Format.latency(worst)) · \(grade.title)", tint: grade.color)
                }
                Spacer(minLength: 0)
                iconButton("arrow.up.right.square", help: "See the details", action: onOpenWindow)
            }
        }
    }

    // MARK: Pieces

    private func big(_ symbol: String, _ tint: Color, _ bytes: Double, size: CGFloat = 22) -> some View {
        let parts = Format.speedParts(bytes, unit: unit)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol).font(.system(size: size * 0.5, weight: .black)).foregroundStyle(tint)
            Text(parts.value)
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
            Text(parts.unit).font(.system(size: size * 0.45, weight: .semibold, design: .rounded)).foregroundStyle(dim)
        }
        .lineLimit(1)
    }

    private var latencyPill: some View {
        let tint = meter.latencyTint
        return HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6).shadow(color: tint.opacity(0.9), radius: 3)
            Text(Format.latency(meter.latency))
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.16)))
    }

    private var connectionLabel: some View {
        let link = island.link
        let symbol = link?.kind == .ethernet ? "cable.connector" : link?.kind == .offline ? "wifi.slash" : "wifi"
        var text = link?.kind.title ?? "Network"
        if let wifi = link?.wifi { text += " · \(wifi.band)" }
        if link?.expensive == true { text += " · metered" }
        return Label(text, systemImage: symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(dim)
            .lineLimit(1)
    }

    private func chip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.1)))
            .lineLimit(1)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Apple | M-Lab, small enough for the island.
private struct EngineSwitch: View {
    @Binding var engine: TestEngine

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TestEngine.allCases, id: \.self) { e in
                Button { withAnimation(.snappy) { engine = e } } label: {
                    Text(e.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(engine == e ? Color.white.opacity(0.2) : .clear))
                        .foregroundStyle(engine == e ? Color.white : Color.white.opacity(0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .help(engine == .mlab ? "M-Lab publishes every test, including your IP address, as open data" : "Apple's networkQuality, built into macOS")
    }
}

struct ProgressRing: View {
    var progress: Double
    var tint: Color
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.02, progress))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

extension Grade {
    var color: Color {
        switch self {
        case .good: return Color(red: 0.35, green: 0.85, blue: 0.5)
        case .fair: return Color(red: 1.0, green: 0.75, blue: 0.25)
        case .poor: return Color(red: 1.0, green: 0.42, blue: 0.4)
        }
    }
}

// MARK: - Window

/// Takes clicks on its first press, even though the panel never becomes the key window.
private final class FirstClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The borderless window over the notch. It lets clicks through until the island opens under the pointer.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Windows are normally pushed below the menu bar; this one belongs on top of it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the notch window: placement, hover, and the result banner.
final class NotchController {
    let island = IslandState()
    private let panel = NotchPanel()
    private let state: AppState
    private let meter: MeterModel
    private var layout = IslandLayout(.preview, size: .medium)
    private var origin = CGPoint.zero           // the window's bottom-left corner on screen
    private var monitors: [Any] = []
    private var pendingOpen: DispatchWorkItem?
    private var pendingClose: DispatchWorkItem?
    private var bannerTimer: DispatchWorkItem?
    var onOpenWindow: () -> Void = {}
    private(set) var isShown = false
    /// Held open regardless of the pointer (SPEEDX_ISLAND=open, for screenshots).
    var pinned = false

    init(state: AppState, meter: MeterModel) {
        self.state = state
        self.meter = meter
    }

    func show() {
        relayout()
        panel.orderFrontRegardless()
        isShown = true
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.mouseMoved() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.mouseMoved(); return e }) { monitors.append(m) }
        panel.acceptsMouseMovedEvents = true
    }

    func hide() {
        panel.orderOut(nil)
        isShown = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        setHovering(false)
    }

    /// Fits the window to the current screen, notch and meter size.
    func relayout() {
        guard let current = NotchGeometry.current() else { return }
        layout = IslandLayout(current.geometry, size: state.size)
        let size = layout.windowSize
        origin = CGPoint(x: (current.centerX - size.width / 2).rounded(), y: current.screen.frame.maxY - size.height)
        let view = NotchIslandView(layout: layout, island: island, meter: meter, test: state.test,
                                   onOpenWindow: { [weak self] in self?.openWindow() })
        if let host = panel.contentView as? FirstClickHostingView<NotchIslandView> {
            host.rootView = view
        } else {
            panel.contentView = FirstClickHostingView(rootView: view)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    /// A finished test slides out of the notch for a few seconds.
    func showResult(_ result: SpeedTestResult) {
        guard isShown else { return }
        island.banner = result
        bannerTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.island.hovering else { return }
            self.island.banner = nil
        }
        bannerTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func openWindow() {
        setHovering(false)
        island.banner = nil
        onOpenWindow()
    }

    // MARK: Hover

    /// The area that counts as "on the island", in screen coordinates.
    private func hotRect() -> CGRect {
        let size = layout.windowSize
        let w = island.hovering ? layout.openWidth : layout.closedWidth
        let h = island.hovering ? layout.openHeight : layout.geometry.height
        let x = origin.x + (size.width - w) / 2
        let rect = CGRect(x: x, y: origin.y + size.height - h, width: w, height: h)
        // A little slack once open, so the pointer can wander to the edge without closing it.
        return island.hovering ? rect.insetBy(dx: -8, dy: -10) : rect
    }

    private func mouseMoved() {
        guard !pinned else { return }
        let inside = hotRect().contains(NSEvent.mouseLocation)
        if inside {
            pendingClose?.cancel(); pendingClose = nil
            guard !island.hovering, pendingOpen == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingOpen = nil
                if self.hotRect().contains(NSEvent.mouseLocation) { self.setHovering(true) }
            }
            pendingOpen = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        } else {
            pendingOpen?.cancel(); pendingOpen = nil
            guard island.hovering, pendingClose == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingClose = nil
                if !self.hotRect().contains(NSEvent.mouseLocation) { self.setHovering(false) }
            }
            pendingClose = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    func setHovering(_ on: Bool) {
        guard island.hovering != on else { return }
        island.hovering = on
        panel.ignoresMouseEvents = !on
        if on {
            Task { @MainActor [weak self] in self?.island.link = await LinkProbe.current() }
        } else {
            island.banner = nil     // a result the pointer kept open goes away with it
        }
    }
}
