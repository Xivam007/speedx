import Foundation

/// `SpeedX --speedtest apple|mlab`: one test, printed as plain text (and checked by the release notes).
enum SpeedTestCLI {
    static func run(_ engine: TestEngine) -> Never {
        let runner = SpeedTestRunner()
        let started = Date()
        signal(SIGINT, SIG_IGN)
        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigint.setEventHandler { runner.cancel() }
        sigint.resume()
        Task.detached {
            func say(_ s: String) { print(String(format: "[%5.1fs] ", Date().timeIntervalSince(started)) + s); fflush(stdout) }
            do {
                let r = try await runner.run(engine, phase: { say("phase \($0)") }, server: { say("server \($0)") })
                print(describe(r))
                exit(0)
            } catch {
                say("error: \(error.localizedDescription)")
                exit(1)
            }
        }
        dispatchMain()
    }

    static func describe(_ r: SpeedTestResult) -> String {
        var lines = [
            "engine       \(r.engine.title) · \(r.server)",
            "connection   \(r.link.kind.title) · \(r.link.interface)\(r.link.expensive ? " · metered" : "")",
            "download     \(Format.speed(r.download, unit: .bits))",
            "upload       \(Format.speed(r.upload, unit: .bits))",
            "latency      \(Format.latency(r.idleLatency)) idle",
            "under load   ↓ \(Format.latency(r.loadedDown))  ↑ \(Format.latency(r.loadedUp))  (\(Grading.loaded(r.loadedWorst)?.title ?? "—"))",
            "jitter/loss  \(Format.latency(r.jitter)) · \(String(format: "%.0f", r.loss ?? 0))% loss  (\(Grading.stability(jitter: r.jitter, loss: r.loss)?.title ?? "—"))",
        ]
        if let w = r.link.wifi {
            lines.append("link         \(w.rssi) dBm (\(w.signalTitle)) · noise \(w.noise) dBm · \(w.band) ch \(w.channel) · \(Int(w.txRate)) Mbps · \(w.standard)")
        } else if let s = r.link.linkSpeedMbps {
            lines.append("link         \(Int(s)) Mbps")
        }
        return lines.joined(separator: "\n")
    }
}
