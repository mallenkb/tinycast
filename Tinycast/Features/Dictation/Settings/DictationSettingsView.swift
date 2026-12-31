import AppKit
import AVFoundation
import SwiftUI

struct DictationSettingsView: View {
    @Environment(DictationCoordinator.self) private var coordinator
    @Environment(MainAppLink.self) private var mainApp
    @Environment(DictationWritingCoordinator.self) private var writing
    @Environment(AppSettings.self) private var settings
    @Environment(HotKeyManager.self) private var hotKeys
    @Environment(SettingsNavigationState.self) private var navigation
    private var page: DictationSettingsPage {
        navigation.target.map(DictationSettingsPage.page(for:)) ?? .home
    }
    @State private var microphones: [AVCaptureDevice] = []
    @State private var microphoneAccess = Permissions.microphoneAccess()
    @State private var dictionaryWord = ""
    @State private var dictionaryMisspelling = ""

    var body: some View {
        VStack(spacing: 0) {
            if page == .speech || page == .cleanup || page == .apps {
                speechTabs
                    .padding(.horizontal, Theme.Spacing.xxxl)
                    .padding(.top, Theme.Spacing.xxl)
            }
            settingsForm
                .padding(.horizontal, Theme.Spacing.md)
        }
        .frame(maxWidth: Theme.Size.settingsPageWidth)
        .frame(maxWidth: .infinity)
    }

    private var settingsForm: some View {
        Form {
            switch page {
            case .home:
                featureSection
                recordingSection
                DictationSettingsOverview(open: openPage)
            case .shortcuts:
                Section {
                    ForEach(CommandCatalog.entries(ownedBy: .dictation)) { entry in
                        FeatureCommandRow(entry: entry)
                    }
                } header: {
                    SettingsSectionHeader(.dictationShortcuts)
                }
            case .history: historySection
            case .speech: DictationModelList(kind: .speech)
            case .cleanup, .apps, .transforms:
                DictationWritingSettingsView(page: page)
            case .dictionary: dictionarySection
            case .appearance: appearanceSection
            }
        }
        .formStyle(.grouped)
        .id(navigation.detail)
        .settingsScrollTarget(.dictation)
        .onAppear {
            microphoneAccess = Permissions.microphoneAccess()
            if settings.dictationEnabled { microphones = DictationCapture.microphones }
        }
        .onChange(of: settings.dictationEnabled) { _, enabled in
            if enabled { microphones = DictationCapture.microphones }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                microphoneAccess = Permissions.microphoneAccess()
                if settings.dictationEnabled { microphones = DictationCapture.microphones }
            }
        }
        .task(id: page) {
            if page == .speech { mainApp.send(.refreshDictationModels) }
        }
    }

    @ViewBuilder private var featureSection: some View {
        Section {
            HStack(spacing: Theme.Spacing.lg) {
                SettingsFeatureToggleLabel(
                    anchor: .dictationDictation, title: "Enable Dictation",
                    subtitle: "Transcribe speech on your Mac with a local model.")
                Spacer(minLength: Theme.Spacing.lg)
                Toggle("Enable Dictation", isOn: enabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            .dictationRowInsets()
            microphonePicker.dictationRowInsets()
            if mainApp.status.settingUpDictation {
                if mainApp.status.dictationModels.downloading != nil {
                    DownloadProgressView(models: mainApp.status.dictationModels)
                } else if let model = mainApp.status.cleanup.downloading {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        LabeledContent {
                            Button("Cancel") { mainApp.send(.cancelDictationSetup) }
                        } label: {
                            Text("Downloading model…")
                            Text(verbatim: model.name).font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(mainApp.status.cleanup.downloadedBytes), total: Double(model.downloadBytes))
                            .accessibilityLabel("Model download progress")
                    }
                }
            }
            if microphoneAccess != .authorized {
                HStack(alignment: .center, spacing: Theme.Spacing.lg) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .frame(width: SettingsListMetrics.iconSize)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Microphone access required")
                            .foregroundStyle(.orange)
                        Text("Needed to record your dictation.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Spacing.lg)
                    Button(
                        microphoneAccess == .notDetermined
                            ? "Grant Access…" : "Open System Settings"
                    ) {
                        if microphoneAccess == .notDetermined {
                            Task {
                                _ = await Permissions.requestMicrophoneAccess()
                                microphoneAccess = Permissions.microphoneAccess()
                            }
                        } else {
                            Permissions.openMicrophoneSettings()
                        }
                    }
                }
            }
        }
        .settingsAnchor(.dictationDictation)
    }

    private var recordingSection: some View {
        Section {
            if settings.dictationEnabled { recordingControls }
            DictationSettingsLink(page: .shortcuts, open: openPage) { EmptyView() }
        } header: {
            SettingsSectionHeader(anchor: .dictationCommands) { Text("Recording") }
        }
    }

    private var speechTabs: some View {
        HStack(spacing: Theme.Spacing.dictationTabInset) {
            speechTab(.speech, title: "Speech", symbol: "mic")
            speechTab(.cleanup, title: "Cleanup", symbol: "sparkles")
            speechTab(.apps, title: "Apps", symbol: "square.grid.2x2")
        }
        .padding(Theme.Spacing.dictationTabInset)
        .background(Theme.Colors.dictationTabTrack, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Speech & cleanup")
    }

    private func speechTab(_ destination: DictationSettingsPage, title: LocalizedStringKey, symbol: String) -> some View {
        DictationTabButton(title: title, symbol: symbol, selected: page == destination) {
            openPage(destination)
        }
    }

    @ViewBuilder private var historySection: some View {
        @Bindable var settings = settings
        Section {
            Picker(selection: $settings.dictationHistoryRetention) {
                ForEach(ClipboardRetention.allCases) { retention in
                    Text(retention.title).tag(retention)
                }
            } label: {
                SettingsRowTitle(.dictationHistory, "Keep history for")
            }
        }
        .settingsAnchor(.dictationHistory)
        DictationHistoryList(entries: writing.historyEntries)
    }

    private func openPage(_ page: DictationSettingsPage) {
        navigation.select(.dictation, revealing: .section(page.anchor), highlight: false)
    }

    @ViewBuilder private var recordingControls: some View {
        let issue = coordinator.holdShortcutIssue
        HStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                SettingsRowTitle(.dictationCommands, "Push to talk")
                if let issue { Text(issue).font(.caption).foregroundStyle(.orange) }
            }
            Spacer()
            ShortcutRecorder(action: .dictationHold)
        }
        .dictationRowInsets()
        HStack {
            SettingsRowTitle(.dictationCommands, "Hands-free")
            Spacer()
            if let key = hotKeys.binding(for: .dictationHold)?.holdKey {
                Text("Double tap").font(.caption).foregroundStyle(.secondary)
                KeyCapChip.Label(text: key.modifier?.glyph ?? "Fn", prefix: key.singleBinding.recorderPrefix)
                    .font(Theme.Typography.keyCap)
            }
            ShortcutRecorder(action: .dictationToggle)
        }
        .dictationRowInsets()
    }

    private var microphonePicker: some View {
        Picker(selection: microphoneBinding) {
            Text(microphones.isEmpty ? "No microphone available" : "System default")
                .tag("")
            if !microphones.isEmpty { Divider() }
            ForEach(microphones, id: \.uniqueID) { microphone in
                Text(microphone.localizedName).tag(microphone.uniqueID)
            }
        } label: {
            SettingsRowTitle(.dictationDictation, "Microphone")
        }
    }

    @ViewBuilder private var appearanceSection: some View {
        @Bindable var settings = settings
        Section {
            Picker(selection: indicatorShapeBinding) {
                ForEach(DictationIndicatorStyle.Shape.allCases) { shape in
                    Text(shape.title).tag(shape)
                }
            } label: {
                SettingsRowTitle(.dictationOutput, "Indicator style")
            }
            SettingsRow(title: "Dark mode", anchor: .dictationOutput) {
                Toggle("Dark mode", isOn: indicatorDarkModeBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsRow(title: "Hide indicator text", anchor: .dictationOutput) {
                Toggle("Hide indicator text", isOn: $settings.dictationHideIndicatorText)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsRow(title: "Position", anchor: .dictationOutput) {
                Button("Restore Defaults") { settings.dictationIndicatorPositions = [:] }
                    .disabled(settings.dictationIndicatorPositions.isEmpty)
            }
            let supportsPreview = settings.dictationUsesApple || settings.dictationModel.supportsLivePreview
            settingToggle(
                anchor: .dictationOutput, title: "Live transcript preview",
                subtitle: "Show recent words above the indicator while recording.",
                isOn: $settings.dictationLivePreview)
            .settingsEnabled(supportsPreview)
            settingToggle(
                anchor: .dictationOutput, title: "Two-line live preview",
                subtitle: "Wrap the live transcript across two lines.",
                isOn: $settings.dictationTwoLinePreview)
            .settingsEnabled(supportsPreview && settings.dictationLivePreview)
            if !supportsPreview {
                Text("Live preview is not available for this model.").font(.caption).foregroundStyle(.secondary)
            }
            SettingsRow(title: String(localized: "Preview")) {
                DictationIndicatorPreviews(
                    style: settings.dictationIndicatorStyle,
                    showsTranscript: supportsPreview && settings.dictationLivePreview,
                    twoLines: settings.dictationTwoLinePreview,
                    animatesTranscript: settings.dictationAnimateTranscript)
            }
            settingToggle(
                anchor: .dictationOutput, title: "Show idle indicator",
                subtitle: "Keep a small bar visible when dictation is ready.",
                isOn: $settings.dictationIdleIndicator)
            settingToggle(
                anchor: .dictationOutput, title: "Play sounds",
                subtitle: "Play a sound when recording starts and stops.",
                isOn: $settings.dictationPlaysSounds)
        } header: {
            SettingsSectionHeader(.dictationOutput)
        } footer: {
            Text(
                "Press Return to finish dictating or Escape to cancel. Protected fields may refuse insertion."
            )
        }
    }

    @ViewBuilder private var dictionarySection: some View {
        @Bindable var settings = settings
        Section {
            SettingsRow(
                title: "Auto-learn words",
                subtitle: String(localized: "Learn spelling corrections while the dictation field is focused."),
                anchor: .dictationDictionary
            ) { EmptyView() }
            HStack(spacing: Theme.Spacing.lg) {
                TextField("Word or phrase", text: $dictionaryWord, prompt: Text("Word or phrase"))
                    .labelsHidden()
                TextField(
                    "Misspelling (optional)", text: $dictionaryMisspelling,
                    prompt: Text("Misspelling (optional)")
                )
                .labelsHidden()
                Button("Add", action: addDictionaryWord)
                    .disabled(dictionaryWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .onSubmit(addDictionaryWord)
            ForEach(mainApp.status.corrections) { correction in
                let title =
                    correction.original == correction.spelling
                    ? correction.spelling : "\(correction.original) → \(correction.spelling)"
                SettingsRow(
                    title: title,
                    subtitle: correction.isManual ? nil : String(localized: "Learned from your edits")
                ) {
                    Button(role: .destructive) {
                        mainApp.send(.removeCorrection(correction))
                    } label: {
                        Text("Remove")
                    }
                    .buttonStyle(.dangerAction)
                }
            }
        } header: {
            SettingsSectionHeader(.dictationDictionary)
        }

    }

    private func addDictionaryWord() {
        guard
            let correction = DictationCorrection.manual(
                spelling: dictionaryWord, misspelling: dictionaryMisspelling)
        else { return }
        let word = dictionaryWord
        let misspelling = dictionaryMisspelling
        Task {
            guard (try? await mainApp.dictation(.addCorrection(correction))) != nil,
                dictionaryWord == word, dictionaryMisspelling == misspelling
            else { return }
            dictionaryWord = ""
            dictionaryMisspelling = ""
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.dictationEnabled },
            set: { mainApp.send(.setDictationEnabled($0)) })
    }

    private func settingToggle(
        anchor: SettingsAnchor, title: LocalizedStringResource, subtitle: LocalizedStringResource,
        isOn: Binding<Bool>
    ) -> some View {
        SettingsRow(title: title, subtitle: subtitle.resolved(), subtitleLineLimit: 2, anchor: anchor) {
            Toggle(isOn: isOn) { Text(title) }
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private var indicatorShapeBinding: Binding<DictationIndicatorStyle.Shape> {
        Binding(
            get: { settings.dictationIndicatorStyle.shape },
            set: { shape in
                let style = settings.dictationIndicatorStyle
                settings.dictationIndicatorStyle = .init(
                    shape: shape, isDark: style.isDark, usesGrayBackground: false)
            })
    }

    private var indicatorDarkModeBinding: Binding<Bool> {
        Binding(
            get: { settings.dictationIndicatorStyle.isDark },
            set: { isDark in
                let style = settings.dictationIndicatorStyle
                settings.dictationIndicatorStyle = .init(
                    shape: style.shape, isDark: isDark, usesGrayBackground: false)
            })
    }

    private var microphoneBinding: Binding<String> {
        Binding(
            get: { settings.dictationMicrophone ?? "" },
            set: { settings.dictationMicrophone = $0.isEmpty ? nil : $0 })
    }

    private struct DownloadProgressView: View {
        @Environment(MainAppLink.self) private var mainApp
        let models: MainAppStatus.DictationModels

        var body: some View {
            let progress = models.downloadProgress
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                LabeledContent {
                    Button("Cancel") { mainApp.send(.cancelDictationDownload) }
                } label: {
                    Text(title)
                }
                if let progress, progress.total > 0 {
                    ProgressView(value: Double(progress.received), total: Double(progress.total))
                        .tint(.accentColor)
                        .accessibilityLabel("Model download progress")
                    HStack {
                        let received = progress.received.formatted(.byteCount(style: .file))
                        let total = progress.total.formatted(.byteCount(style: .file))
                        Text("\(received) of \(total)")
                        Spacer()
                        Text(
                            Double(progress.received) / Double(progress.total),
                            format: .percent.precision(.fractionLength(0)))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Preparing model download")
                }
            }
        }

        private var title: String {
            guard let progress = models.downloadProgress else {
                return String(localized: "Preparing download…")
            }
            return progress.total > 0 && progress.received >= progress.total
                ? String(localized: "Finishing download…") : String(localized: "Downloading model…")
        }
    }
}

struct DictationListeningPreview: View {
    @Environment(AppSettings.self) private var settings
    let style: DictationIndicatorStyle

    var body: some View {
        DictationIndicatorView(
            style: style, phase: .listening, hidesStatusText: settings.dictationHideIndicatorText,
            levels: [0.05, 0.25, 0.55, 0.75, 0.45, 0.25, 0.05])
    }
}

struct DictationIndicatorPreviews: View {
    @Environment(AppSettings.self) private var settings
    let style: DictationIndicatorStyle
    var showsTranscript = false
    var twoLines = false
    var animatesTranscript = true
    @Environment(\.appearsActive) private var appearsActive
    @State private var transcribing = DictationIndicatorView.Phase.randomTranscribing()
    @State private var scrolledIntoView = true

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: Theme.Spacing.xl) { previews }
            VStack(spacing: Theme.Spacing.md) { previews }
        }
        .onScrollVisibilityChange { scrolledIntoView = $0 }
    }

    private var previews: some View {
        Group {
            VStack(spacing: Theme.Spacing.md) {
                if showsTranscript {
                    DictationTranscriptView(
                        transcript: String(
                            localized: "For Friday, no sorry, Monday, book the room, invite the team, and send the agenda."),
                        animates: animatesTranscript, twoLines: twoLines, style: style,
                        maximumWidth: Theme.Size.dictationSettingsPreviewWidth)
                        .id(twoLines)
                }
                DictationListeningPreview(style: style)
            }
            ZStack {
                if style.showsProcessingText(hidesStatusText: settings.dictationHideIndicatorText) {
                    DictationProcessingWidth(style: style)
                }
                DictationIndicatorView(
                    style: style, phase: transcribing, hidesStatusText: settings.dictationHideIndicatorText,
                    cyclesWords: appearsActive && scrolledIntoView)
            }
        }
    }
}
