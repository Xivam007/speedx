import Darwin
import Foundation

/// Total bytes received and sent by the Mac's real network interfaces.
struct ByteCounters {
    var received: UInt64
    var sent: UInt64
}

/// Reads the kernel's 64-bit interface counters (sysctl NET_RT_IFLIST2).
/// No traffic is generated: this only measures what the Mac is already doing.
enum InterfaceCounters {
    /// Interfaces counted: Wi-Fi / Ethernet / USB / Thunderbolt (en*) and cellular (pdp_ip*).
    /// Loopback, VPN tunnels (utun*), AirDrop (awdl*) and bridges are skipped so
    /// the same traffic is never counted twice.
    static func isCounted(_ name: String) -> Bool {
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    static func read() -> ByteCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        var total = ByteCounters(received: 0, sent: 0)
        buffer.withUnsafeBytes { raw in
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr>.size
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                if messageLength <= 0 { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let isUp = (info.ifm_flags & IFF_UP) != 0
                    if isUp, let name = interfaceName(Int(info.ifm_index)), isCounted(name) {
                        total.received &+= info.ifm_data.ifi_ibytes
                        total.sent &+= info.ifm_data.ifi_obytes
                    }
                }
                offset += messageLength
            }
        }
        return total
    }

    private static func interfaceName(_ index: Int) -> String? {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &name) != nil else { return nil }
        return String(cString: name)
    }
}

/// Turns two counter readings into bytes per second.
struct RateMeter {
    private var last: ByteCounters?
    private var lastTime: TimeInterval = 0

    /// Returns (download, upload) in bytes per second, or nil on the first sample.
    mutating func sample(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> (down: Double, up: Double)? {
        guard let current = InterfaceCounters.read() else { return nil }
        defer { last = current; lastTime = now }
        guard let previous = last else { return nil }
        let elapsed = now - lastTime
        guard elapsed > 0 else { return nil }
        // Counters can drop when an interface goes away; treat that as zero, not a huge number.
        let down = current.received >= previous.received ? Double(current.received - previous.received) : 0
        let up = current.sent >= previous.sent ? Double(current.sent - previous.sent) : 0
        return (down / elapsed, up / elapsed)
    }
}
