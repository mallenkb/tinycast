import Foundation

/// Where each settings.json key lives; exhaustive, so a new key fails to build until it is bound.
@MainActor
enum SettingsFileSchema {
    static func bindings(
        settings: AppSettings, ai: AISettingsStore, quickActions: QuickActionSettingsStore,
        shortcuts: HotKeySettingsFile, launcher: LauncherSettingsFile,
        windowManagement: WindowManagementSettingsFile
    ) -> [SettingsFileBinding] {
        SettingsFileKey.allCases.map { key in
            binding(
                for: key, settings: settings, ai: ai, quickActions: quickActions,
                shortcuts: shortcuts, launcher: launcher, windowManagement: windowManagement)
        }
    }

    private static func binding(
        for key: SettingsFileKey, settings: AppSettings, ai: AISettingsStore,
        quickActions: QuickActionSettingsStore, shortcuts: HotKeySettingsFile,
        launcher: LauncherSettingsFile, windowManagement: WindowManagementSettingsFile
    ) -> SettingsFileBinding {
        func bind<Root: AnyObject, Value: SettingsFileValue>(
            _ root: Root, _ path: ReferenceWritableKeyPath<Root, Value>,
            accept: @escaping (Value) -> Value? = { $0 }
        ) -> SettingsFileBinding {
            SettingsFileBinding(key, root, path, accept: accept)
        }

        switch key {
        case .launcherShortcut:
            return shortcuts.binding(
                for: key, action: .togglePalette, name: String(localized: "App Launcher"))
        case .launchAtLogin: return bind(settings, \.launchAtLogin)
        case .showInMenuBar: return bind(settings, \.showInMenuBar)
        case .networkMonitorEnabled: return bind(settings, \.networkMonitorEnabled)
        case .automaticallyCheckForUpdates: return bind(settings, \.automaticallyCheckForUpdates)
        case .popToRootTimeout: return bind(settings, \.popToRootTimeout)
        case .escapeKeyBehavior: return bind(settings, \.escapeKeyBehavior)
        case .autoSwitchInputSource: return bind(settings, \.autoSwitchInputSourceID)
        case .supportReminders: return bind(settings, \.supportRemindersEnabled)
        case .language: return bind(settings, \.language)
        case .appearance: return bind(settings, \.appearance)
        case .animationsEnabled: return bind(settings, \.animationsEnabled)
        case .typography: return bind(settings, \.typography)
        case .interfaceSize: return bind(settings, \.interfaceSize)
        case .compactMode: return bind(settings, \.compactMode)
        case .compactBarCommands:
            return bind(settings, \.compactBarCommands) {
                CommandID.validCompactBarCommands($0) ? $0 : nil
            }
        case .openOnCursorScreen: return bind(settings, \.openOnCursorScreen)
        case .paletteDraggable: return bind(settings, \.paletteDraggable)
        case .hyperKey: return bind(settings, \.hyperKey)
        case .hyperKeyIncludesShift: return bind(settings, \.hyperKeyIncludesShift)
        case .hyperKeyQuickPress: return bind(settings, \.hyperKeyQuickPress)
        case .hyperKeySecureInputCompatibility:
            return bind(settings, \.hyperKeySecureInputCompatibility)
        case .dictionaryRecentSources:
            return bind(settings, \.dictionaryRecentSources) { $0.count <= 12 ? $0 : nil }
        case .dictionaryPreferredSource: return bind(settings, \.dictionaryPreferredSource)
        case .dictionaryPronunciationSource:
            return bind(settings, \.dictionaryPronunciationSource) {
                ["nativeSpeech", "recordedAudio"].contains($0) ? $0 : nil
            }
        case .dictionaryPronunciationSlow: return bind(settings, \.dictionaryPronunciationSlow)
        case .dictionaryPronunciationVoice: return bind(settings, \.dictionaryPronunciationVoice)
        case .dictionaryPronunciationAccent: return bind(settings, \.dictionaryPronunciationAccent)
        case .calcNumberStyle: return bind(settings, \.calcNumberStyle)
        case .launcherShowsSuggestions: return bind(settings, \.launcherShowsSuggestions)
        case .rootSearchSensitivity: return bind(settings, \.rootSearchSensitivity)
        case .applicationsEnabled: return launcher.kindBinding(for: key, kind: .application)
        case .searchScopes: return bind(settings, \.searchScopes) { SearchScopes.normalize($0) }
        case .applications: return launcher.appsBinding(for: key)
        case .systemSettingsEnabled: return launcher.kindBinding(for: key, kind: .systemSettings)
        case .systemSettings: return launcher.panesBinding(for: key)
        case .systemActionsEnabled: return launcher.kindBinding(for: key, kind: .systemAction)
        case .systemActions: return launcher.systemActionsBinding(for: key)
        case .builtInCommandsEnabled: return launcher.kindBinding(for: key, kind: .command)
        case .builtInCommands: return launcher.commandsBinding(for: key, owner: nil)
        case .customCommandsEnabled: return bind(settings, \.customCommandsEnabled)
        case .customCommandsShowInLauncher: return bind(settings, \.customCommandsShowInLauncher)
        case .quicklinksEnabled: return bind(settings, \.quicklinksEnabled)
        case .quicklinksShowInLauncher: return bind(settings, \.quicklinksShowInLauncher)
        case .quicklinkOpensNewWindow: return bind(settings, \.quicklinkOpensNewWindow)
        case .quicklinkPassesSelectedText: return bind(settings, \.quicklinkPassesSelectedText)
        case .quicklinkConfirmsBeforeDelete: return bind(settings, \.quicklinkConfirmsBeforeDelete)
        case .quicklinkCommands: return launcher.commandsBinding(for: key, owner: .quicklinks)
        case .appleShortcutsEnabled: return bind(settings, \.appleShortcutsEnabled)
        case .aiEnabled: return bind(settings, \.aiEnabled)
        case .aiWebSearch: return bind(ai, \.webSearchEnabled)
        case .aiChoices: return bind(ai, \.choicesEnabled)
        case .aiExpandsReasoning: return bind(ai, \.expandsReasoning)
        case .aiSystemPrompt: return bind(ai, \.systemPrompt)
        case .aiSystemPromptEnabled: return bind(ai, \.systemPromptEnabled)
        case .aiRetention: return bind(ai, \.retention)
        case .aiOpensTo: return bind(ai, \.opensTo)
        case .aiNewChatAfter: return bind(ai, \.newChatAfter)
        case .aiToolRounds: return bind(ai, \.toolRounds)
        case .aiCommands: return launcher.commandsBinding(for: key, owner: .ai)
        case .quickActionLanguage: return bind(quickActions, \.settings.targetLanguage)
        case .quickActionCommands: return launcher.commandsBinding(for: key, owner: .quickActions)
        case .fileSearchEnabled: return bind(settings, \.fileSearchEnabled)
        case .fileSearchScopes: return bind(settings, \.fileSearchScopes)
        case .fileSearchIgnorePatterns: return bind(settings, \.fileSearchIgnorePatterns)
        case .fileSearchRemovedDefaultPatterns:
            return bind(settings, \.fileSearchRemovedDefaultPatterns)
        case .fileSearchShowInLauncher: return bind(settings, \.fileSearchShowInLauncher)
        case .fileSearchDocumentContentEnabled: return bind(settings, \.fileSearchDocumentContentEnabled)
        case .fileSearchCommands: return launcher.commandsBinding(for: key, owner: .fileSearch)
        case .notesEnabled: return bind(settings, \.notesEnabled)
        case .notesRendersMarkdown: return bind(settings, \.notesRendersMarkdown)
        case .notesShowsFormattingBar: return bind(settings, \.notesShowsFormattingBar)
        case .notesShowsInMenuBar: return bind(settings, \.notesShowsInMenuBar)
        case .notesFolder: return bind(settings, \.notesFolder, accept: folder)
        case .notesCommands: return launcher.commandsBinding(for: key, owner: .notes)
        case .dictationHoldShortcut:
            return shortcuts.binding(for: key, action: .dictationHold, name: String(localized: "Push to talk"))
        case .dictationToggleShortcut:
            return shortcuts.binding(
                for: key, action: .dictationToggle, name: String(localized: "Hands-free"))
        case .dictationToggleAlternateShortcut:
            return shortcuts.binding(
                for: key, action: .dictationToggleAlternate, name: String(localized: "Hands-free"))
        case .dictationPlaysSounds: return bind(settings, \.dictationPlaysSounds)
        case .dictationIndicatorStyle: return bind(settings, \.dictationIndicatorStyle)
        case .dictationHideIndicatorText: return bind(settings, \.dictationHideIndicatorText)
        case .dictationIndicatorPositions:
            return SettingsFileBinding(key, read: {
                SettingsFileJSON(jsonObject: settings.dictationIndicatorPositions)
            }, write: { json in
                guard let members = json.members, members.count <= 32 else { return [.invalidValue(key)] }
                var positions: [String: [Double]] = [:]
                for member in members {
                    guard !member.key.isEmpty, let items = member.value.items, items.count == 2,
                        let x = items[0].number, let y = items[1].number,
                        (0...1).contains(x), (0...1).contains(y), positions[member.key] == nil
                    else { return [.invalidValue(key)] }
                    positions[member.key] = [x, y]
                }
                if settings.dictationIndicatorPositions != positions { settings.dictationIndicatorPositions = positions }
                return []
            })
        case .dictationLivePreview: return bind(settings, \.dictationLivePreview)
        case .dictationTwoLinePreview: return bind(settings, \.dictationTwoLinePreview)
        case .dictationAnimateTranscript: return bind(settings, \.dictationAnimateTranscript)
        case .dictationIdleIndicator: return bind(settings, \.dictationIdleIndicator)
        case .dictationModel: return bind(settings, \.dictationModel)
        case .dictationUsesApple: return bind(settings, \.dictationUsesApple)
        case .dictationHexStyle: return bind(settings, \.dictationHexStyle)
        case .dictationCleanupEngine:
            return bind(settings, \.dictationCleanupEngine) {
                $0 == "appleIntelligence" || DictationCleanupModel.Variant(rawValue: $0) != nil ? $0 : nil
            }
        case .dictationSmartCleanup: return bind(settings, \.dictationSmartCleanup)
        case .dictationAdvancedCleanup: return bind(settings, \.dictationAdvancedCleanup)
        case .dictationAutoTransform: return bind(settings, \.dictationAutoTransform)
        case .dictationTransformID: return bind(settings, \.dictationTransformID)
        case .dictationAppOverrides:
            return SettingsFileBinding(key, read: {
                SettingsFileJSON(jsonObject: settings.dictationAppOverrides)
            }, write: { json in
                guard let members = json.members, members.count <= 200 else { return [.invalidValue(key)] }
                var overrides: [String: [String: String]] = [:]
                for member in members {
                    guard !member.key.isEmpty, overrides[member.key] == nil, let fields = member.value.members
                    else { return [.invalidValue(key)] }
                    var stored: [String: String] = [:]
                    for field in fields {
                        guard let value = field.value.string else { return [.invalidValue(key)] }
                        stored[field.key] = value
                    }
                    guard DictationAppOverride.isValid(stored) else { return [.invalidValue(key)] }
                    overrides[member.key] = stored
                }
                if settings.dictationAppOverrides != overrides { settings.dictationAppOverrides = overrides }
                return []
            })
        case .dictationRemovesFillerWords: return bind(settings, \.dictationRemovesFillerWords)
        case .dictationMicrophone: return bind(settings, \.dictationMicrophone)
        case .dictationAdaptsCapitalization: return bind(settings, \.dictationAdaptsCapitalization)
        case .dictationParagraphs: return bind(settings, \.dictationParagraphs)
        case .dictationFormatsByApp: return bind(settings, \.dictationFormatsByApp)
        case .dictationAppFormats: return bind(settings, \.dictationAppFormats)
        case .dictationDetectsWebApps: return bind(settings, \.dictationDetectsWebApps)
        case .dictationDetectsTerminalAgents: return bind(settings, \.dictationDetectsTerminalAgents)
        case .dictationHistoryRetention: return bind(settings, \.dictationHistoryRetention)
        case .dictationIdleRelease: return bind(settings, \.dictationIdleRelease)
        case .dictationLanguage:
            return bind(settings, \.dictationLanguage) { language in
                guard let language else { return .some(nil) }
                return DictationLanguage(rawValue: language) == nil ? nil : .some(language)
            }
        case .dictationCommands: return launcher.commandsBinding(for: key, owner: .dictation)
        case .snippetsShowInLauncher: return bind(settings, \.snippetsShowInLauncher)
        case .snippetsFolder: return bind(settings, \.snippetsFolder, accept: folder)
        case .snippetsCommands: return launcher.commandsBinding(for: key, owner: .snippets)
        case .navigationEnabled: return bind(settings, \.navigationEnabled)
        case .menuSearchShowsAppleMenu: return bind(settings, \.menuSearchShowsAppleMenu)
        case .menuSearchDisabledApps: return bind(settings, \.menuSearchDisabledApps)
        case .navigationCommands: return launcher.commandsBinding(for: key, owner: .navigation)
        case .windowManagementEnabled: return bind(settings, \.windowManagementEnabled)
        case .windowManagementShowInLauncher:
            return bind(settings, \.windowManagementShowInLauncher)
        case .windowGap:
            return bind(settings, \.windowGap) {
                WindowPlacementEngine.gapRange.contains($0) ? $0 : nil
            }
        case .windowCycle: return bind(settings, \.windowCycle)
        case .windowWrapsDisplays: return bind(settings, \.windowWrapsDisplays)
        case .windowKeepsProportions: return bind(settings, \.windowKeepsProportions)
        case .windowLayoutsShowInLauncher: return bind(settings, \.windowLayoutsShowInLauncher)
        case .windowRoomsShowInLauncher: return bind(settings, \.windowRoomsShowInLauncher)
        case .windowShortcuts: return windowManagement.commandShortcutsBinding(for: key)
        case .windowAliases: return windowManagement.commandAliasesBinding(for: key)
        case .customWindowSizes: return windowManagement.customSizesBinding(for: key)
        case .windowLayouts: return windowManagement.layoutsBinding(for: key)
        case .windowRooms: return windowManagement.roomsBinding(for: key)
        case .windowManagementCommands:
            return launcher.commandsBinding(for: key, owner: .windowManagement)
        case .clipboardEnabled: return bind(settings, \.clipboardEnabled)
        case .clipboardRetention: return bind(settings, \.clipboardRetention)
        case .clipboardDefaultAction: return bind(settings, \.clipboardDefaultAction)
        case .clipboardDisabledApps: return bind(settings, \.clipboardDisabledApps)
        case .clipboardCommands: return launcher.commandsBinding(for: key, owner: .clipboard)
        case .emojiSkinTone: return bind(settings, \.emojiSkinTone)
        case .emojiGridColumns: return bind(settings, \.emojiGridColumns)
        case .emojiCommands: return launcher.commandsBinding(for: key, owner: .emoji)
        case .calendarShowInLauncher: return bind(settings, \.calendarShowInLauncher)
        case .weatherDefaultCity:
            return bind(settings, \.weatherDefaultCity) { city in
                let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty || (2...160).contains(trimmed.count) ? trimmed : nil
            }
        case .calendarLauncherLimit: return bind(settings, \.calendarLauncherLimit)
        case .calendarSpan: return bind(settings, \.calendarSpan)
        case .joinWindowMinutes: return bind(settings, \.joinWindowMinutes)
        case .autoJoinConfirms: return bind(settings, \.autoJoinConfirms)
        case .autoJoinNamedProvidersOnly: return bind(settings, \.autoJoinNamedProvidersOnly)
        case .meetingBrowser: return bind(settings, \.meetingBrowserBundleID)
        case .calendarMenuBarDisplay: return bind(settings, \.calendarMenuBarDisplay)
        case .menuBarEvents: return bind(settings, \.menuBarEvents)
        case .menuBarLinkedEventsOnly: return bind(settings, \.menuBarLinkedEventsOnly)
        case .calendarMenuBarHidesWhenEmpty: return bind(settings, \.calendarMenuBarHidesWhenEmpty)
        case .hideCurrentEvent: return bind(settings, \.hideCurrentEvent)
        case .calendarCommands: return launcher.commandsBinding(for: key, owner: .calendar)
        case .extensionsShowInLauncher: return bind(settings, \.extensionsShowInLauncher)
        }
    }

    /// A folder is absolute or under `~/`; null puts it back in Application Support.
    private static func folder(_ path: String?) -> String?? {
        guard let path else { return .some(nil) }
        return AppPaths.isFolderPath(path) ? path : nil
    }
}

extension PopToRootTimeout: SettingsFileRawValue {}
extension EscapeKeyBehavior: SettingsFileRawValue {}
extension CommandID: SettingsFileRawValue {}
extension AppAppearance: SettingsFileRawValue {}
extension AppLanguage: SettingsFileRawValue {}
extension InterfaceSize: SettingsFileRawValue {}
extension AppTypography: SettingsFileRawValue {}
extension HyperKeyPhysicalKey: SettingsFileRawValue {}
extension HyperKeyQuickPress: SettingsFileRawValue {}
extension CalcNumberStyle: SettingsFileRawValue {}
extension SearchSensitivity: SettingsFileRawValue {}
extension WindowCycle: SettingsFileRawValue {}
extension ClipboardDefaultAction: SettingsFileRawValue {}
extension EmojiSkinTone: SettingsFileRawValue {}
extension EmojiGridColumns: SettingsFileRawValue {}
extension HexCleanupStyle: SettingsFileRawValue {}
extension DictationModel: SettingsFileRawValue {}
extension DictationIndicatorStyle: SettingsFileRawValue {}
extension DictationParagraphs: SettingsFileRawValue {}
extension DictationIdleRelease: SettingsFileRawValue {}

/// Written in full so the file lists every app kind; reading accepts any subset.
extension DictationAppFormats: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let members = settingsJSON.members else { return nil }
        var formats = DictationAppFormats()
        for member in members {
            guard let kind = DictationAppKind(rawValue: member.key),
                  let format = member.value.string.flatMap(DictationFormat.init(rawValue:))
            else { return nil }
            formats[kind] = format
        }
        self = formats
    }

    var settingsJSON: SettingsFileJSON {
        .object(DictationAppKind.allCases.map { .init(key: $0.rawValue, value: .string(self[$0].rawValue)) })
    }
}
extension JoinWindow: SettingsFileRawValue {}

extension ClipboardRetention: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .sixMonths: 180
        case .year: 365
        case .forever: "forever"
        }
    }
}

extension AIRetention: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .forever: "forever"
        }
    }
}

extension AIOpensTo: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .recent: "recent"
        case .newConversation: "newConversation"
        }
    }
}

extension AINewChatAfter: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .twoMinutes: 2
        case .fiveMinutes: 5
        case .tenMinutes: 10
        case .thirtyMinutes: 30
        case .never: "never"
        }
    }
}

extension AIToolRounds: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .ten: 10
        case .twentyFive: 25
        case .fifty: 50
        case .hundred: 100
        case .unlimited: "unlimited"
        }
    }
}

extension CalendarLauncherLimit: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .one: 1
        case .three: 3
        case .five: 5
        case .all: "all"
        }
    }
}

extension MeetingSpan: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .today: "today"
        case .todayAndTomorrow: "todayAndTomorrow"
        case .nextSevenDays: "nextSevenDays"
        }
    }
}

extension CalendarMenuBarDisplay: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .disabled: "disabled"
        case .meetingIcon: "meetingIcon"
        case .meetingTitle: "meetingTitle"
        }
    }
}

extension MenuBarEvents: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .today: "today"
        case .two: 2
        case .five: 5
        case .ten: 10
        case .thirty: 30
        }
    }
}

extension HideCurrentEvent: SettingsFileToken {
    var settingsToken: SettingsFileJSON {
        switch self {
        case .dontHide: "never"
        case .automatically: 0
        case .afterFive: 5
        case .afterTen: 10
        case .afterThirty: 30
        }
    }
}
