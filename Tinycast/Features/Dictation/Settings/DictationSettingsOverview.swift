import SwiftUI

enum DictationSettingsPage: CaseIterable {
    case home, shortcuts, history, speech, cleanup, apps, transforms, dictionary, appearance, models

    var title: LocalizedStringResource {
        switch self {
        case .home: "Dictation"
        case .shortcuts: "More shortcuts"
        case .history: "Dictation History"
        case .speech, .cleanup, .apps: "Speech & cleanup"
        case .transforms: "After dictation"
        case .dictionary: "Dictionary"
        case .appearance: "Indicator & feedback"
        case .models: "Speech recognition"
        }
    }

    var anchor: SettingsAnchor {
        switch self {
        case .home: .dictationDictation
        case .shortcuts: .dictationShortcuts
        case .history: .dictationHistory
        case .speech: .dictationSpeech
        case .apps: .dictationApps
        case .cleanup: .dictationCleanup
        case .transforms: .dictationTransforms
        case .dictionary: .dictationDictionary
        case .appearance: .dictationOutput
        case .models: .dictationModel
        }
    }

    static func page(for target: SettingsTarget) -> Self {
        if target.anchor == .dictationMemory { return .models }
        return allCases.first { $0.anchor == target.anchor } ?? .home
    }
}

struct DictationSettingsOverview: View {
    @Environment(AppSettings.self) private var settings
    @Environment(DictationWritingCoordinator.self) private var writing
    @Environment(DictationCoordinator.self) private var coordinator
    let microphone: String
    let open: (DictationSettingsPage) -> Void

    var body: some View {
        Section("Voice & text") {
            DictationSettingsLink(page: .speech, open: open, symbol: "mic", subtitle: speechSummary) {
                Text(DictationCleanupLevelPicker.title(settings.dictationCleanupMode))
                if settings.dictationSmartCleanup && writing.selectedLocalModel == .hexV31 {
                    Text(verbatim: "·")
                    Text(settings.dictationHexStyle.title)
                }
            }
            DictationSettingsLink(page: .appearance, open: open, symbol: "waveform") {
                HStack(spacing: Theme.Spacing.xl) {
                    DictationListeningPreview(style: settings.dictationIndicatorStyle)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Text(settings.dictationIndicatorStyle.shape.title)
                }
            }
            DictationSettingsLink(page: .dictionary, open: open, symbol: "book") {
                Text(coordinator.corrections.entries.count, format: .number)
            }
            DictationSettingsLink(page: .transforms, open: open, symbol: "wand.and.stars") {
                Text(verbatim: transformSummary).lineLimit(1)
            }
        }
        Section {
            DictationSettingsLink(page: .history, open: open, symbol: "clock.arrow.circlepath") {
                Text(settings.dictationHistoryRetention.title)
            }
        }
    }

    private var speechSummary: String {
        let name = settings.dictationUsesApple ? String(localized: "Apple Dictation") : settings.dictationModel.title
        return "\(name) · \(microphone)"
    }

    private var transformSummary: String {
        guard settings.dictationAutoTransform,
            let transform = writing.store.savedTransforms.first(where: {
                $0.id.uuidString == settings.dictationTransformID
            })
        else { return String(localized: "No transform") }
        return transform.name
    }
}

struct DictationSettingsLink<Trailing: View>: View {
    let page: DictationSettingsPage
    let open: (DictationSettingsPage) -> Void
    var symbol: String?
    var subtitle: String?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        Button {
            open(page)
        } label: {
            HStack(spacing: Theme.Spacing.lg) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: SettingsListMetrics.iconSize)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(page.title).fontWeight(subtitle == nil ? .regular : .semibold)
                    if let subtitle {
                        Text(verbatim: subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .layoutPriority(1)
                Spacer()
                HStack(spacing: Theme.Spacing.xs) { trailing() }
                    .foregroundStyle(.secondary)
                SymbolImage(name: "chevron.right", size: Theme.Typography.menuSymbolSize)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dictationRowInsets()
    }
}

struct DictationModelSheet<Rows: View, Actions: View>: View {
    let title: LocalizedStringResource
    @Binding var query: String
    @Binding var isPresented: Bool
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            Text(title).font(.headline)
            TextField("Find a model", text: $query)
            ScrollView {
                VStack(spacing: Theme.Spacing.sm) { rows() }
            }
            HStack {
                actions()
                Spacer()
                Button("Done") { isPresented = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 340, idealHeight: 390)
        .onExitCommand { isPresented = false }
    }
}

extension View {
    func dictationRowInsets() -> some View {
        padding(.horizontal, Theme.Spacing.dictationRowHorizontal)
            .padding(.vertical, Theme.Spacing.sm)
    }
}

struct DictationHistoryList: View {
    let entries: [DictationHistoryEntry]
    @State private var query = ""
    @State private var app: String?
    @State private var page = 0
    private let pageSize = 4
    private let calendar = Calendar.autoupdatingCurrent

    var body: some View {
        let apps = Set(entries.compactMap(\.pastedAppName)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let matches = filteredEntries
        let lastPage = max(0, matches.count - 1) / pageSize
        let start = min(page, lastPage) * pageSize
        let end = min(start + pageSize, matches.count)
        let days = Dictionary(grouping: matches[start..<end]) { calendar.startOfDay(for: $0.createdAt) }

        Section {
            if entries.isEmpty {
                Text("No dictations yet").foregroundStyle(.secondary)
            } else {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search dictations", text: $query)
                        .textFieldStyle(.plain)
                        .labelsHidden()
                    Picker("Filter by app", selection: $app) {
                        Text("All apps").tag(nil as String?)
                        ForEach(apps, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if matches.isEmpty {
                    Text("No dictations found").foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: query) { page = 0 }
        .onChange(of: app) { page = 0 }
        .onChange(of: apps) {
            if let app, !apps.contains(app) { self.app = nil }
        }
        .onChange(of: lastPage) { page = min(page, lastPage) }

        ForEach(days.keys.sorted(by: >), id: \.self) { day in
            Section {
                let rows = days[day, default: []]
                VStack(spacing: 0) {
                    ForEach(rows) { entry in
                        if entry.id != rows.first?.id {
                            Divider().padding(.horizontal, -Theme.Spacing.lg)
                        }
                        DictationHistoryRow(entry: entry, query: query)
                    }
                }
                .padding(.vertical, -Theme.Spacing.lg)
            } header: {
                HStack {
                    if let relative = relativeDay(day) { Text(verbatim: relative) }
                    Text(verbatim: dateLabel(day))
                        .foregroundStyle(relativeDay(day) == nil ? .primary : .secondary)
                }
            }
        }

        if lastPage > 0 {
            HStack {
                Text("\(start + 1)–\(end) of \(matches.count) dictations").foregroundStyle(.secondary)
                Spacer()
                Button("Newer") { page -= 1 }.settingsEnabled(start > 0)
                Button("Older") { page += 1 }.settingsEnabled(end < matches.count)
            }
        }
    }

    private var filteredEntries: [DictationHistoryEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard app != nil || !term.isEmpty else { return entries }
        return entries.filter { entry in
            guard app == nil || entry.pastedAppName == app else { return false }
            return term.isEmpty || entry.text.localizedStandardContains(term)
                || entry.pastedAppName?.localizedStandardContains(term) == true
                || dateLabel(entry.createdAt).localizedStandardContains(term)
                || relativeDay(entry.createdAt)?.localizedStandardContains(term) == true
        }
    }

    private func relativeDay(_ date: Date) -> String? {
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        return nil
    }

    private func dateLabel(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return date.formatted(calendar.isDate(date, equalTo: .now, toGranularity: .year) ? style : style.year())
    }
}

private struct DictationHistoryRow: View {
    let entry: DictationHistoryEntry
    let query: String
    @State private var original = false
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0

    var body: some View {
        let clipped = expanded || fullHeight > visibleHeight
        let transcript = Text(highlightedText)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xl) {
            Text(entry.createdAt, format: .dateTime.hour().minute())
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: Theme.Size.dictationHistoryTimeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                transcript
                    .lineLimit(expanded ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
                    .background {
                        transcript.fixedSize(horizontal: false, vertical: true).hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    }
                if entry.pastedAppName != nil || hasOriginal || clipped {
                    HStack {
                        if let name = entry.pastedAppName { Text(verbatim: name).foregroundStyle(.secondary) }
                        Spacer()
                        if hasOriginal {
                            Button {
                                original.toggle()
                                expanded = false
                            } label: {
                                if original { Text("Final text") } else { Text("Before cleanup") }
                            }
                        }
                        if clipped {
                            Button { expanded.toggle() } label: {
                                if expanded { Text("Show less") } else { Text("Read more") }
                            }
                        }
                    }
                    .font(.caption)
                    .buttonStyle(.link)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.dictationTranscriptVerticalInset)
        .padding(.horizontal, Theme.Spacing.xs)
    }

    private var hasOriginal: Bool {
        entry.originalText != nil && entry.originalText != entry.text
    }

    private var highlightedText: AttributedString {
        var text = AttributedString(original ? entry.originalText ?? entry.text : entry.text)
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty, let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = Theme.Colors.findMatch
        }
        return text
    }
}
