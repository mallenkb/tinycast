import SwiftUI

extension DictationModelList {
    enum ModelSort: CaseIterable {
        case recommended, accuracy, speed, size

        var title: LocalizedStringKey {
            switch self {
            case .recommended: "Recommended"
            case .accuracy: "Fewest errors"
            case .speed: "Fastest"
            case .size: "Smallest"
            }
        }
    }

    /// Unmeasured models sort last, so a missing figure never reads as the best one.
    var sortedModels: [DictationModel] {
        func ordered(_ value: (DictationModel) -> Double?) -> [DictationModel] {
            Self.listedModels.sorted { lhs, rhs in
                switch (value(lhs), value(rhs)) {
                case let (left?, right?): left < right
                case (.some, nil): true
                default: false
                }
            }
        }
        switch modelSort {
        case .recommended: return Self.listedModels
        case .accuracy: return ordered { Self.benchmark(for: $0).errors.flatMap(Double.init) }
        case .speed: return ordered { Self.benchmark(for: $0).speed.map { -Double($0) } }
        case .size: return ordered { Double($0.approximateInstalledMegabytes) }
        }
    }

    private static let listedModels: [DictationModel] = [
        .ultra, .cohereNano, .tsttAccurate, .tsttTiny, .fluidMini, .fluidPro, .unified, .cohereQ8, .phonon2, .redux, .v3,
        .tinyASR, .whisperBase, .qwenSmall, .v2, .qwenLarge
    ]

    var catalogFilters: some View {
        Section {
            HStack(spacing: Theme.Spacing.lg) {
                Picker("Languages", selection: $englishOnly) {
                    Text("Any language").tag(false)
                    Text("English only").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: Theme.Spacing.lg)
                Picker("Sort", selection: $modelSort) {
                    ForEach(ModelSort.allCases, id: \.self) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            languagePicker
        } header: {
            SettingsSectionHeader(.dictationModel)
        } footer: {
            if !settings.dictationUsesApple && !settings.dictationModel.supportsLivePreview {
                Text("Live preview is not available for this model.")
            }
        }
    }

    func installedSummary(_ installed: [DictationModelChoice]) -> String {
        let models = installed.compactMap { choice -> DictationModel? in
            guard case .speech(let model) = choice else { return nil }
            return model
        }
        let megabytes = models.reduce(0) { $0 + $1.approximateInstalledMegabytes }
        let size = (Int64(megabytes) * 1_000_000).formatted(.byteCount(style: .file))
        return models.count == 1
            ? String(localized: "On this Mac · 1 model · \(size)")
            : String(localized: "On this Mac · \(models.count) models · \(size)")
    }

    var comparisonHeader: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Text("Model").frame(maxWidth: .infinity, alignment: .leading)
            modelStatColumns(
                size: String(localized: "Size"), speed: String(localized: "Speed"),
                errors: "WER/100", isHeader: true)
            Text("Live")
                .frame(width: Theme.Size.dictationModelLive)
                .help("Shows words in the preview while you speak.")
            Color.clear.frame(width: Theme.Size.dictationDownloadAction, height: 0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.dictationRowHorizontal)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    func comparison(for model: DictationModel) -> some View {
        HStack(spacing: Theme.Spacing.lg) {
            modelStatColumns(
                size: DictationModelChoice.speech(model).size, speed: Self.speedLabel(for: model),
                errors: Self.benchmark(for: model).errors ?? String(localized: "Not measured"))
                .font(.caption).foregroundStyle(.secondary)
                .help(benchmarkHelp(for: model))
            liveIndicator(model.supportsLivePreview)
        }
    }

    private func modelStatColumns(size: String, speed: String, errors: String, isHeader: Bool = false) -> some View {
        HStack(spacing: Theme.Spacing.lg) {
            Text(verbatim: size).frame(width: Theme.Size.dictationModelStat, alignment: .leading)
            Text(verbatim: speed).frame(width: Theme.Size.dictationModelStat, alignment: .leading)
            Group {
                if isHeader {
                    Text(verbatim: errors)
                        .help("Errors per 100 words")
                        .accessibilityLabel("Errors per 100 words")
                } else {
                    Text(verbatim: errors)
                }
            }
            .frame(width: Theme.Size.dictationModelErrors, alignment: .leading)
        }
        .lineLimit(isHeader ? nil : 1)
        .fixedSize(horizontal: false, vertical: true)
        .minimumScaleFactor(0.8)
        .monospacedDigit()
    }

    private func liveIndicator(_ isLive: Bool) -> some View {
        Image(systemName: isLive ? "checkmark" : "minus")
            .font(.caption.weight(isLive ? .semibold : .regular))
            .foregroundStyle(isLive ? Color.accentColor : Color.secondary)
            .frame(width: Theme.Size.dictationModelLive, alignment: .center)
            .help(isLive
                ? String(localized: "Shows words in the preview while you speak.")
                : String(localized: "Shows the text only after you stop speaking."))
            .accessibilityLabel(isLive ? String(localized: "Live preview") : String(localized: "No live preview"))
    }

    /// Speed is a multiple of real time. Errors are per 100 reference words.
    private static func benchmark(for model: DictationModel) -> (speed: Int?, errors: String?) {
        switch model {
        case .unified: (144, "1.7")
        case .v2: (nil, "1.9")
        case .ultra: (151, "2.1")
        case .fluidMini: (417, "1.5")
        case .fluidPro: (237, nil)
        case .v3: (149, "2.3")
        case .phonon2: (159, "2.5")
        case .redux: (84, "2.7")
        case .cohereQ8: (11, "1.5")
        case .tsttTiny: (189, "3.5")
        case .tsttAccurate: (78, "2.4")
        case .whisperBase: (336, "3.1")
        case .tinyASR: (123, "5.6")
        case .cohereNano, .qwenSmall, .qwenLarge: (nil, nil)
        }
    }

    private static func speedLabel(for model: DictationModel) -> String {
        guard let speed = benchmark(for: model).speed else {
            return model.isQwen ? String(localized: "Moderate") : String(localized: "Not measured")
        }
        if speed >= 140 { return String(localized: "Very fast") }
        return speed >= 80 ? String(localized: "Fast") : String(localized: "Slow")
    }

    private func benchmarkHelp(for model: DictationModel) -> String {
        if model == .tinyASR, let speed = Self.benchmark(for: model).speed {
            return String(
                localized: "Tinycast measured \(speed)× real time on an Apple M5 Pro using 44 LibriSpeech test-clean recordings."
            )
        }
        let source: String
        if model.family == .tstt {
            source = "https://github.com/\(model.repository)/blob/\(model.revision)/docs/BENCHMARKS.md"
        } else if model == .whisperBase {
            source = "https://github.com/Heman10x-NGU/whisper.blood/tree/9d2bb14a1a004902de43393d4eced2e2a5d3d0c3"
        } else if model.family == .fluidSpeech || model == .cohereNano {
            source = "https://huggingface.co/\(model.repository)"
        } else if model == .unified {
            source = "https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml"
        } else if model == .v2 || model == .cohereQ8 {
            source = "https://github.com/moona3k/macparakeet#asr-benchmarks"
        } else {
            source = "https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md"
        }
        return String(localized: "External benchmark; results vary by device.") + "\n" + source
    }

    private static let cohereLanguages: Set<String> = [
        "English", "French", "German", "Spanish", "Italian", "Portuguese", "Dutch", "Polish",
        "Greek", "Arabic", "Japanese", "Chinese", "Vietnamese", "Korean"
    ]

    private var availableLanguages: [DictationLanguage] {
        DictationLanguage.allCases.filter {
            !settings.dictationModel.isCohere || (Self.cohereLanguages.contains($0.rawValue) && $0 != .english)
        }
    }

    func languageNames(for model: DictationModel) -> String {
        if model.isEnglishOnly { return String(localized: "English only") }
        let codes = ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
                     "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"]
        let names: [String]
        if model.isCohere {
            names = DictationLanguage.allCases.filter { Self.cohereLanguages.contains($0.rawValue) }
                .map { $0.displayName(locale: .current) }
        } else if model.isQwen {
            names = DictationLanguage.allCases.map { $0.displayName(locale: .current) }
        } else {
            names = codes.map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }
        }
        return ListFormatter.localizedString(byJoining: names.sorted())
    }

    func use(_ model: DictationModel) {
        if model.isCohere, let language = settings.dictationLanguage, !Self.cohereLanguages.contains(language) {
            settings.dictationLanguage = nil
        }
        settings.dictationModel = model
        settings.dictationUsesApple = false
    }

    @ViewBuilder var languagePicker: some View {
        if case .speech(let model) = selection, mainApp.status.dictationModels.isInstalled(model),
           model.isQwen || model.isCohere || (!model.isEnglishOnly && settings.dictationCleanupEngine == "hexV31") {
            Picker(selection: languageBinding) {
                if model.isCohere {
                    Text(verbatim: DictationLanguage.english.displayName(locale: .current)).tag("")
                } else {
                    Text(LocalizedStringResource("dictation-language-auto", defaultValue: "Auto")).tag("")
                }
                Divider()
                ForEach(availableLanguages) { language in
                    Text(language.displayName(locale: .current)).tag(language.rawValue)
                }
            } label: {
                SettingsRowTitle(.dictationModel, "Language")
            }
        }
    }

    private var languageBinding: Binding<String> {
        Binding(
            get: { settings.dictationLanguage ?? "" },
            set: {
                settings.dictationLanguage = $0.isEmpty ? nil : $0
            })
    }

    @ViewBuilder var memorySection: some View {
        @Bindable var settings = settings
        if !settings.dictationUsesApple {
            Section {
                Picker(selection: $settings.dictationIdleRelease) {
                    ForEach(DictationIdleRelease.allCases) { option in
                        Text(option.title(locale: .current)).tag(option)
                    }
                } label: {
                    SettingsRowTitle(.dictationMemory, "Release model from memory")
                }
            } header: {
                SettingsSectionHeader(.dictationMemory)
            } footer: {
                Text("Releasing it when idle frees memory. The next dictation takes a moment longer.")
            }
        }
    }
}
