import SwiftUI

struct NetworkActivityView: View {
    private typealias Style = Theme.NetworkMonitor
    @Environment(NetworkMonitorCoordinator.self) private var monitor
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 30) {
                speed("Download", "↓", Style.download, monitor.rate.received)
                speed("Upload", "↑", Style.upload, monitor.rate.sent)
            }
            .padding(.horizontal, Style.inset)
            .padding(.top, Style.inset)
            TrafficGraph(history: monitor.history)
                .padding(.horizontal, Style.inset)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Style.tabInset)
            Rectangle().fill(Style.rule).frame(height: 1)
            apps.padding(.horizontal, Style.inset)
        }
    }

    private var apps: some View {
        let entries = monitor.processes?.entries ?? []
        let download = Column(entries.compactMap { $0.traffic?.received })
        let upload = Column(entries.compactMap { $0.traffic?.sent })
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.md) {
                Text("Apps").font(.system(size: 13, weight: .semibold))
                Spacer()
                heading("↓", Style.download, download)
                heading("↑", Style.upload, upload)
            }
            .frame(height: 18)
            .padding(.top, Style.tabInset)
            .padding(.bottom, Theme.Spacing.sm)
            if entries.isEmpty || monitor.processUnavailable {
                Group {
                    if monitor.processUnavailable {
                        Text("Unavailable")
                    } else if monitor.processes == nil {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("No network activity")
                    }
                }
                .foregroundStyle(Style.secondary)
                .frame(height: 140)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries.prefix(expanded ? entries.count : 5)) { app in
                            HStack(spacing: Theme.Spacing.md) {
                                NetworkProcessIcon(app: app)
                                Text(verbatim: app.id.name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                value(app.traffic?.received, in: download)
                                value(app.traffic?.sent, in: upload)
                            }
                            .frame(height: 28)
                        }
                    }
                }
                .frame(height: CGFloat(expanded ? min(9, max(5, entries.count)) : 5) * 28)
                .scrollBounceBehavior(.basedOnSize)
            }
            if entries.count > 5 || expanded {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        if expanded { Text("Show fewer") } else { Text("Show all \(entries.count) apps") }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption)
                    }.frame(height: 34)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Style.secondary)
            }
        }
        .padding(.bottom, Theme.Spacing.md)
    }

    private struct Column {
        let divisor: Double
        let unit: String

        init(_ values: [Int64]) {
            let peak = values.max() ?? 0
            (divisor, unit) = peak >= 1_000_000 ? (1_000_000, "MB/s") : (1000, "KB/s")
        }
    }

    private func heading(_ arrow: String, _ color: Color, _ column: Column) -> some View {
        HStack(spacing: Theme.Spacing.xxs) {
            Text(verbatim: arrow).foregroundStyle(color)
            Text(verbatim: column.unit).foregroundStyle(Style.secondary)
        }.frame(width: 50, alignment: .trailing)
    }

    @ViewBuilder
    private func value(_ amount: Int64?, in column: Column) -> some View {
        if let amount {
            speedValue(amount, in: column)
        } else {
            Text(verbatim: "–").foregroundStyle(Style.secondary).frame(width: 50, alignment: .trailing)
        }
    }

    private func speedValue(_ amount: Int64, in column: Column) -> some View {
        let number = Double(amount) / column.divisor
        let text =
            number > 0 && number < 0.1 ? "<0.1" : number.formatted(.number.precision(.fractionLength(0...1)))
        return Text(verbatim: text)
            .foregroundStyle(amount == 0 ? Style.secondary : Color.primary)
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: 50, alignment: .trailing)
            .accessibilityLabel(Text(verbatim: TrafficFormat.speed(amount)))
    }

    private func speed(
        _ title: LocalizedStringKey, _ arrow: String, _ color: Color, _ amount: Int64
    ) -> some View {
        let display = TrafficFormat.parts(amount)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(verbatim: arrow).foregroundStyle(color)
                Text(title).foregroundStyle(Style.secondary)
            }.frame(height: 17)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                Text(verbatim: display.value).font(.system(size: 30, weight: .semibold)).tracking(-1)
                Text(verbatim: display.unit + "/s").foregroundStyle(Style.secondary)
            }.frame(height: 37)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NetworkProcessIcon: View {
    let app: NetworkProcesses.Entry
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: "app").foregroundStyle(Theme.NetworkMonitor.secondary)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
        .task(id: app.id.path == nil ? app.processID : nil) {
            icon = nil
            if let path = app.id.path, let image = await IconCache.loadAsync(forFile: path) {
                guard !Task.isCancelled else { return }
                icon = image
            } else if !Task.isCancelled {
                icon = NSRunningApplication(processIdentifier: app.processID)?.icon
            }
        }
    }
}
