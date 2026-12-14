import SwiftUI

struct NetworkMonitorView: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor
    @State private var usage = false

    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            HStack {
                Label(monitor.connection?.displayName ?? String(localized: "Network"), systemImage: "network")
                    .fontWeight(.semibold)
                Spacer()
                let connected = monitor.connection?.address != nil
                Circle().fill(connected ? Color.green : Color.secondary).frame(width: 7, height: 7)
                Text(connected ? "Connected" : "Offline").foregroundStyle(.secondary)
            }
            Picker("Network monitor", selection: $usage) {
                Text("Activity").tag(false)
                Text("Usage").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if usage {
                NetworkUsageView()
            } else {
                NetworkActivityView()
            }
            if monitor.storageError {
                Text("Could not save usage history.").foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .padding(Theme.Spacing.xl)
        .frame(width: 358)
        .onAppear { monitor.setVisible(true) }
        .onDisappear { monitor.setVisible(false) }
    }
}
