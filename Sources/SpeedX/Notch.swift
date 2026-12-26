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
    /// The round dropdown that hangs from the notch on hover.
    static let dial: CGFloat = 150
    static let neck: CGFloat = 8
    var openWidth: CGFloat { max(closedWidth, Self.dial) }
    var openHeight: CGFloat { geometry.height + Self.neck + Self.dial + 2 }
    /// The window is always big enough for the open island plus its shadow.
    var windowSize: CGSize { CGSize(width: openWidth + 60, height: openHeight + 40) }
}

// MARK: - Shape

/// The short black neck between the ears and the dial, flaring into both so they read as one shape.
struct NeckShape: Shape {
    var flare: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, f = min(flare, w / 4, h / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: f, y: f), control: CGPoint(x: f, y: 0))
        p.addLine(to: CGPoint(x: f, y: h - f))
        p.addQuadCurve(to: CGPoint(x: 0, y: h), control: CGPoint(x: f, y: h))
        p.addLine(to: CGPoint(x: w, y: h))
        p.addQuadCurve(to: CGPoint(x: w - f, y: h - f), control: CGPoint(x: w - f, y: h))
        p.addLine(to: CGPoint(x: w - f, y: f))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - f, y: 0))
        p.closeSubpath()
        return p
    }
}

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
        VStack(spacing: 0) {
            ears
                .frame(width: layout.closedWidth, height: g.height)
                .background(NotchShape(shoulder: layout.shoulder, bottomRadius: g.hasNotch ? 11 : g.height / 2)
                    .fill(Color.black))
            if open {
                VStack(spacing: 0) {
                    NeckShape(flare: 9).fill(Color.black)
                        .frame(width: 40, height: IslandLayout.neck + 3)
                    dial.padding(.top, -1)
                }
                .padding(.top, -1)
                .transition(.scale(scale: 0.25, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(width: layout.openWidth, height: layout.openHeight, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: open)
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

    // MARK: Dial

    private let ringInset: CGFloat = 8
    private let ringWidth: CGFloat = 5

    private var dial: some View {
        ZStack {
            Circle().fill(Color.black)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
            ring.padding(ringInset)
            Group {
                if test.isRunning { testingFace }
                else if let r = island.banner { resultFace(r) }
                else { idleFace }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
        .frame(width: IslandLayout.dial, height: IslandLayout.dial)
        .animation(.snappy, value: island.banner?.id)
    }

    /// Left half: download, filling upwards. Right half: upload, filling downwards. Log scale, like the Dial style.
    @ViewBuilder private var ring: some View {
        let track = Color.white.opacity(0.12)
        let lo = 0.27, span = 0.46        // leaves small gaps at 12 and 6 o'clock
        if test.isRunning {
            ZStack {
                Circle().stroke(track, lineWidth: ringWidth)
                Circle().trim(from: 0, to: max(0.01, test.progress))
                    .stroke(LinearGradient(colors: [Palette.down, Palette.testing], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        } else {
            let done = island.banner != nil
            let down = done ? 1 : Level.fraction(meter.down)
            let up = done ? 1 : Level.fraction(meter.up)
            ZStack {
                Circle().trim(from: lo, to: lo + span).stroke(track, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                Circle().trim(from: lo, to: lo + span).stroke(track, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(180))
                Circle().trim(from: lo, to: lo + span * max(0.02, down))
                    .stroke(Palette.down, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .shadow(color: Palette.down.opacity(0.6), radius: 3)
                Circle().trim(from: lo, to: lo + span * max(0.02, up))
                    .stroke(Palette.up, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .shadow(color: Palette.up.opacity(0.6), radius: 3)
                    .rotationEffect(.degrees(180))
            }
            .animation(.snappy(duration: 0.5), value: down)
            .animation(.snappy(duration: 0.5), value: up)
        }
    }

    private var idleFace: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Circle().fill(meter.latencyTint).frame(width: 5, height: 5)
                    .shadow(color: meter.latencyTint.opacity(0.9), radius: 2.5)
                Text(Format.latency(meter.latency))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
            }
            HStack(spacing: 6) {
                column("arrow.down", Palette.down, meter.down)
                Button { test.start() } label: {
                    VStack(spacing: 0) {
                        Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
                        Text("Test").font(.system(size: 11.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.black)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Palette.down))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Run a speed test with \(test.engine.title)")
                column("arrow.up", Palette.up, meter.up)
            }
            Button {
                withAnimation(.snappy) { test.engine = test.engine == .apple ? .mlab : .apple }
            } label: {
                HStack(spacing: 3) {
                    Text(test.engine.title)
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 7.5, weight: .bold))
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(dim)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(test.engine == .mlab
                  ? "Testing with M-Lab, which publishes every test, including your IP address, as open data. Click for Apple."
                  : "Testing with Apple's networkQuality. Click for M-Lab.")
        }
    }

    private var testingFace: some View {
        let upload = test.phase == .upload
        let moving = test.phase == .download || upload
        let parts = Format.speedParts(test.liveSpeed, unit: unit)
        let label: String = {
            switch test.phase {
            case .connection: return "Connecting"
            case .latency: return "Ping"
            case .download: return "Download"
            case .upload: return "Upload"
            default: return ""
            }
        }()
        return VStack(spacing: 2) {
            Text("\(label) · \(Int((test.progress * 100).rounded()))%")
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit()).foregroundStyle(dim)
            Text(moving ? parts.value : "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 2) {
                Image(systemName: upload ? "arrow.up" : "arrow.down").font(.system(size: 8, weight: .black))
                Text(moving ? parts.unit : test.runningEngine.title).font(.system(size: 9.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(upload ? Palette.up : Palette.down)
            Button { test.cancel() } label: {
                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Cancel the speed test")
            .padding(.top, 4)
        }
        .frame(width: 104)
    }

    private func resultFace(_ r: SpeedTestResult) -> some View {
        let down = Format.speedParts(r.download, unit: unit)
        let up = Format.speedParts(r.upload, unit: unit)
        let grade = r.loadedWorst.flatMap { Grading.loaded($0) }
        return VStack(spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(Palette.down)
                Text(r.engine.title).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(dim)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Image(systemName: "arrow.down").font(.system(size: 9, weight: .black)).foregroundStyle(Palette.down)
                Text(down.value).font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                Text(down.unit).font(.system(size: 8.5, weight: .semibold, design: .rounded)).foregroundStyle(dim)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Image(systemName: "arrow.up").font(.system(size: 8, weight: .black)).foregroundStyle(Palette.up)
                Text(up.value).font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                Text(up.unit).font(.system(size: 8.5, weight: .semibold, design: .rounded)).foregroundStyle(dim)
            }
            Text(Format.latency(r.idleLatency) + (grade.map { " · \($0.title) busy" } ?? ""))
                .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(grade?.color ?? .white)
                .padding(.top, 2)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(width: 108)
    }

    private func column(_ symbol: String, _ tint: Color, _ bytes: Double) -> some View {
        let p = Format.speedParts(bytes, unit: unit)
        return VStack(spacing: 1) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .black)).foregroundStyle(tint)
            Text(p.value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
            Text(p.unit).font(.system(size: 8.5, weight: .semibold, design: .rounded)).foregroundStyle(dim)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(width: 30)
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
        // Right-click on the open dial opens SpeedX (the dial has no settings button of its own).
        if let m = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown, handler: { [weak self] e in
            guard let self, e.window === self.panel, self.island.open else { return e }
            self.openWindow()
            return nil
        }) { monitors.append(m) }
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

    /// Whether a point (screen coordinates) is on the island: the ears, and once open, the neck and the dial.
    private func isInside(_ p: CGPoint) -> Bool {
        let size = layout.windowSize
        let top = origin.y + size.height
        let midX = origin.x + size.width / 2
        let h = layout.geometry.height
        let ears = CGRect(x: midX - layout.closedWidth / 2, y: top - h, width: layout.closedWidth, height: h)
        guard island.hovering else { return ears.contains(p) }
        if ears.insetBy(dx: -6, dy: -6).contains(p) { return true }
        let r = IslandLayout.dial / 2
        let center = CGPoint(x: midX, y: top - h - IslandLayout.neck - r)
        if hypot(p.x - center.x, p.y - center.y) <= r + 12 { return true }
        return abs(p.x - midX) <= 28 && p.y <= top - h + 2 && p.y >= center.y + r - 6
    }

    private func mouseMoved() {
        guard !pinned else { return }
        let inside = isInside(NSEvent.mouseLocation)
        if inside {
            pendingClose?.cancel(); pendingClose = nil
            guard !island.hovering, pendingOpen == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingOpen = nil
                if self.isInside(NSEvent.mouseLocation) { self.setHovering(true) }
            }
            pendingOpen = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        } else {
            pendingOpen?.cancel(); pendingOpen = nil
            guard island.hovering, pendingClose == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingClose = nil
                if !self.isInside(NSEvent.mouseLocation) { self.setHovering(false) }
            }
            pendingClose = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    func setHovering(_ on: Bool) {
        guard island.hovering != on else { return }
        island.hovering = on
        panel.ignoresMouseEvents = !on
        if !on { island.banner = nil }     // a result the pointer kept open goes away with it
    }
}
