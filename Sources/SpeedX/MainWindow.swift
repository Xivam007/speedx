import AppKit
import SwiftUI

// MARK: - Window

final class MainWindowController: NSWindowController, NSWindowDelegate {
    convenience init(state: AppState) {
        let host = NSHostingController(rootView: MainView(state: state, meter: state.meter, test: state.test))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "SpeedX"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenNone)
        window.contentViewController = host
        window.center()
        window.setFrameAutosaveName("SpeedXMainWindow")
        self.init(window: window)
        window.delegate = self
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Content

struct MainView: View {
    @ObservedObject var state: AppState
    @ObservedObject var meter: MeterModel
    @ObservedObject var test: SpeedTestController

    var body: some View {
        VStack(spacing: 14) {
            header
            tabs
            switch state.tab {
            case .meter:
                preview
                meterSettings
                generalSettings
            case .speedTest:
                SpeedTestView(state: state, test: test)
            }
            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 34)      // room for the traffic-light buttons
        .padding(.bottom, 18)
        .frame(width: 460)
        .background(WindowBackdrop().ignoresSafeArea())
    }

    // Header: icon, name, master switch.
    private var header: some View {
        HStack(spacing: 12) {
            // The bundled icon in full colour (the system copy follows the Dock's clear/tinted style).
            Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage)
                .resizable().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 1) {
                Text("SpeedX").font(.system(size: 21, weight: .bold, design: .rounded))
                Text("Internet speed meter · v\(appVersion)")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Toggle("", isOn: $state.overlayVisible).toggleStyle(.switch).labelsHidden()
                Text(state.overlayVisible ? "Meter on" : "Meter off")
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
    }

    private var tabs: some View {
        Picker("", selection: $state.tab) {
            Label("Meter", systemImage: "speedometer").tag(WindowTab.meter)
            Label(test.isRunning ? "Speed Test · \(Int((test.progress * 100).rounded()))%" : "Speed Test",
                  systemImage: "bolt.horizontal.circle").tag(WindowTab.speedTest)
        }
        .pickerStyle(.segmented).labelsHidden()
        .controlSize(.large)
    }

    // The real meter, live, on a little wallpaper so the glass has something to show.
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.38),
                                              Color(red: 0.05, green: 0.36, blue: 0.46),
                                              Color(red: 0.10, green: 0.55, blue: 0.48)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Color.white.opacity(0.10)).frame(width: 160).blur(radius: 30).offset(x: -110, y: -40)
            Circle().fill(Palette.up.opacity(0.35)).frame(width: 140).blur(radius: 40).offset(x: 130, y: 50)
            if state.corner == .notch {
                NotchPreview(state: state, meter: meter, test: test)
            } else {
                MeterView(model: meter, scaleOverride: previewScale)
                    .opacity(state.opacity)
                    .environment(\.colorScheme, .dark)
            }
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    /// Tile and Dial are drawn a bit smaller so they fit the preview.
    private var previewScale: CGFloat {
        switch state.style {
        case .compact, .full: return 1
        case .tile, .dial: return 0.9
        }
    }

    private var meterSettings: some View {
        Section(title: "Meter") {
            VStack(alignment: .leading, spacing: 6) {
                RowLabel("Style")
                Picker("", selection: $state.style) {
                    ForEach(MeterStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .disabled(state.corner == .notch)
                if state.corner == .notch {
                    Text("In the notch, SpeedX uses its own black one-line layout. Hover it for more and to run a test.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 4)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    RowLabel("Position")
                    CornerPicker(corner: $state.corner)
                    Text(state.corner.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        RowLabel("Size")
                        Picker("", selection: $state.size) {
                            ForEach(MeterSize.allCases, id: \.self) { Text($0.shortTitle).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        RowLabel("Units")
                        Picker("", selection: $state.unit) {
                            Text("Mbps").tag(SpeedUnit.bits)
                            Text("MB/s").tag(SpeedUnit.bytes)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            RowLabel("Opacity")
                            Spacer()
                            Text("\(Int((state.opacity * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $state.opacity, in: 0.3...1).controlSize(.small)
                            .disabled(state.corner == .notch)
                            .help(state.corner == .notch ? "The notch stays solid black, so it blends with the notch" : "")
                    }
                }
            }
        }
    }

    private var generalSettings: some View {
        Section(title: "General") {
            VStack(spacing: 10) {
                ToggleRow(title: "Launch at login", detail: "Start SpeedX when you log in",
                          isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
                Divider().opacity(0.5)
                ToggleRow(title: "Hide from Dock", detail: "Keep only the menu-bar icon",
                          isOn: $state.hideFromDock)
            }
        }
    }

    private var footer: some View {
        HStack {
            Link(destination: URL(string: "https://github.com/Xivam007/speedx")!) {
                Label("Open source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.secondary)
            Spacer()
            Button("Quit SpeedX") { NSApp.terminate(nil) }
                .controlSize(.small)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Pieces

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .bold)).tracking(1.1)
                .foregroundStyle(.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18)
    }
}

private struct RowLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12.5, weight: .semibold))
    }
}

private struct ToggleRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}

/// A tiny screen: click a corner to move the meter there.
struct CornerPicker: View {
    @Binding var corner: Corner

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Color.primary.opacity(0.10), Color.primary.opacity(0.04)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.18)))
            // menu bar
            UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.10))
                .frame(height: 9)
        }
        .overlay(alignment: .top) { notchSpot }
        .overlay(alignment: .topLeading) { spot(.topLeft) }
        .overlay(alignment: .topTrailing) { spot(.topRight) }
        .overlay(alignment: .bottomLeading) { spot(.bottomLeft) }
        .overlay(alignment: .bottomTrailing) { spot(.bottomRight) }
        .frame(width: 150, height: 96)
    }

    /// The notch, in the middle of the little menu bar: selected, it grows its two ears.
    private var notchSpot: some View {
        let selected = corner == .notch
        return Button {
            withAnimation(.snappy) { corner = .notch }
        } label: {
            HStack(spacing: 0) {
                ear(selected, leading: true)
                UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4, style: .continuous)
                    .fill(Color.black)
                    .frame(width: 22, height: 9)
                ear(selected, leading: false)
            }
            .shadow(color: selected ? Palette.down.opacity(0.6) : .clear, radius: 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Notch")
    }

    private func ear(_ selected: Bool, leading: Bool) -> some View {
        UnevenRoundedRectangle(bottomLeadingRadius: leading ? 4 : 0, bottomTrailingRadius: leading ? 0 : 4, style: .continuous)
            .fill(selected
                  ? AnyShapeStyle(LinearGradient(colors: leading ? [Palette.down, Palette.down.opacity(0.8)] : [Palette.up.opacity(0.8), Palette.up],
                                                 startPoint: .leading, endPoint: .trailing))
                  : AnyShapeStyle(Color.black.opacity(0.55)))
            .frame(width: selected ? 13 : 7, height: 9)
    }

    private func spot(_ c: Corner) -> some View {
        let selected = c == corner
        return Button {
            withAnimation(.snappy) { corner = c }
        } label: {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(selected
                      ? AnyShapeStyle(LinearGradient(colors: [Palette.down, Palette.up], startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(Color.primary.opacity(0.14)))
                .frame(width: 34, height: 16)
                .shadow(color: selected ? Palette.down.opacity(0.6) : .clear, radius: 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(c.title)
        .padding(.top, c == .topLeft || c == .topRight ? 14 : 0)
        .padding(.bottom, c == .bottomLeft || c == .bottomRight ? 7 : 0)
        .padding(.horizontal, 7)
    }
}

/// The real island on the preview wallpaper, under a pretend menu bar; hover it to open it.
private struct NotchPreview: View {
    @ObservedObject var state: AppState
    @ObservedObject var meter: MeterModel
    @ObservedObject var test: SpeedTestController
    @StateObject private var island = IslandState()

    var body: some View {
        let layout = IslandLayout(.preview, size: .medium)
        ZStack(alignment: .top) {
            Rectangle().fill(Color.black.opacity(0.18)).frame(height: NotchGeometry.preview.height)
                .frame(maxHeight: .infinity, alignment: .top)
            NotchIslandView(layout: layout, island: island, meter: meter, test: test)
                .frame(width: layout.openWidth, height: layout.openHeight, alignment: .top)
                .onHover { inside in island.hovering = inside }
        }
    }
}

/// Blurs whatever is behind the window (the desktop), like system apps.
private struct WindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
