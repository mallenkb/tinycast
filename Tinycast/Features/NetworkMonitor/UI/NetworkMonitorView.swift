import SwiftUI

struct NetworkMonitorView: View {
    private typealias Style = Theme.NetworkMonitor
    @Environment(NetworkMonitorCoordinator.self) private var monitor
    @State private var usage = false

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 3) {
                tab("Activity", selected: false)
                tab("Usage", selected: true)
            }
            .padding(3)
            .background(Style.control, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .padding(.horizontal, Style.tabInset)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Network Monitor")
            if usage {
                NetworkUsageView()
            } else {
                NetworkActivityView()
            }
            if monitor.storageError {
                Text("Could not save usage history.").foregroundStyle(Style.secondary).padding(
                    .bottom, Theme.Spacing.xl)
            }
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .frame(width: Style.width)
        .background(Style.surface)
        .clipShape(RoundedRectangle(cornerRadius: Style.corner))
        .overlay { RoundedRectangle(cornerRadius: Style.corner).strokeBorder(Style.rule) }
        .onAppear { monitor.setVisible(true) }
        .onDisappear { monitor.setVisible(false) }
    }

    private var header: some View {
        let link = monitor.connection
        let connected = link?.address != nil
        return HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: link?.isWireless == true ? "wifi" : "network").frame(width: 16)
            Text(verbatim: link?.wirelessName ?? link?.displayName ?? String(localized: "Network"))
                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer()
            Circle().fill(connected ? Color.green : Style.secondary).frame(width: 7, height: 7)
            Text(connected ? "Online" : "Offline").foregroundStyle(Style.secondary)
        }
        .padding(.horizontal, Style.inset)
        .frame(height: 45)
    }

    private func tab(_ title: LocalizedStringKey, selected: Bool) -> some View {
        Button {
            usage = selected
        } label: {
            Text(title)
                .fontWeight(.medium)
                .foregroundStyle(usage == selected ? Color.primary : Style.secondary)
                .frame(maxWidth: .infinity).frame(height: 27)
                .background(usage == selected ? Style.surface : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(usage == selected ? .isSelected : [])
    }
}
