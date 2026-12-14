import Foundation

struct NetworkDay: Hashable, Comparable, Sendable {
    let key: Int

    init(key: Int) { self.key = key }

    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        key = (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100))
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.key < rhs.key }
}
