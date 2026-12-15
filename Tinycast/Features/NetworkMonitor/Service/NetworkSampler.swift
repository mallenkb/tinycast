import CoreWLAN
import Foundation
import SystemConfiguration

struct NetworkSampler {
    private static let patterns = ["State:/Network/Global/IPv[46]", "State:/Network/Interface/.*/IPv[46]"]
    private var store: SCDynamicStore?
    private var link: (name: String, address: String)?
    private var routes: [String: [String]] = [:]
    private var needsLinkRefresh = true
    private var previousInterfaces: Set<String> = []
    private var buffer = Data()
    private var wirelessName: String?

    init() {
        if let session = SCDynamicStoreCreate(nil, "Tinycast Network Monitor" as CFString, nil, nil),
            SCDynamicStoreSetNotificationKeys(session, nil, Self.patterns as CFArray)
        {
            store = session
        }
    }

    @concurrent static func run(_ receive: @MainActor @Sendable (NetworkSnapshot?) async -> Void) async {
        var sampler = NetworkSampler()
        while !Task.isCancelled {
            await receive(sampler.snapshot())
            try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
        }
    }

    private static let wireless: Set<String> = {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return Set(
            interfaces.compactMap { interface in
                guard SCNetworkInterfaceGetInterfaceType(interface) == kSCNetworkInterfaceTypeIEEE80211 else {
                    return nil
                }
                return SCNetworkInterfaceGetBSDName(interface) as String?
            })
    }()

    private static let names: [String: String] = {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [String: String] = [:]
        for interface in interfaces {
            guard let key = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            result[key] = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
        }
        return result
    }()

    mutating func snapshot() -> NetworkSnapshot? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = buffer.count
        if size == 0 {
            guard sysctl(&mib, 6, nil, &size, nil, 0) == 0 else { return nil }
            size += 4096
            buffer = Data(count: size)
        }
        guard buffer.withUnsafeMutableBytes({ sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }) == 0 else {
            buffer = Data()
            return nil
        }
        guard let counters = buffer.withUnsafeBytes({ Self.counters(in: $0, size: size) }) else { return nil }
        let changed = store.flatMap { SCDynamicStoreCopyNotifiedKeys($0) }.map { CFArrayGetCount($0) != 0 }
        if needsLinkRefresh || (changed ?? true) || !previousInterfaces.isSuperset(of: counters.keys)
            || previousInterfaces.count != counters.count
        {
            refreshLink(in: counters)
        }
        return NetworkSnapshot(
            time: ProcessInfo.processInfo.systemUptime, interfaces: counters, name: link?.name,
            address: link?.address, displayName: link.map { Self.names[$0.name] ?? $0.name },
            isWireless: link.map { Self.wireless.contains($0.name) } ?? false, wirelessName: wirelessName,
            routes: routes)
    }

    private static func counters(in data: UnsafeRawBufferPointer, size: Int) -> [String: NetworkTraffic]? {
        guard let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data),
            let familyOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_family),
            let lengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen)
        else { return nil }
        var counters: [String: NetworkTraffic] = [:]
        var offset = 0
        while offset + 4 <= size {
            let length = Int(data.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4, offset + length <= size else { return nil }
            defer { offset += length }
            let headerSize = MemoryLayout<if_msghdr2>.size
            guard data[offset + 3] == RTM_IFINFO2, length >= headerSize else { continue }
            let header = data.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            guard header.ifm_flags & IFF_UP != 0, header.ifm_flags & IFF_RUNNING != 0 else { continue }
            // The link address following RTM_IFINFO2 already carries the BSD interface name.
            let link = offset + headerSize
            let start = link + nameOffset
            guard header.ifm_addrs & RTA_IFP != 0, start <= offset + length,
                data[link + familyOffset] == AF_LINK
            else { continue }
            let end = start + Int(data[link + lengthOffset])
            guard end <= offset + length, let name = String(bytes: data[start..<end], encoding: .utf8) else {
                continue
            }
            // Count hardware links once, excluding VPN tunnels and local peer interfaces.
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            counters[name] = NetworkTraffic(
                received: Int64(clamping: header.ifm_data.ifi_ibytes),
                sent: Int64(clamping: header.ifm_data.ifi_obytes))
        }
        return counters
    }

    private mutating func refreshLink(in counters: [String: NetworkTraffic]) {
        guard let values = SCDynamicStoreCopyMultiple(nil, nil, Self.patterns as CFArray) as? [String: [String: Any]]
        else {
            needsLinkRefresh = true
            return
        }
        needsLinkRefresh = false
        routes = Self.routes(in: values)
        link = Self.activeLink(in: counters, values: values)
        previousInterfaces = Set(counters.keys)
        wirelessName = nil
        if let name = link?.name, Self.wireless.contains(name) {
            wirelessName = CWWiFiClient.shared().interface(withName: name)?.ssid()
        }
    }

    private static func routes(in values: [String: [String: Any]]) -> [String: [String]] {
        var routes: [String: [String]] = [:]
        for (key, value) in values {
            if key.hasPrefix("State:/Network/Global/") {
                routes[key] = ["PrimaryInterface", "PrimaryService", "Router"].compactMap { value[$0] as? String }
            } else if key.hasPrefix("State:/Network/Interface/utun") {
                routes[key] = (value["Addresses"] as? [String] ?? []).sorted()
            }
        }
        return routes
    }

    private static func activeLink(
        in interfaces: [String: NetworkTraffic], values: [String: [String: Any]]
    ) -> (name: String, address: String)? {
        for version in ["IPv4", "IPv6"] {
            let primary = values["State:/Network/Global/\(version)"]?["PrimaryInterface"] as? String
            let candidates = interfaces.keys.sorted { $1 != primary && ($0 == primary || $0 < $1) }
            for name in candidates {
                let key = "State:/Network/Interface/\(name)/\(version)"
                let addresses = values[key]?["Addresses"] as? [String] ?? []
                if let address = addresses.first(where: {
                    !$0.hasPrefix("fe80:") && !$0.hasPrefix("169.254.")
                }) {
                    return (name, address)
                }
            }
        }
        return nil
    }
}
