enum SettingsTab: CaseIterable, Identifiable {
    case general, applications, systemSettings, systemActions, commands, quicklinks, appleShortcuts,
        fallbacks, clipboard, snippets, fileSearch, windowManagement, navigation, notes, calendar, emoji,
        dictation, ai, quickActions, extensions, permissions, backup, about
    case weather, networkMonitor
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    init?(slug: String) {
        guard let tab = Self.allCases.first(where: { $0.slug == slug }) else { return nil }
        self = tab
    }

    /// `tinycast://settings/<slug>`; spelled out, so renaming a case never breaks a saved link.
    var slug: String {
        switch self {
        case .general: "general"
        case .applications: "applications"
        case .systemSettings: "system-settings"
        case .systemActions: "system-actions"
        case .commands: "commands"
        case .quicklinks: "quicklinks"
        case .appleShortcuts: "apple-shortcuts"
        case .fallbacks: "fallbacks"
        case .clipboard: "clipboard"
        case .snippets: "snippets"
        case .fileSearch: "file-search"
        case .windowManagement: "window-management"
        case .navigation: "navigation"
        case .notes: "notes"
        case .calendar: "calendar"
        case .weather: "weather"
        case .networkMonitor: "network-monitor"
        case .emoji: "emoji"
        case .dictation: "dictation"
        case .ai: "ai"
        case .quickActions: "quick-actions"
        case .extensions: "extensions"
        case .permissions: "permissions"
        case .backup: "backup"
        case .about: "about"
        }
    }

    var iconAsset: String {
        switch self {
        case .general: "FeatureGeneral"
        case .applications: "FeatureApplications"
        case .systemSettings: "FeatureSystemSettings"
        case .systemActions: "FeatureSystemActions"
        case .commands: "FeatureCommands"
        case .quicklinks: "FeatureQuicklinks"
        case .appleShortcuts: "FeatureAppleShortcuts"
        case .fallbacks: "FeatureFallbacks"
        case .clipboard: "FeatureClipboard"
        case .snippets: "FeatureSnippets"
        case .fileSearch: "FeatureFileSearch"
        case .windowManagement: "FeatureWindowManagement"
        case .navigation: "FeatureNavigation"
        case .notes: "FeatureNotes"
        case .calendar: "FeatureCalendar"
        case .weather: "FeatureWeather"
        case .networkMonitor: "FeatureNetworkMonitor"
        case .emoji: "FeatureEmojiSymbols"
        case .dictation: "FeatureDictation"
        case .ai: "FeatureAI"
        case .quickActions: "FeatureQuickActions"
        case .extensions: "FeatureExtensions"
        case .permissions: "FeaturePermissions"
        case .backup: "FeatureBackup"
        case .about: "FeatureAbout"
        }
    }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .applications: return String(localized: "Applications")
        case .systemSettings: return String(localized: "System Settings")
        case .systemActions: return String(localized: "System Actions")
        case .commands: return String(localized: "Commands")
        case .quicklinks: return String(localized: "Quicklinks")
        case .appleShortcuts: return String(localized: "Apple Shortcuts")
        case .fallbacks: return String(localized: "Fallbacks")
        case .ai: return String(localized: "AI")
        case .quickActions: return String(localized: "Quick Actions")
        case .dictation: return String(localized: "Dictation")
        case .fileSearch: return String(localized: "File Search")
        case .notes: return String(localized: "Notes")
        case .snippets: return String(localized: "Snippets")
        case .navigation: return String(localized: "Navigation")
        case .windowManagement: return String(localized: "Window Management")
        case .clipboard: return String(localized: "Clipboard")
        case .emoji: return String(localized: "Emoji & Symbols")
        case .calendar: return String(localized: "Calendar")
        case .weather: return String(localized: "Weather")
        case .networkMonitor: return String(localized: "Network Monitor")
        case .extensions: return String(localized: "Extensions")
        case .permissions: return String(localized: "Permissions")
        case .backup: return String(localized: "Backup")
        case .about: return String(localized: "About")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .applications: return "square.grid.2x2"
        case .systemSettings: return "gearshape"
        case .systemActions: return "bolt"
        case .commands: return "terminal"
        case .quicklinks: return "link"
        case .appleShortcuts: return "square.2.layers.3d"
        case .fallbacks: return "arrow.turn.down.right"
        case .ai: return "sparkles"
        case .quickActions: return "wand.and.sparkles"
        case .dictation: return "waveform"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .notes: return "text.page"
        case .snippets: return "curlybraces"
        case .navigation: return "arrow.left.arrow.right"
        case .windowManagement: return "macwindow"
        case .clipboard: return "doc.on.clipboard"
        case .emoji: return "face.smiling"
        case .calendar: return "calendar"
        case .weather: return "cloud.sun"
        case .networkMonitor: return "network"
        case .extensions: return "puzzlepiece.extension"
        case .permissions: return "lock.shield"
        case .backup: return "arrow.up.arrow.down.circle"
        case .about: return "info.circle"
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case appSettings, searchLaunch, everydayTools, automationAI, macControls
    var id: Self { self }

    var title: String {
        switch self {
        case .appSettings: String(localized: "App Settings")
        case .searchLaunch: String(localized: "Search & Launch")
        case .everydayTools: String(localized: "Everyday Tools")
        case .automationAI: String(localized: "Automation & AI")
        case .macControls: String(localized: "Mac Controls")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .appSettings: [.general, .permissions, .backup, .about]
        case .searchLaunch: [.applications, .fileSearch, .quicklinks, .fallbacks]
        case .everydayTools:
            [.clipboard, .snippets, .notes, .calendar, .weather, .networkMonitor, .emoji, .dictation]
        case .automationAI: [.commands, .appleShortcuts, .quickActions, .ai, .extensions]
        case .macControls: [.windowManagement, .navigation, .systemSettings, .systemActions]
        }
    }
}

/// By slug, the spelling saved links use, so a renamed case still decodes.
extension SettingsTab: Codable {
    init(from decoder: any Decoder) throws {
        let slug = try decoder.singleValueContainer().decode(String.self)
        guard let tab = Self(slug: slug) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown tab \(slug)"))
        }
        self = tab
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(slug)
    }
}
