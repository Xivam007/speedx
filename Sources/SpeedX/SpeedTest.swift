import CoreWLAN
import Darwin
import Foundation
import Network

// MARK: - What a test measures

/// Who the test runs against. Chosen by the user each time they test.
enum TestEngine: String, CaseIterable, Codable {
    case apple, mlab

    var title: String { self == .apple ? "Apple" : "M-Lab" }

    var detail: String {
        switch self {
        case .apple:
            return "Tests against Apple's servers with networkQuality, the tool built into macOS. About 35 seconds."
        case .mlab:
            return "Tests against Measurement Lab's open NDT7 servers over a single connection, so results often run lower than Apple's. About 25 seconds. M-Lab publishes every test, including your IP address, as open data."
        }
    }
}

enum ConnectionKind: String, Codable {
    case wifi, ethernet, cellular, other, offline

    var title: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .ethernet: return "Ethernet"
        case .cellular: return "Cellular"
        case .other: return "Other"
        case .offline: return "Offline"
        }
    }

    var symbol: String {
        switch self {
        case .wifi: return "wifi"
        case .ethernet: return "cable.connector.horizontal"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .other: return "network"
        case .offline: return "wifi.slash"
        }
    }
}

/// Good / fair / poor, used to colour a reading.
enum Grade: Int, Codable, Comparable {
    case good, fair, poor
    static func < (a: Grade, b: Grade) -> Bool { a.rawValue < b.rawValue }
    var title: String { ["Good", "Fair", "Poor"][rawValue] }
}

struct WiFiDetails: Codable, Equatable {
    var rssi: Int          // dBm
    var noise: Int         // dBm
    var txRate: Double     // Mbps, the current link rate
    var channel: Int
    var band: String       // "2.4 GHz", "5 GHz", "6 GHz"
    var standard: String   // "Wi-Fi 6"

    var signalGrade: Grade { rssi >= -60 ? .good : rssi >= -70 ? .fair : .poor }
    var signalTitle: String { rssi >= -60 ? "Strong" : rssi >= -70 ? "Fair" : "Weak" }
}

struct LinkInfo: Codable, Equatable {
    var kind: ConnectionKind
    var interface: String
    var wifi: WiFiDetails?
    var linkSpeedMbps: Double?     // Ethernet: the negotiated link speed
    var expensive: Bool            // macOS thinks the network is metered (a phone hotspot)
}

struct SpeedTestResult: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var engine: TestEngine
    var server: String
    var link: LinkInfo
    var download: Double           // bytes per second
    var upload: Double             // bytes per second
    var idleLatency: Double?       // ms, while the line is quiet
    var loadedDown: Double?        // ms, while downloading
    var loadedUp: Double?          // ms, while uploading
    var jitter: Double?            // ms
    var loss: Double?              // percent

    var loadedWorst: Double? { [loadedDown, loadedUp].compactMap { $0 }.max() }
}

enum Grading {
    /// Latency while the line is busy (what makes calls freeze).
    static func loaded(_ ms: Double?) -> Grade? {
        guard let ms else { return nil }
        return ms <= 100 ? .good : ms <= 300 ? .fair : .poor
    }

    static func stability(jitter: Double?, loss: Double?) -> Grade? {
        guard jitter != nil || loss != nil else { return nil }
        let j: Grade = (jitter ?? 0) < 10 ? .good : (jitter ?? 0) < 30 ? .fair : .poor
        let l: Grade = (loss ?? 0) == 0 ? .good : (loss ?? 0) < 2 ? .fair : .poor
        return max(j, l)
    }
}

enum SpeedTestError: LocalizedError {
    case offline, cancelled, apple(String), mlab(String)

    var errorDescription: String? {
        switch self {
        case .offline: return "No internet connection."
        case .cancelled: return "Test cancelled."
        case .apple(let s), .mlab(let s): return s
        }
    }
}

enum TestPhase: Equatable {
    case idle, connection, latency, download, upload, done, failed(String)
}

// MARK: - Connection type and link details

enum LinkProbe {
    static func current() async -> LinkInfo {
        let path: NWPath = await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let once = Once()
            monitor.pathUpdateHandler = { p in
                if once.first() { monitor.cancel(); cont.resume(returning: p) }
            }
            monitor.start(queue: DispatchQueue(label: "speedx.path"))
        }
        guard path.status == .satisfied else {
            return LinkInfo(kind: .offline, interface: "", wifi: nil, linkSpeedMbps: nil, expensive: false)
        }
        let kind: ConnectionKind = path.usesInterfaceType(.wifi) ? .wifi
            : path.usesInterfaceType(.wiredEthernet) ? .ethernet
            : path.usesInterfaceType(.cellular) ? .cellular : .other
        let name = path.availableInterfaces.first?.name ?? ""
        var info = LinkInfo(kind: kind, interface: name, wifi: nil, linkSpeedMbps: nil, expensive: path.isExpensive)
        if kind == .wifi { info.wifi = wifiDetails(name) }
        if kind == .ethernet { info.linkSpeedMbps = linkSpeed(name) }
        return info
    }

    static func wifiDetails(_ name: String) -> WiFiDetails? {
        let client = CWWiFiClient.shared()
        guard let iface = client.interface(withName: name) ?? client.interface() else { return nil }
        let rssi = iface.rssiValue()
        guard rssi != 0 else { return nil }
        let ch = iface.wlanChannel()
        let band: String
        switch ch?.channelBand.rawValue ?? 0 {
        case 1: band = "2.4 GHz"
        case 2: band = "5 GHz"
        case 3: band = "6 GHz"
        default: band = "—"
        }
        return WiFiDetails(rssi: rssi, noise: iface.noiseMeasurement(), txRate: iface.transmitRate(),
                           channel: ch?.channelNumber ?? 0, band: band,
                           standard: standard(iface.activePHYMode().rawValue, band: band))
    }

    /// CWPHYMode raw values: 1 a, 2 b, 3 g, 4 n, 5 ac, 6 ax, 7 be.
    static func standard(_ phy: Int, band: String) -> String {
        switch phy {
        case 4: return "Wi-Fi 4"
        case 5: return "Wi-Fi 5"
        case 6: return band == "6 GHz" ? "Wi-Fi 6E" : "Wi-Fi 6"
        case 7: return "Wi-Fi 7"
        case 1, 2, 3: return "802.11" + ["", "a", "b", "g"][phy]
        default: return "Wi-Fi"
        }
    }

    /// The link speed the kernel reports for an interface (Ethernet), in Mbps.
    static func linkSpeed(_ name: String) -> Double? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            defer { p = a.pointee.ifa_next }
            guard String(cString: a.pointee.ifa_name) == name,
                  a.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = a.pointee.ifa_data else { continue }
            let baud = data.assumingMemoryBound(to: if_data.self).pointee.ifi_baudrate
            return baud > 0 ? Double(baud) / 1_000_000 : nil
        }
        return nil
    }
}

/// Lets a callback that may fire several times resume a continuation only once.
final class Once {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}

// MARK: - Jitter and packet loss (20 pings to 1.1.1.1 while the line is quiet)

enum PingStats {
    static let host = "1.1.1.1"
    static let count = 20

    struct Stats: Equatable { var rtts: [Double]; var loss: Double }

    static func parse(_ output: String) -> Stats {
        let rtts = output.split(separator: "\n").compactMap { Latency.parse(String($0)) }
        var loss = 0.0
        if let line = output.split(separator: "\n").first(where: { $0.contains("packet loss") }),
           let r = line.range(of: #"([\d.]+)% packet loss"#, options: .regularExpression) {
            loss = Double(line[r].split(separator: "%").first ?? "") ?? 0
        }
        return Stats(rtts: rtts, loss: loss)
    }

    /// Mean difference between consecutive round trips (how much latency jumps around).
    static func jitter(_ rtts: [Double]) -> Double? {
        guard rtts.count > 1 else { return nil }
        return zip(rtts.dropFirst(), rtts).map { abs($0 - $1) }.reduce(0, +) / Double(rtts.count - 1)
    }
}

func median(_ v: [Double]) -> Double? {
    guard !v.isEmpty else { return nil }
    let s = v.sorted(), n = s.count
    return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
}

// MARK: - Apple's networkQuality output

struct AppleReport: Decodable {
    var dl_throughput: Double?        // bits per second
    var ul_throughput: Double?
    var dl_responsiveness: Double?    // round trips per minute under load
    var ul_responsiveness: Double?
    var responsiveness: Double?
    var base_rtt: Double?
    var il_h2_req_resp: [Double]?     // idle request/response times, ms
    var test_endpoint: String?
    var interface_name: String?
    var error_code: Int?

    /// Idle latency: the median idle request time (base_rtt can be wildly off, so it's only a fallback).
    var idleLatency: Double? {
        if let m = median(il_h2_req_resp ?? []) { return m }
        if let b = base_rtt, b > 0, b < 1000 { return b }
        return nil
    }

    static func ms(fromRPM rpm: Double?) -> Double? {
        guard let rpm, rpm > 0 else { return nil }
        return 60_000 / rpm
    }
}

// MARK: - M-Lab NDT7 messages

struct MLabLocate: Decodable {
    struct Server: Decodable {
        struct Location: Decodable { var city: String?; var country: String? }
        var machine: String
        var location: Location?
        var urls: [String: String]
    }
    var results: [Server]
}

/// A measurement the NDT7 server sends as a text message (times in microseconds).
struct NDTMeasurement: Decodable {
    struct TCP: Decodable {
        var MinRTT: Double?
        var RTT: Double?
        var BytesReceived: Double?
        var ElapsedTime: Double?
    }
    struct App: Decodable {
        var NumBytes: Double?
        var ElapsedTime: Double?
    }
    var TCPInfo: TCP?
    var AppInfo: App?

    static func parse(_ text: String) -> NDTMeasurement? {
        try? JSONDecoder().decode(NDTMeasurement.self, from: Data(text.utf8))
    }
}

// MARK: - The runner

/// Runs one test from start to finish. Phases are reported as they start; `cancel()` stops it at any point.
final class SpeedTestRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var socket: URLSessionWebSocketTask?
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        let (p, s) = lock.withLock { cancelled = true; return (process, socket) }
        if let p, p.isRunning { p.terminate() }
        s?.cancel(with: .goingAway, reason: nil)
    }

    private func check() throws { if isCancelled { throw SpeedTestError.cancelled } }

    func run(_ engine: TestEngine,
             phase: @escaping (TestPhase) -> Void,
             server: @escaping (String) -> Void = { _ in }) async throws -> SpeedTestResult {
        phase(.connection)
        let link = await LinkProbe.current()
        guard link.kind != .offline else { throw SpeedTestError.offline }
        try check()

        phase(.latency)
        let ping = try await pingStats()
        try check()

        var result = SpeedTestResult(date: Date(), engine: engine, server: "", link: link,
                                     download: 0, upload: 0,
                                     jitter: PingStats.jitter(ping.rtts), loss: ping.loss)
        switch engine {
        case .apple: try await runApple(&result, phase: phase, server: server)
        case .mlab: try await runMLab(&result, phase: phase, server: server)
        }
        try check()
        result.date = Date()
        return result
    }

    // MARK: Processes

    private func runProcess(_ path: String, _ args: [String]) async throws -> (status: Int32, output: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        lock.withLock { process = p }
        try check()
        try p.run()
        return await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: (p.terminationStatus, data))
            }
        }
    }

    private func pingStats() async throws -> PingStats.Stats {
        let r = try await runProcess("/sbin/ping", ["-c", "\(PingStats.count)", "-i", "0.2", "-t", "8", "-n", PingStats.host])
        return PingStats.parse(String(decoding: r.output, as: UTF8.self))
    }

    // MARK: Apple

    static let networkQuality = "/usr/bin/networkQuality"

    private func runApple(_ result: inout SpeedTestResult, phase: (TestPhase) -> Void, server: (String) -> Void) async throws {
        guard FileManager.default.isExecutableFile(atPath: Self.networkQuality) else {
            throw SpeedTestError.apple("Apple's networkQuality tool isn't available on this Mac.")
        }
        server("Apple")
        // Two passes (download only, then upload only), so the app always knows which one is running.
        // Each is capped at 20 s: on a line with a lot of upload bufferbloat the tool can otherwise run for a minute.
        phase(.download)
        let down = try await applePass(["-u", "-M", "\(Self.applePassSeconds)", "-c"])
        guard let dl = down.dl_throughput else { throw SpeedTestError.apple("Apple's download test didn't finish. Check your connection.") }
        result.download = dl / 8
        result.idleLatency = down.idleLatency
        result.loadedDown = AppleReport.ms(fromRPM: down.dl_responsiveness ?? down.responsiveness)
        result.server = down.test_endpoint ?? "Apple"
        server(result.server)
        try check()

        phase(.upload)
        let up = try await applePass(["-d", "-M", "\(Self.applePassSeconds)", "-c"])
        guard let ul = up.ul_throughput else { throw SpeedTestError.apple("Apple's upload test didn't finish. Check your connection.") }
        result.upload = ul / 8
        result.loadedUp = AppleReport.ms(fromRPM: up.ul_responsiveness ?? up.responsiveness)
    }

    static let applePassSeconds = 20

    private func applePass(_ args: [String]) async throws -> AppleReport {
        let r = try await runProcess(Self.networkQuality, args)
        try check()
        guard let report = try? JSONDecoder().decode(AppleReport.self, from: r.output) else {
            throw SpeedTestError.apple("Apple's test stopped early (code \(r.status)). Check your connection.")
        }
        return report
    }

    // MARK: M-Lab (NDT7)

    static let ndtProtocol = "net.measurementlab.ndt.v7"

    private func runMLab(_ result: inout SpeedTestResult, phase: (TestPhase) -> Void, server: (String) -> Void) async throws {
        let target = try await locate()
        try check()
        let place = [target.location?.city, target.location?.country].compactMap { $0 }.joined(separator: ", ")
        let short = target.machine.components(separatedBy: ".").first ?? target.machine
        result.server = place.isEmpty ? short : "\(place) · \(short)"
        server(result.server)

        guard let down = target.urls["wss:///ndt/v7/download"].flatMap(URL.init(string:)),
              let up = target.urls["wss:///ndt/v7/upload"].flatMap(URL.init(string:)) else {
            throw SpeedTestError.mlab("M-Lab didn't return a test server. Try again in a moment.")
        }
        phase(.download)
        let d = try await ndtDownload(down)
        try check()
        phase(.upload)
        let u = try await ndtUpload(up)
        result.download = d.bytesPerSecond
        result.upload = u.bytesPerSecond
        result.idleLatency = d.minRTT
        result.loadedDown = median(d.rtts)
        result.loadedUp = median(u.rtts)
    }

    private func locate() async throws -> MLabLocate.Server {
        var request = URLRequest(url: URL(string: "https://locate.measurementlab.net/v2/nearest/ndt/ndt7")!)
        request.timeoutInterval = 10
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            if let first = try JSONDecoder().decode(MLabLocate.self, from: data).results.first { return first }
        } catch {
            if isCancelled { throw SpeedTestError.cancelled }
        }
        throw SpeedTestError.mlab("Couldn't reach M-Lab to find a test server.")
    }

    private func openSocket(_ url: URL) -> (URLSession, URLSessionWebSocketTask) {
        let session = URLSession(configuration: .ephemeral)
        let task = session.webSocketTask(with: url, protocols: [Self.ndtProtocol])
        task.maximumMessageSize = 1 << 25
        lock.withLock { socket = task }
        task.resume()
        return (session, task)
    }

    /// The server streams data to us for about 10 s; we count what arrives.
    private func ndtDownload(_ url: URL) async throws -> (bytesPerSecond: Double, minRTT: Double?, rtts: [Double]) {
        let (session, task) = openSocket(url)
        let start = Date()
        var bytes = 0, last = start
        var minRTT: Double?, rtts: [Double] = []
        let watchdog = Task { try? await Task.sleep(nanoseconds: 15_000_000_000); task.cancel(with: .normalClosure, reason: nil) }
        defer { watchdog.cancel(); task.cancel(with: .normalClosure, reason: nil); session.invalidateAndCancel() }
        do {
            while true {
                let message = try await task.receive()
                switch message {
                case .data(let d): bytes += d.count
                case .string(let s):
                    bytes += s.utf8.count
                    if let m = NDTMeasurement.parse(s)?.TCPInfo {
                        if let v = m.MinRTT, v > 0 { minRTT = v / 1000 }
                        if let v = m.RTT, v > 0 { rtts.append(v / 1000) }
                    }
                @unknown default: break
                }
                last = Date()
            }
        } catch {
            if isCancelled { throw SpeedTestError.cancelled }
            if bytes == 0 { throw SpeedTestError.mlab("Couldn't download from M-Lab: \(error.localizedDescription)") }
        }
        let elapsed = max(0.5, last.timeIntervalSince(start))
        // Skip the first second of RTTs (the connection is still ramping up).
        return (Double(bytes) / elapsed, minRTT, Array(rtts.dropFirst(min(4, rtts.count / 3))))
    }

    /// We stream to the server for 10 s; the server reports what it actually received.
    private func ndtUpload(_ url: URL) async throws -> (bytesPerSecond: Double, rtts: [Double]) {
        let (session, task) = openSocket(url)
        final class Box: @unchecked Sendable {
            let lock = NSLock(); var serverBytes = 0.0; var serverElapsed = 0.0; var rtts: [Double] = []
        }
        let box = Box()
        let receiver = Task {
            while true {
                guard let message = try? await task.receive() else { return }
                if case .string(let s) = message, let m = NDTMeasurement.parse(s) {
                    box.lock.withLock {
                        if let n = m.AppInfo?.NumBytes, let e = m.AppInfo?.ElapsedTime, e > 0 { box.serverBytes = n; box.serverElapsed = e / 1_000_000 }
                        else if let n = m.TCPInfo?.BytesReceived, let e = m.TCPInfo?.ElapsedTime, e > 0 { box.serverBytes = n; box.serverElapsed = e / 1_000_000 }
                        if let r = m.TCPInfo?.RTT, r > 0 { box.rtts.append(r / 1000) }
                    }
                }
            }
        }
        defer { receiver.cancel(); task.cancel(with: .normalClosure, reason: nil); session.invalidateAndCancel() }

        // Keep several messages queued on the socket: waiting for each send to finish
        // before starting the next caps the speed at a few Mbps on some servers.
        final class Flight: @unchecked Sendable {
            let lock = NSLock(); var queued = 0; var done = 0; var error: Error?
        }
        let flight = Flight()
        let start = Date(), deadline = start.addingTimeInterval(10)
        var size = 1 << 13, sent = 0
        var chunk = Self.randomData(size)
        while Date() < deadline {
            try check()
            let (queued, failure) = flight.lock.withLock { (flight.queued, flight.error) }
            if let failure {
                if flight.lock.withLock({ flight.done }) == 0 {
                    throw SpeedTestError.mlab("Couldn't upload to M-Lab: \(failure.localizedDescription)")
                }
                break
            }
            if queued >= max(4 << 20, size * 2) {   // enough on the wire: wait a moment
                try? await Task.sleep(nanoseconds: 2_000_000)
                continue
            }
            let n = size
            flight.lock.withLock { flight.queued += n }
            task.send(.data(chunk)) { error in
                flight.lock.withLock {
                    flight.queued -= n
                    if let error { flight.error = flight.error ?? error } else { flight.done += n }
                }
            }
            sent += n
            if size < (1 << 24) && size < sent / 16 { size *= 2; chunk = Self.randomData(size) }
        }
        try check()
        try? await Task.sleep(nanoseconds: 300_000_000)   // let the last server measurement arrive
        let clientRate = Double(flight.lock.withLock { flight.done }) / max(0.5, Date().timeIntervalSince(start))
        return box.lock.withLock {
            let rate = box.serverElapsed > 1 ? box.serverBytes / box.serverElapsed : clientRate
            return (rate, Array(box.rtts.dropFirst(min(4, box.rtts.count / 3))))
        }
    }

    private static func randomData(_ n: Int) -> Data {
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        return d
    }
}
