import SwiftUI

enum TrafficFormat {
    static func speed(_ bytes: Int64) -> String {
        let amount = Double(bytes)
        let (divisor, unit): (Double, String) =
            switch bytes {
            case 0..<1000: (1, "B/s")
            case 1000..<1_000_000: (1000, "KB/s")
            case 1_000_000..<1_000_000_000: (1_000_000, "MB/s")
            default: (1_000_000_000, "GB/s")
            }
        let value = amount / divisor
        return value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0)))) + " " + unit
    }

    static func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .decimal, spellsOutZero: false))
    }
}
