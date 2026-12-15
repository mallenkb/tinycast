import SwiftUI

/// The apps the Text cleanup preview can paste into, one per app kind.
enum DictationPreviewApp: String, CaseIterable, Identifiable {
    case slack, messages, mail, claude, xcode, notes

    var id: Self { self }

    var kind: DictationAppKind {
        switch self {
        case .slack: .work
        case .messages: .personal
        case .mail: .email
        case .claude: .prompt
        case .xcode: .code
        case .notes: .document
        }
    }

    var name: String {
        switch self {
        case .slack: "Slack"
        case .messages: "Messages"
        case .mail: "Mail"
        case .claude: "Claude"
        case .xcode: "Xcode"
        case .notes: "Notes"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .slack: "com.tinyspeck.slackmacgap"
        case .messages: "com.apple.MobileSMS"
        case .mail: "com.apple.mail"
        case .claude: "com.anthropic.claudefordesktop"
        case .xcode: "com.apple.dt.Xcode"
        case .notes: "com.apple.Notes"
        }
    }
}

private struct DictationPreviewAppIcon: View {
    let app: DictationPreviewApp
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).renderingMode(.original).resizable()
            } else {
                switch app {
                case .slack: Image("DictationSlack").resizable()
                case .xcode: Image("DictationXcode").resizable()
                case .claude:
                    Image("DictationClaude").resizable()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Spacing.xs))
                        .padding(Theme.Spacing.xxs)
                case .messages, .mail, .notes: Color.clear
                }
            }
        }
        .frame(width: Theme.Size.settingsRowIcon, height: Theme.Size.settingsRowIcon)
        .accessibilityHidden(true)
        .task(id: IconRequest(app.bundleIdentifier)) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) else {
                return
            }
            let icon = await IconCache.loadAsync(forFile: url.path)
            guard !Task.isCancelled else { return }
            image = icon
        }
    }
}

extension HexCleanupStyle {
    var title: LocalizedStringKey {
        switch self {
        case .polished: "Polished"
        case .casual: "Casual"
        case .verbatim: "As spoken"
        }
    }
}

struct DictationCleanupLevelPicker: View {
    @Binding var mode: DictationCleanupMode

    var body: some View {
        Picker(selection: $mode) {
            ForEach(DictationCleanupMode.allCases, id: \.self) { level in
                Text(Self.title(level)).tag(level)
            }
        } label: {
            SettingsSectionHeader(.dictationCleanup).fontWeight(.semibold)
        }
    }

    static func title(_ level: DictationCleanupMode) -> LocalizedStringKey {
        switch level {
        case .off: "Off"
        case .basic: "Basic"
        case .advanced: "Advanced"
        case .smart: "Smart"
        }
    }
}

struct DictationCleanupStage: View {
    @Binding var app: DictationPreviewApp
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp
    @Environment(DictationWritingCoordinator.self) private var writing
    @State private var example = Example.meeting
    @State private var custom = ""
    @State private var showsEdits = false
    @State private var preview: (input: Input, result: Result<String, Error>)?

    enum Example: CaseIterable {
        case meeting, update, requirements, contact, booking, currency, date, time, paragraphs, custom

        var title: LocalizedStringKey {
            switch self {
            case .meeting: "Meeting"
            case .update: "Team update"
            case .requirements: "Requirements"
            case .contact: "Contact details"
            case .booking: "Correction"
            case .currency: "Currency"
            case .date: "Date"
            case .time: "Time"
            case .paragraphs: "Paragraphs"
            case .custom: "Your own…"
            }
        }

        var transcript: String {
            switch self {
            case .meeting: "um let’s meet Friday sorry Monday at five pm"
            case .update:
                "Um, hey team, quick update. The launch moved to Friday, no, Monday the fourteenth. So a few "
                    + "things before then, we need to fix the login bug, update the docs, and get sign off from "
                    + "legal. Moving on to the budget, we spent about forty five hundred dollars. Let me know if "
                    + "that works."
            case .requirements:
                "Okay so build a settings page for dictation. The requirements are: show the current model at "
                    + "the top, let me pick by language, accuracy or size, and keep removed models out of the list."
            case .contact:
                "Um, you can reach Ana at ana dot ruiz at acme dot com, or call five five five, one two three, "
                    + "four five six seven. The docs are at tinycast dot app slash docs."
            case .booking:
                String(localized: "For Friday, no sorry, Monday, book the room, invite the team, and send the agenda.")
            case .currency:
                "The total is forty-five dollars and ninety-nine cents."
            case .date:
                "Set the deadline for the twenty-fourth of June, twenty twenty-seven."
            case .time:
                "Let's meet at nine thirty in the morning."
            case .paragraphs:
                "The room is booked. New paragraph. Please send the agenda before we meet."
            case .custom: ""
            }
        }
    }

    private struct Input: Equatable {
        let transcript: String
        let mode: DictationCleanupMode
        let engine: String?
        let style: HexCleanupStyle?
        let kind: DictationAppKind
        let format: DictationFormat
        let paragraphs: DictationParagraphs
        let ready: Bool
    }

    private var transcript: String { example == .custom ? custom : example.transcript }

    var body: some View {
        let format = settings.dictationFormatsByApp ? settings.dictationAppFormats[app.kind] : .full
        let smart = settings.dictationCleanupMode == .smart
        let input = Input(
            transcript: transcript, mode: settings.dictationCleanupMode,
            engine: smart ? settings.dictationCleanupEngine : nil,
            style: smart && writing.selectedLocalModel == .hexV31 ? settings.dictationHexStyle : nil,
            kind: app.kind, format: format,
            paragraphs: settings.dictationParagraphs,
            ready: !smart || writing.selectedLocalModel.map { mainApp.status.cleanup.isInstalled($0) } ?? true)
        let result = preview?.input == input ? preview?.result : nil
        let output = try? result?.get()
        let hasInput = !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let edits = showsEdits ? output.map { DictationEditHighlights($0, said: transcript) } : nil
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(DictationPreviewApp.allCases) { candidate in
                    appTab(candidate)
                }
            }
            Divider()
                .padding(.horizontal, -(Theme.Spacing.lg + Theme.Spacing.dictationRowHorizontal))
            HStack {
                Menu {
                    Picker("Examples", selection: $example) {
                        ForEach(Example.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label { Text(example.title) } icon: { Image(systemName: "waveform") }
                        .labelStyle(.titleAndIcon)
                }
                .fixedSize()
                .accessibilityLabel("Examples")
                .accessibilityValue(Text(example.title))
                Spacer()
                Toggle("Show edits", isOn: $showsEdits)
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .settingsEnabled(hasInput)
            }
            Divider()
            HStack(alignment: .top, spacing: Theme.Spacing.dictationComparisonGap) {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    Label("You said", systemImage: "mic")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    if example == .custom {
                        TextField(
                            "You said", text: $custom,
                            prompt: Text("Type or paste what you'd say"), axis: .vertical
                        )
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...)
                    } else {
                        Text(edits?.said ?? AttributedString(transcript))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                if hasInput {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        Label {
                            Text("Final text").foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                        }
                        .font(.subheadline.weight(.medium))
                        finalText(result: result, edits: edits)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
            .overlay {
                if hasInput {
                    Rectangle().fill(Theme.Colors.cardStroke).frame(width: 1).accessibilityHidden(true)
                }
            }
            .labelStyle(.titleAndIcon)
            .font(Theme.Typography.dictationComparison)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Theme.Spacing.sm)
        }
        .padding(.horizontal, Theme.Spacing.dictationRowHorizontal)
        .padding(.bottom, Theme.Spacing.md)
        .task(id: input) { await update(input) }
    }

    private func appTab(_ candidate: DictationPreviewApp) -> some View {
        let selected = candidate == app
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menu)
        return Button {
            app = candidate
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                DictationPreviewAppIcon(app: candidate)
                Text(verbatim: candidate.name)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xs)
            .frame(maxWidth: .infinity)
            .background(selected ? Theme.Colors.controlSurface : Color.clear, in: shape)
            .foregroundStyle(selected ? .primary : .secondary)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func finalText(result: Result<String, Error>?, edits: DictationEditHighlights?) -> some View {
        switch result {
        case .success(let value):
            Text(edits?.pasted ?? AttributedString(value))
                .fontWeight(.medium)
                .textSelection(.enabled)
        case .failure(let error):
            Text(error.localizedDescription).foregroundStyle(.red)
        case nil:
            ProgressView().controlSize(.small)
        }
    }

    private func update(_ input: Input) async {
        guard !input.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            preview = (input, .success(""))
            return
        }
        do {
            if input.engine != nil { try await Task.sleep(for: .milliseconds(350)) }
            try Task.checkCancellation()
            let output = try await mainApp.dictation(.preview(input.transcript, input.kind, input.format))
            try Task.checkCancellation()
            preview = (input, .success(output))
        } catch {
            guard !Task.isCancelled else { return }
            preview = (input, .failure(error))
        }
    }
}

/// Marks the words cleanup dropped from what you said and the words it added to what gets pasted.
struct DictationEditHighlights {
    let said: AttributedString
    let pasted: AttributedString

    init(_ pasted: String, said: String) {
        let saidWords = said.matches(of: /\S+/).map(\.range)
        let pastedWords = pasted.matches(of: /\S+/).map(\.range)
        let saidKeys = saidWords.map { Self.key(said[$0]) }
        let pastedKeys = pastedWords.map { Self.key(pasted[$0]) }
        let (keptSaid, keptPasted) = Self.common(saidKeys, pastedKeys)
        self.said = Self.marked(said, words: saidWords, kept: keptSaid) { run in
            run.strikethroughStyle = .single
            run.foregroundColor = Theme.Colors.dictationEditRemoved
        }
        self.pasted = Self.marked(pasted, words: pastedWords, kept: keptPasted) { run in
            run.backgroundColor = Theme.Colors.dictationEditAdded
        }
    }

    private static func key(_ word: Substring) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber || "$@/".contains($0) }
    }

    private static func common(_ lhs: [String], _ rhs: [String]) -> (Set<Int>, Set<Int>) {
        guard !lhs.isEmpty, !rhs.isEmpty, lhs.count * rhs.count <= 250_000 else { return ([], []) }
        let columns = rhs.count + 1
        var lengths = [Int32](repeating: 0, count: (lhs.count + 1) * columns)
        for i in stride(from: lhs.count - 1, through: 0, by: -1) {
            for j in stride(from: rhs.count - 1, through: 0, by: -1) {
                lengths[i * columns + j] = lhs[i] == rhs[j] && !lhs[i].isEmpty
                    ? lengths[(i + 1) * columns + j + 1] + 1
                    : max(lengths[(i + 1) * columns + j], lengths[i * columns + j + 1])
            }
        }
        var left: Set<Int> = []
        var right: Set<Int> = []
        var i = 0
        var j = 0
        while i < lhs.count, j < rhs.count {
            if lhs[i] == rhs[j] && !lhs[i].isEmpty {
                left.insert(i)
                right.insert(j)
                i += 1
                j += 1
            } else if lengths[(i + 1) * columns + j] >= lengths[i * columns + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return (left, right)
    }

    private static func marked(
        _ text: String, words: [Range<String.Index>], kept: Set<Int>, style: (inout AttributeContainer) -> Void
    ) -> AttributedString {
        var result = AttributedString(text)
        var container = AttributeContainer()
        style(&container)
        for (index, range) in words.enumerated() where !kept.contains(index) {
            guard let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result)
            else { continue }
            result[lower..<upper].mergeAttributes(container)
        }
        return result
    }
}

extension DictationAppKind {
    var settingsTitle: String {
        switch self {
        case .personal: String(localized: "Personal chat")
        case .work: String(localized: "Work chat")
        case .email: String(localized: "Email")
        case .prompt: String(localized: "AI prompt")
        case .code: String(localized: "Code editor")
        case .document: String(localized: "Everything else")
        }
    }

    var settingsFormatHeader: String {
        switch self {
        case .personal: String(localized: "Format for texts")
        case .work: String(localized: "Format for work chats")
        case .email: String(localized: "Format for email")
        case .prompt: String(localized: "Format for AI tools")
        case .code: String(localized: "Format for code editors")
        case .document: String(localized: "Format for other apps")
        }
    }

    var settingsApps: String {
        switch self {
        case .personal: String(localized: "Messages, WhatsApp, Signal and Telegram")
        case .work: String(localized: "Slack, Teams and Discord")
        case .email: String(localized: "Mail, Outlook, Spark and Superhuman")
        case .prompt: String(localized: "Claude, ChatGPT, Codex, Cursor and Windsurf")
        case .code: String(localized: "Xcode, VS Code, Zed and terminals")
        case .document: String(localized: "Notes, Pages, browsers and other apps")
        }
    }

    func settingsEffect(of format: DictationFormat) -> String {
        switch (format, self) {
        case (.full, .email): String(localized: "Greeting on its own line, then paragraphs and lists.")
        case (.full, .prompt): String(localized: "Markdown lists, numbered when order matters.")
        case (.full, _): String(localized: "Paragraphs and lists.")
        case (.compact, _): String(localized: "One block, with list items on their own lines.")
        case (.plain, _): String(localized: "Basic cleanup only.")
        }
    }
}

extension DictationFormat {
    var settingsTitle: String {
        switch self {
        case .full: String(localized: "Full")
        case .compact: String(localized: "Compact")
        case .plain: String(localized: "Plain")
        }
    }
}
