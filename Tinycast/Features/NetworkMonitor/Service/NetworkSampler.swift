import Foundation
import SystemConfiguration

enum NetworkSampler {
    private static let names: [String: String] = {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [String: String] = [:]
        for interface in interfaces {
            guard let key = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            result[key] = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
        }
        return result
    }()

    @concurrent static func snapshot() async -> NetworkSnapshot? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0 else { return nil }
        var data = Data(count: size)
        guard data.withUnsafeMutableBytes({ sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }) == 0 else {
            return nil
        }
        var counters: [String: NetworkTraffic] = [:]
        var offset = 0
        while offset + 4 <= size {
            let length = data.withUnsafeBytes {
                Int($0.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            }
            guard length > 0, offset + length <= size else { return nil }
            defer { offset += length }
            guard data[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
            let header = data.withUnsafeBytes {
                $0.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            }
            guard header.ifm_flags & IFF_UP != 0, header.ifm_flags & IFF_RUNNING != 0 else { continue }
            var buffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
            guard if_indextoname(UInt32(header.ifm_index), &buffer) != nil else { continue }
            let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            guard let name = String(bytes: bytes, encoding: .utf8) else { continue }
            // Count hardware links once, excluding VPN tunnels and local peer interfaces.
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            counters[name] = NetworkTraffic(
                received: Int64(clamping: header.ifm_data.ifi_ibytes),
                sent: Int64(clamping: header.ifm_data.ifi_obytes))
        }
        let link = activeLink(in: counters)
        return NetworkSnapshot(
            time: ProcessInfo.processInfo.systemUptime, interfaces: counters, name: link?.name,
            address: link?.address, displayName: link.map { names[$0.name] ?? $0.name })
    }

    private static func activeLink(
        in interfaces: [String: NetworkTraffic]
    ) -> (name: String, address: String)? {
        let patterns = ["State:/Network/Global/IPv[46]", "State:/Network/Interface/.*/IPv[46]"]
        guard
            let values = SCDynamicStoreCopyMultiple(nil, nil, patterns as CFArray) as? [String: [String: Any]]
        else { return nil }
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
