import SwiftUI

struct NetworkUsageView: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor
    private enum Period { case today, yesterday, week, all, custom }
    @State private var period = Period.today
    @State private var start = Calendar.current.startOfDay(for: Date())
    @State private var end = Calendar.current.startOfDay(for: Date())

    private var earliest: Date {
        monitor.days.keys.min()?.date(in: monitor.calendar) ?? monitor.calendar.startOfDay(for: monitor.now)
    }

    private var total: NetworkTraffic {
        let calendar = monitor.calendar
        let today = monitor.now
        func day(_ offset: Int) -> NetworkDay {
            NetworkDay(calendar.date(byAdding: .day, value: offset, to: today) ?? today, calendar: calendar)
        }
        let range: ClosedRange<NetworkDay>
        switch period {
        case .today: return monitor.days[day(0)] ?? NetworkTraffic()
        case .yesterday: return monitor.days[day(-1)] ?? NetworkTraffic()
        case .week: range = day(-6)...day(0)
        case .all: return monitor.days.values.reduce(NetworkTraffic(), +)
        case .custom:
            range =
                NetworkDay(
                    min(start, end), calendar: calendar)...NetworkDay(max(start, end), calendar: calendar)
        }
        return monitor.days.reduce(NetworkTraffic()) { range.contains($1.key) ? $0 + $1.value : $0 }
    }

    private typealias Style = Theme.NetworkMonitor

    private var title: LocalizedStringKey {
        switch period {
        case .today: "Total usage today"
        case .yesterday: "Total usage yesterday"
        case .week: "Total usage over the last 7 days"
        case .all: "All-time usage"
        case .custom: "Total usage for selected dates"
        }
    }

    var body: some View {
        let usage = total
        let display = TrafficFormat.parts(usage.total, precision: 2)
        VStack(spacing: 0) {
            Text(title).foregroundStyle(Style.secondary).frame(height: 17).padding(.top, Theme.Spacing.xxl)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                Text(verbatim: display.value).font(.system(size: 35, weight: .semibold)).tracking(-1.2)
                Text(verbatim: display.unit).font(.system(size: 17, weight: .medium)).foregroundStyle(
                    Style.secondary)
            }.frame(height: 45)
            HStack(spacing: 22) {
                amount("↓", Style.download, usage.received)
                amount("↑", Style.upload, usage.sent)
            }.frame(height: 19)
            filters.padding(.top, Style.tabInset)
            if period == .custom {
                dates.padding(.top, Theme.Spacing.lg)
            } else if period == .all {
                Text("Tracking since \(earliest.formatted(date: .abbreviated, time: .omitted))")
                    .foregroundStyle(Style.secondary).padding(.top, Theme.Spacing.md)
            }
            Rectangle().fill(Style.rule).frame(height: 1).padding(.top, 17)
            details
        }
    }

    private func amount(_ arrow: String, _ color: Color, _ bytes: Int64) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(verbatim: arrow).foregroundStyle(color)
            Text(verbatim: TrafficFormat.bytes(bytes))
        }
    }

    private var filters: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            filter(.today, "Today")
            filter(.yesterday, "Yesterday")
            filter(.week, "7 days")
            filter(.all, "All time")
            filter(.custom, "Custom")
        }
        .padding(.horizontal, Style.tabInset)
    }

    private func filter(_ choice: Period, _ title: LocalizedStringKey) -> some View {
        let selected = period == choice
        return Button {
            period = choice
        } label: {
            Text(title)
                .fontWeight(selected ? .semibold : .medium)
                .foregroundStyle(selected ? Color.primary : Style.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, Theme.Spacing.xs)
                .frame(maxWidth: .infinity, minHeight: 29)
                .background(selected ? Style.control : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var dates: some View {
        HStack(spacing: Theme.Spacing.md) {
            DatePicker("From", selection: $start, in: min(earliest, end)...end, displayedComponents: .date)
                .frame(maxWidth: .infinity)
            Image(systemName: "arrow.right").foregroundStyle(Style.secondary)
            DatePicker("To", selection: $end, in: start...max(start, monitor.now), displayedComponents: .date)
                .frame(maxWidth: .infinity)
        }
        .labelsHidden()
        .datePickerStyle(.field)
        .padding(.horizontal, Style.inset)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            Text("Connection details").font(.system(size: 13, weight: .semibold)).frame(height: 18)
            row("Latency") { Text(verbatim: milliseconds(monitor.processes?.latency)) }
            row("Jitter") { Text(verbatim: milliseconds(monitor.processes?.jitter)) }
            row("Interface") {
                let link = monitor.connection
                Text(verbatim: link?.name.map { (link?.displayName ?? $0) + " (" + $0 + ")" } ?? "–")
            }
            row("Local IP") {
                Text(verbatim: monitor.connection?.address.map { "💻  " + $0 } ?? "–")
            }
            row("Public IP") {
                if let address = monitor.publicAddress {
                    Text(verbatim: address.flag + "  " + address.ip)
                } else if monitor.lookingUp {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        monitor.lookupAddress()
                    } label: {
                        Text(monitor.lookupFailed ? "Retry" : "Look up")
                            .padding(.horizontal, Theme.Spacing.lg).frame(height: 25)
                            .background(Style.control, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .help("Look up your IP address with ipinfo.io.")
                }
            }
        }
        .padding(.top, Style.tabInset)
        .padding(.horizontal, Style.inset)
        .padding(.bottom, Style.inset)
    }

    private func row(_ label: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack {
            Text(label).foregroundStyle(Style.secondary)
            Spacer(minLength: Theme.Spacing.md)
            value().textSelection(.enabled)
        }
        .frame(minHeight: 17)
        .lineLimit(1)
        .truncationMode(.middle)
    }

    private func milliseconds(_ value: Double?) -> String {
        guard let value else { return "–" }
        return Measurement(value: value.rounded(), unit: UnitDuration.milliseconds)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}
