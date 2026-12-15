import SwiftUI

struct NetworkMonitorSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.networkMonitorEnabled) {
                    SettingsRowTitle(.networkMonitor, "Show in menu bar")
                    Text("Show speeds in the menu bar and save daily totals on this Mac.")
                }
            } header: {
                SettingsSectionHeader(.networkMonitor)
            }
            .settingsAnchor(.networkMonitor)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.networkMonitor)
    }
}
