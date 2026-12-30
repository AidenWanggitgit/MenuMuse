import Darwin
import Foundation
import IOKit.ps

struct MetricsReading {
    var cpuPercent: Double? = nil
    var memoryPercent: Double? = nil
    var downBytesPerSecond: Double? = nil
    var upBytesPerSecond: Double? = nil
    var batteryPercent: Int? = nil
    var charging: Bool? = nil
    var pluggedIn: Bool? = nil
    var isCharged: Bool? = nil
}

/// Installed and released on the main run loop. Sampling still works without notifications.
final class PowerWatcher {
    private var source:CFRunLoopSource?
    private let onChange:()->Void
    init(onChange:@escaping ()->Void) {
        self.onChange=onChange
        source=IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else{return}
            Unmanaged<PowerWatcher>.fromOpaque(pointer).takeUnretainedValue().onChange()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source {CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)}
    }
    deinit {
        if let source {CFRunLoopSourceInvalidate(source)}
    }
}

/// Sample on a single queue. Rates need two samples; absent values are not zeros.
final class SystemMetrics {
    private typealias Ticks = (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)
    private typealias Traffic = [UInt16: (received: UInt64, sent: UInt64)]
    private var lastCPU: Ticks?
    private var lastNetwork: (time: TimeInterval, traffic: Traffic)?
    private let host = mach_host_self()

    deinit { mach_port_deallocate(mach_task_self_, host) }

    func sample() -> MetricsReading {
        var value = MetricsReading()
        value.cpuPercent = cpuUsage()
        value.memoryPercent = memoryUsage()
        readTransferRates(into: &value)
        readBattery(into: &value)
        return value
    }

    private func cpuUsage() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks: Ticks = info.cpu_ticks
        defer { lastCPU = ticks }
        guard let old = lastCPU else { return nil }
        // mach exports wrapping 32-bit counters, including on arm64.
        let busy = Double(ticks.user &- old.user) + Double(ticks.system &- old.system)
                 + Double(ticks.nice &- old.nice)
        let total = busy + Double(ticks.idle &- old.idle)
        return total > 0 ? 100 * busy / total : nil
    }

    private func memoryUsage() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let physical = Double(ProcessInfo.processInfo.physicalMemory)
        guard result == KERN_SUCCESS, physical > 0 else { return nil }
        // Estimate in-use RAM, excluding file cache and purgeable pages.
        let app = max(0, Double(stats.internal_page_count) - Double(stats.purgeable_count))
        let used = app + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return min(100, used * Double(vm_kernel_page_size) * 100 / physical)
    }

    private func readBattery(into value: inout MetricsReading) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [AnyObject]
        else { return }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            value.charging = details[kIOPSIsChargingKey] as? Bool
            value.isCharged = details[kIOPSIsChargedKey] as? Bool
            if let state=details[kIOPSPowerSourceStateKey] as? String {
                value.pluggedIn = state == kIOPSACPowerValue
            }
            if let current = details[kIOPSCurrentCapacityKey] as? Int,
               let capacity = details[kIOPSMaxCapacityKey] as? Int,
               capacity > 0, (0...capacity).contains(current) {
                value.batteryPercent = Int((Double(current) * 100 / Double(capacity)).rounded())
            }
            return
        }
    }

    private func readTransferRates(into value: inout MetricsReading) {
        guard let current = networkCounters() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastNetwork = (now, current) }
        guard let old = lastNetwork, now > old.time else { return }
        let duration = now - old.time
        var received = 0.0, sent = 0.0, matched = false
        for (id, bytes) in current {
            // Skip new or reset adapters so their lifetime totals cannot cause spikes.
            guard let before = old.traffic[id],
                  bytes.received >= before.received, bytes.sent >= before.sent else { continue }
            received += Double(bytes.received - before.received)
            sent += Double(bytes.sent - before.sent)
            matched = true
        }
        if matched {
            value.downBytesPerSecond = received / duration
            value.upBytesPerSecond = sent / duration
        }
    }

    /// NET_RT_IFLIST2 gives 64-bit byte counts. Only count en* links (Wi-Fi,
    /// Ethernet), avoiding double counting VPNs, bridges and loopback.
    private func networkCounters() -> Traffic? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        let count = u_int(mib.count)
        var size = 0
        guard sysctl(&mib, count, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, count, &data, &size, nil, 0) == 0 else { return nil }
        return data.withUnsafeBytes { buffer in
            var interfaces = Traffic()
            var offset = 0
            var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
            while offset + 4 <= size {
                let length = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, length <= size - offset else { return nil }
                defer { offset += length }
                guard buffer[offset + 3] == RTM_IFINFO2,
                      length >= MemoryLayout<if_msghdr2>.size else { continue }
                let link = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard link.ifm_flags & IFF_UP != 0,
                      if_indextoname(UInt32(link.ifm_index), &name) != nil,
                      String(cString: name).hasPrefix("en") else { continue }
                interfaces[link.ifm_index] = (link.ifm_data.ifi_ibytes, link.ifm_data.ifi_obytes)
            }
            return interfaces
        }
    }
}
