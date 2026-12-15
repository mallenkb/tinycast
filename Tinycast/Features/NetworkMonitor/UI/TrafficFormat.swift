import Foundation

enum TrafficFormat {
    static func parts(_ bytes: Int64, precision: Int = 1) -> (value: String, unit: String) {
        let (divisor, unit): (Double, String) =
            switch bytes {
            case 0..<1000: (1, "B")
            case 1000..<1_000_000: (1000, "KB")
            case 1_000_000..<1_000_000_000: (1_000_000, "MB")
            case 1_000_000_000..<1_000_000_000_000: (1_000_000_000, "GB")
            default: (1_000_000_000_000, "TB")
            }
        let value = Double(bytes) / divisor
        let digits = precision == 1 && value >= 10 ? 0 : precision
        return (value.formatted(.number.precision(.fractionLength(0...digits))), unit)
    }

    static func speed(_ bytes: Int64) -> String {
        let display = parts(bytes)
        return display.value + " " + display.unit + "/s"
    }

    static func bytes(_ count: Int64) -> String {
        let display = parts(count, precision: 2)
        return display.value + " " + display.unit
    }
}
