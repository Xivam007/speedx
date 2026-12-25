import Foundation

/// Measures latency with one ICMP echo (the system `ping` tool) to a host.
enum Latency {
    static let defaultHost = "1.1.1.1"

    /// Round-trip time in milliseconds, or nil if the host didn't answer within ~2 s.
    static func measure(host: String = defaultHost) -> Double? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        // -c 1: one packet, -t 2: give up after 2 seconds, -n: no DNS lookups.
        process.arguments = ["-c", "1", "-t", "2", "-n", host]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return parse(text)
    }

    /// Finds "time=12.345 ms" in ping output.
    static func parse(_ output: String) -> Double? {
        guard let range = output.range(of: #"time[=<]([0-9]+(\.[0-9]+)?)"#, options: .regularExpression) else { return nil }
        let match = output[range]
        let digits = match.drop(while: { !$0.isNumber })
        return Double(digits)
    }
}
