import Foundation

/// Quick checks runnable from the command line: `SpeedX --selftest`.
enum SelfTest {
    static func run() -> Int32 {
        var failures = 0
        func check(_ ok: Bool, _ label: String) {
            print(ok ? "PASS" : "FAIL", label)
            if !ok { failures += 1 }
        }

        // Formatting
        check(Format.speed(0, unit: .bits) == "0 bps", "0 B/s → 0 bps")
        check(Format.speed(125_000, unit: .bits) == "1.0 Mbps", "125 kB/s → 1.0 Mbps")
        check(Format.speed(12_500_000, unit: .bits) == "100 Mbps", "12.5 MB/s → 100 Mbps")
        check(Format.speed(1_500_000, unit: .bytes) == "1.5 MB/s", "1.5 MB/s in bytes")
        check(Format.latency(nil) == "— ms", "no latency → — ms")
        check(Format.latency(23.4) == "23 ms", "23.4 → 23 ms")
        check(Level.fraction(500) == 0 && Level.fraction(125_000_000) == 1, "level meter ends")
        check(abs(Level.fraction(1_000_000) - 0.589) < 0.005, "1 MB/s fills ~59% of the level meter")
        check(Latency.parse("64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=18.204 ms") == 18.204, "parse ping output")

        // Speed test: parsing and grading (no network)
        let pingOut = """
        64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=6.0 ms
        64 bytes from 1.1.1.1: icmp_seq=1 ttl=57 time=8.0 ms
        64 bytes from 1.1.1.1: icmp_seq=3 ttl=57 time=5.0 ms
        --- 1.1.1.1 ping statistics ---
        4 packets transmitted, 3 packets received, 25.0% packet loss
        """
        let ps = PingStats.parse(pingOut)
        check(ps.rtts == [6, 8, 5] && ps.loss == 25, "parse ping round trips and packet loss")
        check(PingStats.jitter(ps.rtts) == 2.5, "jitter = mean change between pings (2.5 ms)")
        let apple = try? JSONDecoder().decode(AppleReport.self, from: Data("""
        {"dl_throughput": 103629136, "dl_responsiveness": 1500, "base_rtt": 679.2,
         "il_h2_req_resp": [6.6, 7.0, 6.5, 30.0, 6.0], "test_endpoint": "x.aaplimg.com"}
        """.utf8))
        check(apple?.dl_throughput == 103629136, "read Apple's download throughput")
        check(apple?.idleLatency == 6.6, "Apple idle latency = median request time, not base_rtt")
        check(AppleReport.ms(fromRPM: 1500) == 40, "1500 RPM = 40 ms under load")
        let ndt = NDTMeasurement.parse(#"{"TCPInfo":{"MinRTT":6200,"RTT":41000,"BytesReceived":5000000,"ElapsedTime":2000000},"AppInfo":{"NumBytes":4800000,"ElapsedTime":2000000}}"#)
        check(ndt?.TCPInfo?.MinRTT == 6200 && ndt?.AppInfo?.NumBytes == 4800000, "parse an M-Lab NDT7 measurement")
        check(Grading.loaded(80) == .good && Grading.loaded(200) == .fair && Grading.loaded(400) == .poor, "grade latency under load")
        check(Grading.stability(jitter: 3, loss: 0) == .good && Grading.stability(jitter: 3, loss: 1) == .fair
              && Grading.stability(jitter: 40, loss: 0) == .poor, "grade jitter and loss")
        check(LinkProbe.standard(6, band: "6 GHz") == "Wi-Fi 6E" && LinkProbe.standard(5, band: "5 GHz") == "Wi-Fi 5", "name the Wi-Fi standard")
        check(median([3, 1, 2]) == 2 && median([4, 1, 3, 2]) == 2.5 && median([]) == nil, "median")
        let sample = SpeedTestResult(date: Date(timeIntervalSince1970: 0), engine: .mlab, server: "s",
                                     link: LinkInfo(kind: .wifi, interface: "en0", wifi: nil, linkSpeedMbps: nil, expensive: false),
                                     download: 1, upload: 2, idleLatency: 3, loadedDown: 4, loadedUp: 5, jitter: 6, loss: 0)
        let back = try? JSONDecoder().decode(SpeedTestResult.self, from: JSONEncoder().encode(sample))
        check(back == sample && sample.loadedWorst == 5, "save and load a test result")
        let link = Self.awaitSync { await LinkProbe.current() }
        check(link.kind != .offline, "detect the connection type")
        print("     \(link.kind.title) on \(link.interface)" + (link.wifi.map { " · \($0.rssi) dBm · \($0.band) · \($0.standard)" } ?? "")
              + (link.linkSpeedMbps.map { " · \(Int($0)) Mbps link" } ?? ""))
        check(FileManager.default.isExecutableFile(atPath: SpeedTestRunner.networkQuality), "Apple's networkQuality is present")

        // Notch island: sizes and shape (no window)
        let notched = IslandLayout(NotchGeometry(notchWidth: 185, height: 32), size: .medium)
        check(notched.closedWidth > 185 + 150 && notched.closedWidth < 185 + 220, "the ears sit either side of a 185 pt notch")
        check(notched.openWidth >= notched.closedWidth && notched.openHeight > 32 + 100, "the open island is bigger than the closed one")
        let plain = IslandLayout(NotchGeometry(notchWidth: 0, height: 24), size: .medium)
        check(!plain.geometry.hasNotch && plain.closedWidth < notched.closedWidth, "screens without a notch get a narrower pill")
        check(IslandLayout(NotchGeometry(notchWidth: 185, height: 32), size: .extraLarge).scale <= 1.14
              && IslandLayout(NotchGeometry(notchWidth: 185, height: 32), size: .small).scale >= 0.9, "meter size only nudges the island")
        let shape = NotchShape(shoulder: 6, bottomRadius: 11).path(in: CGRect(x: 0, y: 0, width: 369, height: 32))
        check(shape.boundingRect.width == 369 && shape.boundingRect.height == 32, "the island shape fills its frame")
        check(MeterStyle(rawValue: "notch") == .notch && Corner(rawValue: "notch") == nil && Corner(rawValue: "bottomLeft") == .bottomLeft,
              "Notch is a style, not a position; saved corners still load")
        if let here = NotchGeometry.current() {
            print("     this screen: " + (here.geometry.hasNotch ? "notch \(Int(here.geometry.notchWidth)) × \(Int(here.geometry.height)) pt" : "no notch, pill \(Int(here.geometry.height)) pt tall"))
        }

        // Counters
        let counters = InterfaceCounters.read()
        check(counters != nil, "read interface counters")
        if let counters {
            print("     received \(counters.received) bytes, sent \(counters.sent) bytes so far")
        }
        var meter = RateMeter()
        _ = meter.sample()
        Thread.sleep(forTimeInterval: 2)
        if let rate = meter.sample() {
            check(true, "rate over 2 s")
            print("     ↓ \(Format.speed(rate.down, unit: .bits))  ↑ \(Format.speed(rate.up, unit: .bits))")
        } else {
            check(false, "rate over 2 s")
        }

        // Latency
        let ms = Latency.measure()
        check(ms != nil, "ping \(Latency.defaultHost)")
        print("     latency \(Format.latency(ms))")

        print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
        return failures == 0 ? 0 : 1
    }

    /// Runs an async call to completion from the synchronous self-test.
    static func awaitSync<T>(_ work: @escaping () async -> T) -> T {
        let sem = DispatchSemaphore(value: 0)
        let box = SyncBox<T>()
        Task.detached { box.value = await work(); sem.signal() }
        sem.wait()
        return box.value!
    }
}

private final class SyncBox<T>: @unchecked Sendable { var value: T? }
