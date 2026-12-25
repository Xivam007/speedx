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
}
