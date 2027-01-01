import Foundation
import Darwin

public final class NetworkReader: @unchecked Sendable {
    struct Counters: Equatable {
        var inBytes: UInt32
        var outBytes: UInt32
    }

    /// Calls closer together than this get the previous sample again.
    private static let minimumInterval: TimeInterval = 0.1

    private let lock = NSLock()
    private var lastSampleTime: Date?
    private var lastCounters: [String: Counters] = [:]
    private var lastRates: (down: Double, up: Double) = (0, 0)

    /// True after at least one counter read (rate baselines exist).
    var hasSamplingBaseline: Bool { lastSampleTime != nil }

    public init() {}

    /// Local IPv4 of the primary up non-loopback interface, if any.
    /// Used by clipboard helpers; never looks up a public IP.
    public func primaryLocalIPAddress() -> String? {
        let state = readInterfaceState(includeIdentity: true)
        guard state.localIP != "Unavailable", !state.localIP.isEmpty else { return nil }
        return state.localIP
    }

    /// Samples interface byte counters. When `includeIdentity` is false, skips primary
    /// interface name / local IP resolution (idle menu-bar path only needs rates).
    public func sample(includeIdentity: Bool = true) -> NetworkSample {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        let state = readInterfaceState(includeIdentity: includeIdentity)
        let elapsed = lastSampleTime.map { now.timeIntervalSince($0) }

        // Too soon to measure: keep the last rates and baseline.
        let isTooSoon = elapsed.map { (0..<Self.minimumInterval).contains($0) } ?? false
        if !isTooSoon {
            if let elapsed, elapsed > 0 {
                let moved = Self.bytesMoved(from: lastCounters, to: state.counters)
                lastRates = (Double(moved.inBytes) / elapsed, Double(moved.outBytes) / elapsed)
            } else {
                lastRates = (0, 0)
            }
            lastSampleTime = now
            lastCounters = state.counters
        }

        return NetworkSample(
            downloadBytesPerSec: lastRates.down,
            uploadBytesPerSec: lastRates.up,
            interfaceName: state.interfaceName,
            localIPAddress: state.localIP,
            timestamp: now
        )
    }

    /// Bytes moved between two readings. Only interfaces present in both count:
    /// one that just came up (Wi-Fi or a VPN reconnecting) reports everything it
    /// ever moved, which is not new traffic.
    static func bytesMoved(
        from old: [String: Counters],
        to new: [String: Counters]
    ) -> (inBytes: UInt64, outBytes: UInt64) {
        var total: (inBytes: UInt64, outBytes: UInt64) = (0, 0)
        for (name, current) in new {
            guard let previous = old[name] else { continue }
            total.inBytes += delta(from: previous.inBytes, to: current.inBytes)
            total.outBytes += delta(from: previous.outBytes, to: current.outBytes)
        }
        return total
    }

    /// The counters are 32-bit and wrap every 4 GB. A drop from near the top to
    /// near the bottom is a wrap; any other drop means the counter was reset.
    private static func delta(from old: UInt32, to new: UInt32) -> UInt64 {
        if new >= old { return UInt64(new - old) }
        let quarter = UInt32.max / 4
        return old > quarter * 3 && new < quarter ? UInt64(new &- old) : 0
    }

    private struct InterfaceState {
        var counters: [String: Counters] = [:]
        var interfaceName: String = "Wi-Fi"
        var localIP: String = "Unavailable"
    }

    /// Single `getifaddrs` walk for counters and optional IPv4 identity.
    private func readInterfaceState(includeIdentity: Bool) -> InterfaceState {
        var result = InterfaceState()
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else {
            return result
        }
        defer { freeifaddrs(ifap) }

        var foundIP = false
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cur {
            let flags = Int32(ptr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) == IFF_UP
            let isLoopback = (flags & IFF_LOOPBACK) == IFF_LOOPBACK
            let family = ptr.pointee.ifa_addr?.pointee.sa_family

            if family == UInt8(AF_LINK) && isUp && !isLoopback {
                let data = unsafeBitCast(ptr.pointee.ifa_data, to: UnsafeMutablePointer<if_data>?.self)
                if let d = data?.pointee {
                    result.counters[String(cString: ptr.pointee.ifa_name)] =
                        Counters(inBytes: d.ifi_ibytes, outBytes: d.ifi_obytes)
                }
            }

            if includeIdentity, !foundIP,
               family == UInt8(AF_INET), isUp, !isLoopback {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    ptr.pointee.ifa_addr,
                    socklen_t(ptr.pointee.ifa_addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    let ipStr = String(cString: hostname)
                    let ifName = String(cString: ptr.pointee.ifa_name)
                    if !ipStr.isEmpty && ipStr != "127.0.0.1" {
                        result.localIP = ipStr
                        result.interfaceName = ifName.starts(with: "en0")
                            ? "Wi-Fi"
                            : (ifName.starts(with: "en") ? "Ethernet (\(ifName))" : ifName)
                        foundIP = true
                    }
                }
            }

            cur = ptr.pointee.ifa_next
        }

        return result
    }
}
