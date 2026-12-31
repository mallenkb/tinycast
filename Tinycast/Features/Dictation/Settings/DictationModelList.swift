import SwiftUI

struct DictationModelList: View {
    enum Kind { case speech, cleanup }

    let kind: Kind
    @Environment(AppSettings.self) var settings
    @Environment(MainAppLink.self) var mainApp
    @Environment(SettingsNavigationState.self) private var navigation
    @Environment(DictationWritingCoordinator.self) private var writing
    @State var englishOnly = false
    @State var modelSort = ModelSort.recommended
    @State private var expanded = false
    @State private var confirming: DictationModelChoice?
    @State private var requestID: UUID?
    @State private var failure: String?

    private var status: MainAppStatus { mainApp.status }

    var selection: DictationModelChoice {
        switch kind {
        case .speech: settings.dictationUsesApple ? .appleSpeech : .speech(settings.dictationModel)
        case .cleanup: writing.selectedLocalModel.map(DictationModelChoice.cleanup) ?? .appleCleanup
        }
    }

    private var choices: [DictationModelChoice] {
        if case .cleanup = kind {
            return [.cleanup(.hexV31), .cleanup(.emberon2), .cleanup(.s1Mini), .cleanup(.s1ASRCleanup), .appleCleanup]
        }
        if expanded {
            let models = sortedModels.filter { !englishOnly || $0.isEnglishOnly }
            return models.map(DictationModelChoice.speech) + [.appleSpeech]
        }
        let quick: [DictationModel] = [.ultra, .v3, .tinyASR, .whisperBase, .cohereNano, .tsttTiny, .tsttAccurate]
        let other = DictationModel.allCases.filter {
            !quick.contains($0) && (status.dictationModels.isInstalled($0)
                || status.dictationModels.downloading == $0 || selection == .speech($0))
        }
        return (quick + other).map(DictationModelChoice.speech) + [.appleSpeech]
    }

    var body: some View {
        let models = choices
        let installed = models.filter { $0.installed(in: status) }
        let available = models.filter { !$0.installed(in: status) }
        if expanded { catalogFilters }
        Section {
            if expanded, installed.count > 1 { comparisonHeader }
            ForEach(installed, id: \.self) { choice in
                row(choice, installed: true)
                if confirming == choice {
                    DictationRemovalPrompt(name: choice.name, size: choice.size) {
                        confirming = nil
                        remove(choice)
                    } cancel: {
                        confirming = nil
                    }
                }
            }
            if kind == .speech && !expanded { languagePicker.dictationRowInsets() }
        } header: {
            if kind == .speech {
                SettingsSectionHeader(anchor: .dictationSpeech) {
                    if expanded {
                        Text(verbatim: installedSummary(installed))
                    } else {
                        Text("On this Mac")
                    }
                }
            } else {
                Text("On this Mac")
            }
        } footer: {
            if case .cleanup = kind, selection == .appleCleanup, let reason = writing.unavailableReason {
                Text(reason)
            }
            if let failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
            if kind == .cleanup && available.isEmpty { privacyNote }
        }
        .onDisappear { requestID = nil }
        .onChange(of: navigation.scrollRequest, initial: true) { _, request in
            guard kind == .speech, let anchor = request?.target.anchor else { return }
            if anchor == .dictationModel || anchor == .dictationMemory { expanded = true }
        }
        if kind == .speech || !available.isEmpty {
            Section {
                if available.isEmpty {
                    Text("All models in this list are installed.")
                        .foregroundStyle(.secondary)
                } else {
                    if expanded { comparisonHeader }
                    ForEach(available, id: \.self) { choice in
                        row(choice, installed: false)
                    }
                }
            } header: {
                HStack {
                    Text("Available")
                    if kind == .speech {
                        Spacer()
                        catalogButton
                    }
                }
            } footer: {
                privacyNote
            }
        }
        if expanded { memorySection }
    }

    private var catalogButton: some View {
        Button {
            confirming = nil
            expanded.toggle()
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                if expanded { Text("Show fewer") } else { Text("All models") }
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.link)
    }

    private var privacyNote: some View {
        Label {
            switch kind {
            case .speech: Text("Audio stays on this Mac.")
            case .cleanup: Text("Cleanup runs on this Mac.")
            }
        } icon: {
            Image(systemName: "lock")
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func row(_ choice: DictationModelChoice, installed: Bool) -> some View {
        let selected = selection == choice
        return HStack(spacing: Theme.Spacing.lg) {
            if installed {
                Button {
                    select(choice)
                } label: {
                    HStack(spacing: Theme.Spacing.xl) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: Theme.Typography.menuSymbolSize))
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            .accessibilityHidden(true)
                        modelLabel(choice)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .settingsEnabled(!isRemoving(choice))
                menu(choice, selected: selected)
                    .frame(width: Theme.Size.settingsRowButton)
                    .frame(width: expanded ? Theme.Size.dictationDownloadAction : nil, alignment: .trailing)
            } else {
                modelLabel(choice)
                downloadControl(choice)
                    .frame(minWidth: Theme.Size.dictationDownloadAction, alignment: .trailing)
            }
        }
        .dictationRowInsets()
    }

    private func modelLabel(_ choice: DictationModelChoice) -> some View {
        HStack(spacing: Theme.Spacing.xl) {
            choice.mark.resizable().scaledToFit()
                .frame(width: Theme.Size.settingsRowIcon, height: Theme.Size.settingsRowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                if expanded, case .speech(let model) = choice {
                    Text(verbatim: choice.name).fontWeight(.medium)
                    Text(verbatim: model.coverage).font(.subheadline).foregroundStyle(.secondary)
                        .help(languageNames(for: model))
                    if choice.recommended { recommendation }
                } else {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text(verbatim: choice.name).fontWeight(.medium)
                        if choice.recommended { recommendation }
                    }
                    Text(verbatim: choice.detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            if expanded, case .speech(let model) = choice {
                comparison(for: model)
            } else {
                Text(verbatim: choice.metadata)
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var recommendation: some View {
        Text("Recommended").font(.caption.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xxs)
            .background(Theme.Colors.cardStroke, in: Capsule())
    }

    @ViewBuilder private func menu(_ choice: DictationModelChoice, selected: Bool) -> some View {
        switch choice {
        case .speech(let model):
            DictationSpeechMenu(model: model, inUse: selected) { confirming = choice }
        case .cleanup:
            if !selected {
                DictationModelMenu(
                    name: choice.name, reveal: nil,
                    canRemove: !status.cleanup.busy && status.cleanup.downloading == nil
                ) { confirming = choice }
            }
        case .appleSpeech, .appleCleanup: EmptyView()
        }
    }

    private func isRemoving(_ choice: DictationModelChoice) -> Bool {
        guard case .speech(let model) = choice else { return false }
        return status.dictationModels.removing == model
    }

    private func select(_ choice: DictationModelChoice) {
        guard choice.installed(in: status), !isRemoving(choice) else { return }
        confirming = nil
        requestID = nil
        failure = nil
        switch choice {
        case .appleSpeech: settings.dictationUsesApple = true
        case .speech(let model): use(model)
        case .appleCleanup: settings.dictationCleanupEngine = "appleIntelligence"
        case .cleanup(let model): settings.dictationCleanupEngine = model.rawValue
        }
    }

    @ViewBuilder private func downloadControl(_ choice: DictationModelChoice) -> some View {
        let speech = status.dictationModels
        let cleanup = status.cleanup
        switch choice {
        case .speech(let model) where speech.downloading == model:
            DictationDownloadButton(received: speech.received, total: speech.total) {
                requestID = nil
                mainApp.send(.cancelDictationDownload)
            }
        case .cleanup(let model) where cleanup.downloading == model:
            DictationDownloadButton(received: cleanup.downloadedBytes, total: model.downloadBytes) {
                requestID = nil
                mainApp.send(.cancelCleanupDownload(model))
            }
        default:
            Button("Get") { download(choice) }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityLabel(String(localized: "Download \(choice.name)"))
                .settingsEnabled(requestID == nil && !downloading && !isRemoving(choice))
        }
    }

    private var downloading: Bool {
        switch kind {
        case .speech: status.dictationModels.downloading != nil
        case .cleanup: status.cleanup.downloading != nil
        }
    }

    private func download(_ choice: DictationModelChoice) {
        let call: DictationCall
        switch choice {
        case .speech(let model): call = .downloadSpeech(model)
        case .cleanup(let model): call = .downloadCleanup(model)
        case .appleSpeech, .appleCleanup: return
        }
        let previous = selection
        let id = UUID()
        requestID = id
        failure = nil
        Task {
            do {
                try await mainApp.dictation(call)
                guard requestID == id else { return }
                requestID = nil
                if selection == previous, choice.installed(in: status) {
                    select(choice)
                }
            } catch {
                guard requestID == id else { return }
                requestID = nil
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    private func remove(_ choice: DictationModelChoice) {
        guard selection != choice else { return }
        switch choice {
        case .speech(let model):
            guard !status.dictationModels.transcribing, status.dictationModels.removing == nil else { return }
            mainApp.send(.removeDictationModel(model))
        case .cleanup(let model):
            guard !status.cleanup.busy, status.cleanup.downloading == nil else { return }
            failure = nil
            Task {
                do {
                    try await mainApp.dictation(.removeCleanup(model))
                } catch {
                    failure = error.localizedDescription
                }
            }
        case .appleSpeech, .appleCleanup: break
        }
    }
}

struct DictationSpeechMenu: View {
    let model: DictationModel
    let inUse: Bool
    let confirm: () -> Void
    @Environment(DictationCoordinator.self) private var coordinator
    @Environment(MainAppLink.self) private var mainApp

    var body: some View {
        let status = mainApp.status.dictationModels
        DictationModelMenu(
            name: model.title,
            reveal: {
                NSWorkspace.shared.activateFileViewerSelecting([coordinator.models.directory(for: model)])
            },
            canRemove: !status.transcribing && status.removing == nil,
            remove: inUse ? nil : confirm
        )
    }
}

struct DictationRemovalPrompt: View {
    let name: String
    let size: String
    let remove: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Text("Remove \(name)? This frees \(size). You can download it again later.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Spacing.lg)
            Button("Cancel", action: cancel)
            Button("Remove Download", role: .destructive, action: remove).buttonStyle(.dangerAction)
        }
    }
}
