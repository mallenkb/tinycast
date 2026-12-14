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

    var body: some View {
        let usage = total
        VStack(spacing: Theme.Spacing.sm) {
            Text("Total usage").foregroundStyle(.secondary)
            Text(verbatim: TrafficFormat.bytes(usage.total)).font(.largeTitle.weight(.semibold))
            HStack(spacing: Theme.Spacing.xxl) {
                Label(TrafficFormat.bytes(usage.received), systemImage: "arrow.down").tint(.blue)
                Label(TrafficFormat.bytes(usage.sent), systemImage: "arrow.up").tint(.red)
            }
        }
        Picker("Total usage", selection: $period) {
            Text("Today").tag(Period.today)
            Text("Yesterday").tag(Period.yesterday)
            Text("7 days").tag(Period.week)
            Text("All time").tag(Period.all)
            Text("Custom").tag(Period.custom)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        if period == .custom {
            HStack {
                DatePicker(
                    "From", selection: $start, in: min(earliest, end)...end, displayedComponents: .date)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                DatePicker(
                    "To", selection: $end, in: start...max(start, monitor.now), displayedComponents: .date)
            }
            .labelsHidden()
            .datePickerStyle(.field)
        } else if period == .all {
            Text("Tracking since \(earliest.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(
                .secondary)
        }
        Divider()
        details
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            Text("Connection details").fontWeight(.semibold)
            LabeledContent("Latency", value: milliseconds(monitor.processes?.latency))
            LabeledContent("Jitter", value: milliseconds(monitor.processes?.jitter))
            LabeledContent("Interface", value: monitor.connection?.name ?? "–")
            LabeledContent("Local IP", value: monitor.connection?.address.map { "💻 " + $0 } ?? "–")
            LabeledContent("Public IP") {
                if let address = monitor.publicAddress {
                    Text(verbatim: address.flag + " " + address.ip)
                } else if monitor.lookingUp {
                    ProgressView().controlSize(.small)
                } else {
                    Button(monitor.lookupFailed ? "Retry" : "Look up") { monitor.lookupAddress() }
                        .help("Look up your IP address with ipinfo.io.")
                }
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .textSelection(.enabled)
    }

    private func milliseconds(_ value: Double?) -> String {
        guard let value else { return "–" }
        return Measurement(value: value, unit: UnitDuration.milliseconds)
            .formatted(
                .measurement(
                    width: .abbreviated, usage: .asProvided,
                    numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}
