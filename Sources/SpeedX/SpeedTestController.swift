import AppKit
import SwiftUI
import UserNotifications

/// Runs speed tests for the window and the menu bar, and keeps the live readout and past results.
final class SpeedTestController: ObservableObject, @unchecked Sendable {   // used on the main thread only
    @Published var engine = Settings.testEngine {
        didSet { Settings.testEngine = engine }
    }
    @Published private(set) var phase: TestPhase = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var liveSpeed: Double = 0          // bytes per second, the direction being tested
    @Published private(set) var server = ""
    @Published private(set) var history: [SpeedTestResult] = Settings.testHistory
    @Published private(set) var runningEngine: TestEngine = .apple
    /// The step a failed test stopped at (1 connection … 4 upload), so the window can mark it.
    @Published private(set) var failedStep = 0

    var latest: SpeedTestResult? { history.first }
    var previous: SpeedTestResult? { history.dropFirst().first }
    var isRunning: Bool {
        switch phase {
        case .connection, .latency, .download, .upload: return true
        default: return false
        }
    }

    /// Told when a test starts or stops (the overlay shows "test" meanwhile).
    var onRunningChange: ((Bool) -> Void)?
    /// Told when a test finishes, so the app can notify if the window isn't in front.
    var onFinish: ((SpeedTestResult) -> Void)?

    private var runner: SpeedTestRunner?
    private var task: Task<Void, Never>?
    private var sampler: Timer?
    private var counters = RateMeter()
    private var phaseStart = Date()

    /// Starts a test with the chosen engine; on a metered network it asks first.
    /// `askIfMetered: false` is for the `--start-test` command-line flag, where the caller already chose to test.
    func start(_ engine: TestEngine? = nil, askIfMetered: Bool = true) {
        guard !isRunning else { return }
        if let engine { self.engine = engine }
        let chosen = self.engine
        Task { @MainActor in
            let link = await LinkProbe.current()
            if askIfMetered && link.expensive && !confirmMetered() { return }
            begin(chosen)
        }
    }

    func cancel() { runner?.cancel() }

    func clearHistory() {
        history = []
        Settings.testHistory = []
    }

    @MainActor private func confirmMetered() -> Bool {
        let alert = NSAlert()
        alert.messageText = "This network may be metered"
        alert.informativeText = "macOS says this connection may cost money, like a phone hotspot. A speed test downloads and uploads a few hundred megabytes."
        alert.addButton(withTitle: "Test Anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @MainActor private func begin(_ engine: TestEngine) {
        let runner = SpeedTestRunner()
        self.runner = runner
        runningEngine = engine
        server = ""
        liveSpeed = 0
        progress = 0
        setPhase(.connection)
        onRunningChange?(true)
        requestNotificationPermission()

        _ = counters.sample()
        sampler = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.sample() }

        task = Task { [weak self] in
            do {
                let result = try await runner.run(engine,
                    phase: { p in DispatchQueue.main.async { self?.setPhase(p) } },
                    server: { s in DispatchQueue.main.async { self?.server = s } })
                await MainActor.run { self?.finish(.success(result)) }
            } catch {
                await MainActor.run { self?.finish(.failure(error)) }
            }
        }
    }

    @MainActor private func finish(_ outcome: Result<SpeedTestResult, Error>) {
        sampler?.invalidate()
        sampler = nil
        runner = nil
        task = nil
        switch outcome {
        case .success(let result):
            withAnimation(.snappy) {
                history.insert(result, at: 0)
                history = Array(history.prefix(10))
                progress = 1
                liveSpeed = result.download
                phase = .done
            }
            Settings.testHistory = history
            onFinish?(result)
        case .failure(let error):
            if case SpeedTestError.cancelled = error {
                withAnimation(.snappy) { phase = .idle; progress = 0; liveSpeed = 0 }
            } else {
                let step: Int
                switch phase {
                case .latency: step = 2
                case .download: step = 3
                case .upload: step = 4
                default: step = 1
                }
                withAnimation(.snappy) { failedStep = step; phase = .failed(error.localizedDescription); liveSpeed = 0 }
            }
        }
        onRunningChange?(false)
    }

    private func setPhase(_ p: TestPhase) {
        guard isRunning || p == .connection else { return }
        withAnimation(.snappy) { phase = p }
        phaseStart = Date()
    }

    /// Live speed from the Mac's own interface counters, 4 times a second, smoothed.
    private func sample() {
        guard let rate = counters.sample() else { return }
        let target: Double
        switch phase {
        case .download: target = rate.down
        case .upload: target = rate.up
        default: target = 0
        }
        withAnimation(.easeOut(duration: 0.25)) {
            liveSpeed = liveSpeed * 0.55 + target * 0.45
            progress = max(progress, estimatedProgress())
        }
    }

    /// Rough progress: connection and pings take the first eighth, then download and upload share the rest.
    private func estimatedProgress() -> Double {
        let t = Date().timeIntervalSince(phaseStart)
        let (downSpan, upSpan): (Double, Double) = runningEngine == .apple ? (12, 19) : (10.5, 10.3)
        switch phase {
        case .connection: return 0.02
        case .latency: return 0.02 + 0.10 * min(1, t / 4.2)
        case .download: return 0.12 + 0.44 * min(0.98, t / downSpan)
        case .upload: return 0.56 + 0.44 * min(0.97, t / upSpan)
        default: return progress
        }
    }

    // MARK: Notifications (only used when the window isn't in front)

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(_ r: SpeedTestResult, unit: SpeedUnit) {
        let content = UNMutableNotificationContent()
        content.title = "Speed test finished"
        content.body = "↓ \(Format.speed(r.download, unit: unit))   ↑ \(Format.speed(r.upload, unit: unit))   ·   \(Format.latency(r.idleLatency)) latency (\(r.engine.title))"
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id.uuidString, content: content, trigger: nil))
    }
}

extension TestPhase {
    var isFailed: Bool { if case .failed = self { return true } else { return false } }

    var title: String {
        switch self {
        case .idle: return "Ready"
        case .connection: return "Checking connection"
        case .latency: return "Measuring latency and jitter"
        case .download: return "Testing download"
        case .upload: return "Testing upload"
        case .done: return "Done"
        case .failed: return "Test failed"
        }
    }
}
