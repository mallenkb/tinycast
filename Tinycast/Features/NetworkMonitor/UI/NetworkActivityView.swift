import SwiftUI

struct NetworkActivityView: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor
    @State private var expanded = false

    var body: some View {
        HStack {
            speed("Download", "arrow.down", .blue, monitor.rate.received)
            speed("Upload", "arrow.up", .red, monitor.rate.sent)
        }
        TrafficGraph(history: monitor.history)
        Divider()
        HStack {
            Text("Apps").fontWeight(.semibold)
            Spacer()
            Image(systemName: "arrow.down").foregroundStyle(.blue).frame(width: 80, alignment: .trailing)
            Image(systemName: "arrow.up").foregroundStyle(.red).frame(width: 80, alignment: .trailing)
        }
        if monitor.processUnavailable {
            Text("Unavailable")
        } else if let apps = monitor.processes?.entries {
            if apps.isEmpty {
                Text("No network activity").foregroundStyle(.secondary).frame(height: 125)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(apps.prefix(expanded ? apps.count : 5)) { app in
                            HStack {
                                Text(verbatim: app.id).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                value(app.traffic.received)
                                value(app.traffic.sent)
                            }
                            .frame(height: 25)
                        }
                    }
                }
                .frame(height: CGFloat(expanded ? min(9, max(5, apps.count)) : 5) * 25)
                .scrollBounceBehavior(.basedOnSize)
                if apps.count > 5 || expanded {
                    Button(expanded ? "Show fewer" : "Show all apps") { expanded.toggle() }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
        } else {
            ProgressView().controlSize(.small).frame(height: 125)
        }
    }

    private func value(_ amount: Int64) -> some View {
        Text(verbatim: TrafficFormat.speed(amount))
            .foregroundStyle(amount == 0 ? .secondary : .primary)
            .frame(width: 80, alignment: .trailing)
    }

    private func speed(
        _ title: LocalizedStringKey, _ icon: String, _ color: Color, _ amount: Int64
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: icon).foregroundStyle(color)
                Text(title).foregroundStyle(.secondary)
            }
            Text(verbatim: TrafficFormat.speed(amount)).font(.title2.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
