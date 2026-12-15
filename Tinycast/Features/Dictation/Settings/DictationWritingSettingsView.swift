import SwiftUI

struct DictationWritingSettingsView: View {
    let page: DictationSettingsPage
    @Environment(MainAppLink.self) private var mainApp
    @Environment(DictationWritingCoordinator.self) private var writing
    @Environment(AppSettings.self) private var settings
    @Environment(SettingsNavigationState.self) private var navigation
    private var editing: UUID? {
        if case .dictationTransform(let id) = navigation.detail { return id }
        return nil
    }
    private var editorVisible: Bool { navigation.detail != nil }
    @State private var name = ""
    @State private var instructions = ""
    @State private var sample = String(
        localized: "For Friday, no sorry, Monday, book the room, invite the team, and send the agenda.")
    @State private var result = ""
    @State private var error = ""
    @State private var previewing = false
    @State private var operation: Task<Void, Never>?
    @State private var download: Task<Void, Never>?
    @State private var operationID = UUID()
    @State private var previewApp = DictationPreviewApp.slack
    @State private var showsCleanupModels = false
    @State private var modelSelectionID = UUID()
    @State private var cleanupModelQuery = ""

    private var localCleanupModels: [DictationCleanupModel.Variant] {
        let models: [DictationCleanupModel.Variant] = [.emberon2, .hexV31, .s1Mini, .s1ASRCleanup]
        let installed = models.filter { mainApp.status.cleanup.isInstalled($0) }
        return installed + models.filter { !installed.contains($0) }
    }

    var body: some View {
        @Bindable var settings = settings
        Group {
            if page == .cleanup {
                cleanupSections
            }
            if page == .apps {
                Section {
                    formatOptions
                } header: {
                    SettingsSectionHeader(anchor: .dictationApps) { Text("App formatting") }
                }
                DictationAppOverrides()
            }
            if page == .transforms && !editorVisible {
                Section {
                    let hasDefaultTransform = writing.store.savedTransforms.contains {
                        $0.id.uuidString == settings.dictationTransformID
                    }
                    Toggle(isOn: $settings.dictationAutoTransform) {
                        SettingsRowTitle(.dictationTransforms, "After dictation")
                    }
                    .toggleStyle(.switch)
                    .disabled(!hasDefaultTransform && !settings.dictationAutoTransform)
                    if settings.dictationAutoTransform && !settings.dictationSmartCleanup {
                        modelCard
                    }
                    Picker("Default transform", selection: $settings.dictationTransformID) {
                        if !hasDefaultTransform {
                            Text("No transform").tag(settings.dictationTransformID)
                        }
                        ForEach(writing.store.savedTransforms) { transform in
                            Text(verbatim: transform.name).tag(transform.id.uuidString)
                        }
                    }
                    .disabled(writing.store.savedTransforms.isEmpty)
                    ForEach(writing.store.savedTransforms) { transform in
                        HStack(spacing: Theme.Spacing.lg) {
                            Button {
                                navigation.openDetail(.dictationTransform(transform.id))
                            } label: {
                                Text(verbatim: transform.name).frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                            Button("Edit") { navigation.openDetail(.dictationTransform(transform.id)) }
                        }
                    }
                    SettingsRow(title: writing.store.paragraphs.name) {
                        ShortcutRecorder(action: .dictationTransform(id: DictationTransform.paragraphsID))
                    }
                    Button {
                        navigation.openDetail(.dictationTransform(nil))
                    } label: {
                        SettingsRowTitle(.dictationTransforms, "Create transform")
                    }
                    if let model = transformDownload {
                        modelRow(model)
                    } else if writing.selectedLocalModel == nil, let reason = writing.transformUnavailableReason {
                        Text(reason).foregroundStyle(.secondary)
                    }
                } header: {
                    SettingsSectionHeader(.dictationTransforms)
                } footer: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Transforms use the engine selected in Text cleanup.")
                        Text("Shortcuts transform the latest History entry for review without pasting.")
                    }
                }
            }
            if page == .transforms && editorVisible {
                Section("Edit transform") {
                    TextField("Name", text: $name)
                    if let editing {
                        SettingsRow(title: "Shortcut") {
                            ShortcutRecorder(action: .dictationTransform(id: editing))
                        }
                        Button("Delete", role: .destructive) {
                            if let transform = writing.store.transforms.first(where: { $0.id == editing }) {
                                writing.remove(transform)
                                navigation.dismissDetail()
                            }
                        }
                    }
                    TextField("Instructions", text: $instructions, axis: .vertical).lineLimit(3...8)
                    HStack {
                        Spacer()
                        Button("Cancel") { navigation.dismissDetail() }
                        Button("Save") {
                            let transform = DictationTransform(
                                id: editing ?? UUID(),
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines))
                            if writing.save(transform) {
                                navigation.dismissDetail()
                            }
                        }.disabled(
                            name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || name.count > 60 || instructions.count > 2_000)
                    }
                }
            }
            if page == .transforms && editorVisible {
                Section("Preview") {
                    TextField("Sample transcript", text: $sample, axis: .vertical).lineLimit(2...5)
                    HStack {
                        if previewing { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Preview") { preview() }.disabled(
                            previewing || mainApp.status.cleanup.downloading != nil || sample.isEmpty)
                    }
                    if !result.isEmpty { Text(verbatim: result).textSelection(.enabled) }
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }
            }
            if page == .cleanup && !error.isEmpty { Text(error).foregroundStyle(.red) }
        }
        .onDisappear {
            operation?.cancel(); download?.cancel()
        }
        .onChange(of: settings.dictationHexStyle) { clearPreview() }
        .onChange(of: settings.dictationCleanupEngine) { clearPreview() }
        .onChange(of: settings.dictationSmartCleanup) { clearPreview() }
        .onChange(of: settings.dictationAdvancedCleanup) { clearPreview() }
        .onChange(of: settings.dictationRemovesFillerWords) { clearPreview() }
        .onChange(of: navigation.detail, initial: true) { loadEditor() }
        .onChange(of: sample) { clearPreview() }
        .onChange(of: instructions) { clearPreview() }
        .onChange(of: settings.dictationAutoTransform) { clearPreview() }
        .onChange(of: settings.dictationTransformID) { clearPreview() }
    }

    private var usesHex: Bool {
        settings.dictationSmartCleanup && writing.selectedLocalModel == .hexV31
    }

    @ViewBuilder private var cleanupSections: some View {
        @Bindable var settings = settings
        Section {
            DictationCleanupLevelPicker(mode: $settings.dictationCleanupMode).dictationRowInsets()
            if settings.dictationSmartCleanup { modelCard.dictationRowInsets() }
            if usesHex {
                Picker("Writing style", selection: $settings.dictationHexStyle) {
                    ForEach(HexCleanupStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .dictationRowInsets()
            }
        }
        Section {
            if usesHex {
                Toggle(isOn: $settings.dictationHexWindowTerms) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Use names from the active window")
                        Text("Requires Accessibility access to read window text when dictation starts.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .dictationRowInsets()
                .settingsEnabled(settings.dictationHexStyle != .verbatim)
            }
            paragraphOptions.dictationRowInsets()
        }
        Section {
            DictationCleanupStage(app: $previewApp)
        } header: {
            Text("Preview")
        }
    }

    @ViewBuilder private var paragraphOptions: some View {
        @Bindable var settings = settings
        let arranges = settings.dictationCleanupMode == .advanced || settings.dictationCleanupMode == .smart
        HStack(spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                SettingsRowTitle(.dictationCleanup, "Paragraphs")
                if !arranges {
                    Text("Needs Advanced or Smart cleanup").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Theme.Spacing.lg)
            Picker("Paragraphs", selection: $settings.dictationParagraphs) {
                Text("At pauses and topic changes").tag(DictationParagraphs.automatic)
                Text("When I say \u{201C}new paragraph\u{201D}").tag(DictationParagraphs.spoken)
                Text("Never").tag(DictationParagraphs.never)
            }
            .labelsHidden()
            .fixedSize()
        }
        .settingsEnabled(arranges)
    }

    @ViewBuilder private var modelCard: some View {
        let model = writing.selectedLocalModel
        let installed = model.map { mainApp.status.cleanup.isInstalled($0) } ?? true
        HStack(spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: writing.cleanupEngineName)
                Group {
                    if let model {
                        let size = model.downloadBytes.formatted(.byteCount(style: .file))
                        Text(installed
                            ? String(localized: "Downloaded · \(size) · on this Mac")
                            : String(localized: "\(size) · runs on this Mac"))
                    } else if let reason = writing.unavailableReason {
                        Text(reason)
                    } else {
                        Text("Built into macOS")
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.lg)
            if let active = mainApp.status.cleanup.downloading {
                if active != model { Text(verbatim: active.name).font(.caption) }
                downloadProgress(active)
            } else if let model, !installed {
                Button("Download") { startDownload(model) }.buttonStyle(.link)
            }
            Button("Change…") {
                cleanupModelQuery = ""
                showsCleanupModels = true
            }
        }
        .sheet(isPresented: $showsCleanupModels, onDismiss: { modelSelectionID = UUID() }) {
            cleanupModelPicker
        }
    }

    private func downloadProgress(_ model: DictationCleanupModel.Variant) -> some View {
        let bytes = Double(mainApp.status.cleanup.downloadedBytes)
        let total = Double(model.downloadBytes)
        return HStack(spacing: Theme.Spacing.sm) {
            ProgressView(value: bytes, total: total)
                .progressViewStyle(.linear)
                .frame(width: Theme.Size.dictationCleanupProgress)
                .accessibilityLabel("Model download progress")
            Text(bytes / total, format: .percent.precision(.fractionLength(0)))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Button("Cancel") { download?.cancel(); mainApp.send(.cancelHexDownload) }.buttonStyle(.link)
        }
    }

    private var cleanupModelPicker: some View {
        let models = localCleanupModels.filter {
            cleanupModelQuery.isEmpty || $0.name.localizedStandardContains(cleanupModelQuery)
        }
        let apple = String(localized: "Apple Intelligence")
        let showsApple = cleanupModelQuery.isEmpty || apple.localizedStandardContains(cleanupModelQuery)
        return DictationModelSheet(
            title: "Smart model", query: $cleanupModelQuery, isPresented: $showsCleanupModels
        ) {
            if models.isEmpty && !showsApple {
                Text("No results").foregroundStyle(.secondary)
            }
            ForEach(models, id: \.self) { model in
                cleanupModelChoice(model)
                if model != models.last || showsApple { Divider() }
            }
            if showsApple { cleanupModelChoice(nil) }
        } actions: {
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        }
    }

    private func cleanupModelChoice(_ model: DictationCleanupModel.Variant?) -> some View {
        let selected = writing.selectedLocalModel == model
        let installed = model.map { mainApp.status.cleanup.isInstalled($0) } ?? true
        let name = model?.name ?? String(localized: "Apple Intelligence")
        return HStack(spacing: Theme.Spacing.lg) {
            if installed {
                Button {
                    modelSelectionID = UUID()
                    settings.dictationCleanupEngine = model?.rawValue ?? "appleIntelligence"
                    error = ""
                } label: {
                    HStack {
                        SymbolImage(name: selected ? "largecircle.fill.circle" : "circle",
                                    size: Theme.Typography.menuSymbolSize)
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            .accessibilityHidden(true)
                        Text(verbatim: name)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                Text(model == nil ? "Built into macOS" : "Downloaded").font(.caption).foregroundStyle(.secondary)
                if let model {
                    Menu {
                        Button("Remove \(model.name)", role: .destructive) {
                            removeCleanup(model)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel("More options")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .settingsEnabled(!mainApp.status.cleanup.busy && mainApp.status.cleanup.downloading == nil)
                }
            } else if let model {
                Text(verbatim: name)
                Spacer()
                Text(model.downloadBytes.formatted(.byteCount(style: .file))).font(.caption).foregroundStyle(.secondary)
                if mainApp.status.cleanup.downloading == model {
                    downloadProgress(model)
                } else {
                    Button("Download") { startDownload(model, selectOnCompletion: true) }
                        .settingsEnabled(mainApp.status.cleanup.downloading == nil)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.xxs)
    }

    private func removeCleanup(_ model: DictationCleanupModel.Variant) {
        Task {
            do {
                try await mainApp.dictation(.removeCleanup(model))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func startDownload(_ model: DictationCleanupModel.Variant, selectOnCompletion: Bool = false) {
        error = ""
        let previous = settings.dictationCleanupEngine
        let selectionID = modelSelectionID
        download = Task {
            do {
                try await mainApp.dictation(.downloadCleanup(model))
                if selectOnCompletion, !Task.isCancelled, showsCleanupModels, selectionID == modelSelectionID,
                    settings.dictationCleanupEngine == previous, mainApp.status.cleanup.isInstalled(model)
                {
                    settings.dictationCleanupEngine = model.rawValue
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private var formatOptions: some View {
        @Bindable var settings = settings
        let kind = previewApp.kind
        let format = settings.dictationFormatsByApp ? settings.dictationAppFormats[kind] : .full
        Toggle(isOn: $settings.dictationFormatsByApp) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                SettingsRowTitle(.dictationApps, "Format for each app").fontWeight(.semibold)
                Text("Choose how lists and paragraphs appear.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
        .dictationRowInsets()
        if settings.dictationFormatsByApp {
            Picker("App group", selection: $previewApp) {
                ForEach(DictationPreviewApp.allCases) { app in
                    Text(verbatim: app.kind.settingsTitle).tag(app)
                }
            }
            .dictationRowInsets()
            Picker(selection: $settings.dictationAppFormats[kind]) {
                ForEach(DictationFormat.allCases, id: \.self) { Text($0.settingsTitle).tag($0) }
            } label: {
                Text("Format")
                Text(verbatim: kind.settingsApps).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityLabel(Text(verbatim: kind.settingsFormatHeader))
            .help(kind.settingsEffect(of: format))
            .dictationRowInsets()
        }
        if settings.dictationFormatsByApp && format != DictationAppFormats.suggested(for: kind) {
            Button("Use suggested") { settings.dictationAppFormats[kind] = DictationAppFormats.suggested(for: kind) }
                .buttonStyle(.link)
                .font(.caption)
        }
        if settings.dictationFormatsByApp { appDetection }
    }

    @ViewBuilder private var appDetection: some View {
        @Bindable var settings = settings
        DisclosureGroup("App detection") {
            Toggle(isOn: $settings.dictationDetectsWebApps) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Recognize web apps in browsers")
                    Text("Gmail, Slack and ChatGPT in a tab get their own format. Reads the tab's address.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: $settings.dictationDetectsTerminalAgents) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Recognize coding agents in terminals")
                    Text("claude and codex in a terminal count as AI tools. Reads the window title.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            HStack {
                Spacer()
                Button("Reset formats to suggested") { settings.dictationAppFormats = DictationAppFormats() }
                    .disabled(settings.dictationAppFormats == DictationAppFormats())
            }
        }
        .dictationRowInsets()
    }

    private var transformDownload: DictationCleanupModel.Variant? {
        guard let engine = writing.selectedLocalModel?.transformEngine else { return nil }
        return mainApp.status.cleanup.isInstalled(engine) && mainApp.status.cleanup.downloading != engine ? nil : engine
    }

    @ViewBuilder
    private func modelRow(_ model: DictationCleanupModel.Variant) -> some View {
        let size = model.downloadBytes.formatted(.byteCount(style: .file))
        let title = switch model {
        case .s1Mini: "S1-mini by Superwhisper"
        case .s1ASRCleanup: "S1-ASR-Cleanup (S1-mini by Superwhisper)"
        case .emberon2, .hexV31: model.name
        }
        SettingsRow(
            title: title,
            subtitle: String(localized: "English only. \(size) download.")
        ) {
            if mainApp.status.cleanup.downloading == model {
                Button("Cancel") { download?.cancel(); mainApp.send(.cancelHexDownload) }
            } else if mainApp.status.cleanup.isInstalled(model) {
                Button(role: .destructive) {
                    removeCleanup(model)
                } label: {
                    Text("Remove")
                }
                .buttonStyle(.dangerAction)
                .disabled(mainApp.status.cleanup.busy)
            } else {
                Button("Download") {
                    error = ""
                    download = Task {
                        do { try await mainApp.dictation(.downloadCleanup(model)) } catch {
                            if !Task.isCancelled { self.error = error.localizedDescription }
                        }
                    }
                }
                .disabled(mainApp.status.cleanup.downloading != nil)
            }
        }
        if mainApp.status.cleanup.downloading == model {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ProgressView(
                    value: Double(mainApp.status.cleanup.downloadedBytes),
                    total: Double(model.downloadBytes)
                )
                .progressViewStyle(.linear)
                .accessibilityLabel("Model download progress")
                HStack {
                    if mainApp.status.cleanup.downloadedBytes >= model.downloadBytes {
                        Text("Finishing download…")
                    } else {
                        let received = mainApp.status.cleanup.downloadedBytes.formatted(.byteCount(style: .file))
                        Text("\(received) of \(size)")
                    }
                    Spacer()
                    Text(Double(mainApp.status.cleanup.downloadedBytes) / Double(model.downloadBytes),
                         format: .percent.precision(.fractionLength(0)))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
    }

    private func clearPreview() {
        operationID = UUID()
        operation?.cancel()
        previewing = false
        result = ""
        error = ""
    }

    private func loadEditor() {
        guard page == .transforms else { return }
        clearPreview()
        let transform = editing.flatMap { id in writing.store.savedTransforms.first { $0.id == id } }
        guard editing == nil || transform != nil else {
            navigation.dismissDetail()
            return
        }
        name = transform?.name ?? ""
        instructions = transform?.instructions ?? ""
    }

    private func preview() {
        clearPreview()
        let current = operationID
        previewing = true
        error = ""
        result = ""
        let text = sample
        let transform =
            editorVisible
            ? DictationTransform(
                id: editing ?? UUID(), name: name, instructions: instructions) : nil
        operation = Task {
            defer { if operationID == current { previewing = false } }
            do {
                let output = try await mainApp.dictation(.transform(text, transform))
                guard !Task.isCancelled, operationID == current else { return }
                result = output
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

private struct DictationAppOverrides: View {
    @Environment(AppSettings.self) private var settings
    @Environment(DictationWritingCoordinator.self) private var writing
    @State private var picking = false

    var body: some View {
        Section("App overrides") {
            ForEach(settings.dictationAppOverrides.keys.sorted(), id: \.self) { bundleID in
                DictationAppOverrideRow(
                    bundleID: bundleID, transforms: writing.store.savedTransforms, override: override(for: bundleID)
                ) {
                    settings.dictationAppOverrides[bundleID] = nil
                }
            }
            LabeledContent("Application") {
                Button("Choose an app…") { picking = true }
                    .popover(isPresented: $picking, arrowEdge: .bottom) {
                        AppPickerPopover(excluded: Set(settings.dictationAppOverrides.keys)) { bundleID in
                            settings.dictationAppOverrides[bundleID] = [:]
                            picking = false
                        }
                    }
            }
            .dictationRowInsets()
        }
    }

    private func override(for bundleID: String) -> Binding<DictationAppOverride> {
        Binding {
            settings.dictationAppOverrides[bundleID].flatMap(DictationAppOverride.init(stored:)) ?? .init()
        } set: {
            settings.dictationAppOverrides[bundleID] = $0.stored
        }
    }
}

private struct DictationAppOverrideRow: View {
    let bundleID: String
    let transforms: [DictationTransform]
    @Binding var override: DictationAppOverride
    let onRemove: () -> Void
    @Environment(AppIndex.self) private var appIndex

    var body: some View {
        let (name, icon) = AppPresentation.resolve(bundleID: bundleID, in: appIndex)
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                Picker("Cleanup", selection: $override.cleanup) {
                    Text("Default").tag(DictationCleanupMode?.none)
                    Text("Off").tag(DictationCleanupMode?.some(.off))
                    Text("Basic").tag(DictationCleanupMode?.some(.basic))
                    Text("Advanced").tag(DictationCleanupMode?.some(.advanced))
                    Text("Smart").tag(DictationCleanupMode?.some(.smart))
                }
                Picker("Transform", selection: $override.transform) {
                    Text("Default").tag(DictationAppOverride.Transform?.none)
                    Text("No transform").tag(DictationAppOverride.Transform?.some(.off))
                    ForEach(transforms) { transform in
                        Text(verbatim: transform.name).tag(DictationAppOverride.Transform?.some(.transform(transform.id)))
                    }
                }
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove override for \(name)")
            }
            .labelsHidden()
            .fixedSize()
        } label: {
            Label {
                Text(name).lineLimit(1)
            } icon: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
            }
        }
    }
}
