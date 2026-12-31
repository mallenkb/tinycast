import AppKit
import SwiftUI

@main
@MainActor
struct DictationFieldTest {
    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        testPreviewWordEdits()
        await testPreparedCleanup()
        try await testDelivery()
        try await testCorrectionLearning()
        try testCorrectionStore()
        try testCorrectionWriteFailure()
        try await testShortcutOwnership()
        try await testShortcutFollowsFocusDuringProcessing()
        try await testScopedCancellation()
        try await testChatSwitch()
        try await testWindowClose()
        try await testQueuedCancellation(closing: false)
        try await testQueuedCancellation(closing: true)
        try await testDeliveryFailure()
        try await testSoundsOff()
        try await testSounds()
        try await testCancelSilently()
        try await testCancelDuringStartCue()
        try await testBluetoothStartCue()
        testCountdown()
        try await testShortTapIsSilent()
        try await testNoSpeech()
        try await testBusyDuringTranscription()
        try await testAppSwitchCopies()
        try await testRetryAfterCancel()
        print("ALL PASSED")
    }

    private static func testPreviewWordEdits() {
        typealias Sequence = DictationPreviewSequence
        func edits(_ old: String, _ new: String) -> [Sequence.WordEdit] {
            Sequence.wordEdits(from: Sequence.words(in: old), to: Sequence.words(in: new))
        }
        expect(edits("Send the", "Send the invoice") == [.kept(0), .kept(1), .inserted],
               "Appending a word preserves earlier fades")
        expect(edits("to Ann today", "to Ana today") == [.kept(0), .replaced(1), .kept(2)],
               "A correction changes a single word even when the suffix stays the same")
        expect(edits("open the", "Open the") == [.kept(0), .kept(1)], "A capital letter alone is not a correction")
        expect(edits("a b c", "b c d") == [.followsDeletion(1), .kept(2), .inserted],
               "A rolling window retains the words that are still visible")
        expect(edits("email Ana now scratch that email Ben now", "email Ben now")
                == [.kept(0), .followsDeletion(6), .kept(7)],
               "A completed take-back marks the replacement already heard in the live preview")
        expect(Sequence.words(in: "Hello 👋 世界。").joined() == "Hello👋世界。",
               "Word boundaries keep symbols and punctuation alongside unspaced text")
    }

    private static func testPreparedCleanup() async {
        let line = "Send it on Friday, no sorry, Monday."
        let blocks = DictationPreviewSequence.cleanupBlocks(in: line + "\nDraft the update. I will")
        let revised = DictationPreviewSequence.cleanupBlocks(in: line + "\nDraft the update. We can")
        expect(blocks.map(\.text) == [line, "Draft the update."] && blocks == revised,
            "Completed blocks keep their identity while recognition revises the unfinished tail")
        guard let first = blocks.first else { return }
        expect(first.isLine && blocks.last?.isLine == false, "Only a real line break closes a line for cleanup")
        let prepared = await DictationLocalCleanup.prepare(first, mode: .advanced)
        let fixed = ContinuousClock.now
        let matching = await DictationLocalCleanup.clean(
            line + "\nDraft the update.", mode: .advanced, isEnglish: true, prepared: [prepared], now: { fixed })
        expect(matching == "Send it on Monday.\nDraft the update.", "An exact completed line can reuse cleanup")

        let merged = line + " Do not send a copy."
        let contextual = await DictationLocalCleanup.clean(
            merged, mode: .advanced, isEnglish: true, prepared: [prepared], now: { fixed })
        expect(contextual == merged, "Later same-line negation changes whether a weekday correction is safe")

        let changed = "Send it on Thursday, no sorry, Tuesday.\nDraft the update."
        let corrected = await DictationLocalCleanup.clean(
            changed, mode: .advanced, isEnglish: true, prepared: [prepared], now: { fixed })
        expect(corrected == "Send it on Tuesday.\nDraft the update.", "A revised source line is cleaned again")

        let quoted = line + "\nSay \"keep these words\"."
        let literal = await DictationLocalCleanup.clean(
            quoted, mode: .advanced, isEnglish: true, prepared: [prepared], now: { fixed })
        expect(literal == quoted, "Quotation in the final transcript bypasses prepared cleanup")
        let untranslated = await DictationLocalCleanup.clean(
            line, mode: .advanced, isEnglish: false, prepared: [prepared], now: { fixed })
        expect(untranslated == line, "The final language decision bypasses prepared English cleanup")
    }

    private static func testDelivery() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        try await fixture.start(into: editor)
        fixture.coordinator.releasedHold()
        fixture.coordinator.cancelHold()
        expect(fixture.capture.isRecording, "A hold gesture cannot stop the field mic")
        fixture.coordinator.toggle(into: editor)
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Spoken words")
        try await wait { fixture.coordinator.field == nil }
        expect(editor.string == "Spoken words", "The field mic inserts its transcript")
        expect(Paster.copies.isEmpty, "A field mic leaves the clipboard alone")
        expect(fixture.transcripts == ["Spoken words"], "A field mic saves its transcript once")
        expect(fixture.pasteAppIDs == [NSRunningApplication.current.processIdentifier], "History records the editor's app")
    }

    private static func testCorrectionLearning() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        let window = CorrectionWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 120),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = editor
        expect(window.makeFirstResponder(editor), "Correction learning reads the focused editor")
        defer {
            fixture.coordinator.stopCorrectionLearning()
            window.close()
            try? FileManager.default.removeItem(at: fixture.correctionFileURL)
        }

        func dictate(_ transcript: String) async throws {
            let count = fixture.transcripts.count
            try await fixture.start(into: editor)
            fixture.coordinator.accept()
            try await wait { fixture.models.pending != nil }
            fixture.models.finish(transcript)
            try await wait { fixture.transcripts.count == count + 1 }
        }

        try await dictate("Ask Haptel and Kathrine.")
        expect(editor.string == "Ask Haptel and Kathrine.", "The first transcript arrives without prior corrections")
        editor.string = "Ask Hubtel and Kathrine."
        editor.string = "Ask Hubtel and Katherine."
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))

        try await dictate("Haptel and Kathrine again.")
        expect(editor.string == "Ask Hubtel and Katherine. Hubtel and Katherine again.",
            "The next dictation applies both edits even when it starts before they settle")
        expect(fixture.transcripts.last == "Hubtel and Katherine again.", "History records the corrected transcript")
        expect(fixture.originalTranscripts.last == .some("Haptel and Kathrine again."),
            "History retains the raw transcript when the dictionary changes it")
        let reloaded = DictationCorrectionStore(fileURL: fixture.correctionFileURL)
        expect(Set(reloaded.entries.map(\.spelling)) == ["Hubtel", "Katherine"], "Both corrections survive a store reload")

        editor.string = "Ask Hubtel and Katherine. Haptel and Katherine again."
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        try await dictate("Haptel and Kathrine returned.")
        expect(fixture.transcripts.last == "Haptel and Katherine returned.",
            "Reverting one applied spelling restores its recognized form and keeps the other correction")

        fixture.settings.dictationAdaptsCapitalization = false
        editor.string = "Ask Huptel."
        editor.setSelectedRange(NSRange(location: 4, length: 6))
        try await dictate("Haptel")
        expect(editor.string == "Ask Haptel.", "Dictation replaces the selected word")
        editor.string = "Ask Huptel."
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        try await dictate("Haptel returned.")
        expect(fixture.transcripts.last == "Haptel returned.", "Restoring a replaced selection does not learn its old text")

        editor.string = "Ask Huptel. Hubtel returned."
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        fixture.coordinator.cancel(in: editor)
        try await dictate("Haptel called.")
        expect(fixture.transcripts.last == "Haptel called.", "Tearing down an editor drops pending learning after a paste")

        editor.string = ""
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        try await dictate("Ask Haptel again.")
        editor.string = "Ask Hubtel again."
        NotificationCenter.default.post(name: NSText.didChangeNotification, object: editor)
        try await wait(timeout: .seconds(5)) {
            fixture.coordinator.corrections.entries.contains { $0.spelling == "Hubtel" }
        }
        editor.string = ""
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        NotificationCenter.default.post(name: NSText.didChangeNotification, object: editor)
        try await wait { !fixture.coordinator.corrections.entries.contains { $0.spelling == "Hubtel" } }
        expect(fixture.coordinator.corrections.entries.contains { $0.spelling == "Katherine" },
            "Undoing the whole insertion rolls back its saved correction and keeps earlier entries")

        expect(fixture.coordinator.addCorrection(DictationCorrection(original: "Haptel", spelling: "Hubtel", isManual: true)),
            "The first manual entry is saved")
        expect(fixture.coordinator.addCorrection(DictationCorrection(original: "Hubtel", spelling: "Other", isManual: true)),
            "The second manual entry is saved")
        var transformInput: String?
        fixture.coordinator.processTranscript = { transcript, _, _, _, _, _ in
            transformInput = transcript
            return transcript
        }
        try await dictate("Haptel called.")
        expect(transformInput == "Haptel called.", "The transform receives the cleaned transcript before dictionary application")
        expect(fixture.transcripts.last == "Hubtel called.", "Dictionary entries apply once without chaining")
    }

    nonisolated private static let knownWords: Set = [
        "about", "again", "and", "ask", "called", "katherine", "returned", "samoa", "samuel",
    ]

    nonisolated private static func isKnownWord(_ word: String) -> Bool { knownWords.contains(word.lowercased()) }

    private static func testCorrectionStore() throws {
        let fileURL = FileManager.default.temporaryDirectory.appending(path: "dictation-corrections-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let store = DictationCorrectionStore(fileURL: fileURL)
        let original = DictationCorrection(original: "Haptel", spelling: "Huptel")
        let revised = DictationCorrection(original: "Haptel", spelling: "Hubtel")
        let detection = DictationCorrection.detect(
            from: "Ask about Samoa.", to: "Ask about Samuel.", recognized: "Ask about Samoa.",
            isKnownWord: isKnownWord)
        guard let candidate = detection.candidates.first, let context = candidate.context else {
            fatalError("A speculative correction should retain its spoken context")
        }
        try store.record(original)

        let firstSession = UUID()
        let firstBaseline = store.entries
        let firstChanges = try store.learn([revised], candidates: [candidate], sessionID: firstSession,
            replacing: [], baseline: firstBaseline)
        expect(firstChanges.map(\.spelling) == ["Hubtel"], "The first observation records only the confident spelling")
        let repeated = try store.learn([revised], candidates: [candidate], sessionID: firstSession,
            replacing: firstChanges, baseline: firstBaseline)
        expect(repeated.map(\.spelling) == ["Hubtel"], "One session cannot confirm its own candidate")

        let secondSession = UUID()
        let secondBaseline = store.entries
        let revert = DictationCorrection(original: "Haptel", spelling: "Haptel")
        let lowercasedCandidate = DictationCorrection(original: "samoa", spelling: "Samuel", context: context)
        let secondChanges = try store.learn([revert], candidates: [lowercasedCandidate], sessionID: secondSession,
            replacing: [], baseline: secondBaseline)
        expect(Set(secondChanges.map(\.spelling)) == ["Haptel", "Samuel"],
            "A second session confirms the candidate and removes the reverted spelling")
        let reloaded = DictationCorrectionStore(fileURL: fileURL)
        expect(DictationCorrection.applying(reloaded.entries, to: "Haptel said to ask about Samoa.")
            == "Haptel said to ask about Samuel.",
            "Both changes take effect together after reload")
        expect(DictationCorrection.applying(reloaded.entries, to: "I live in Samoa.") == "I live in Samoa.",
            "The confirmed candidate leaves unrelated uses of the original word unchanged")

        let unscopedRevision = DictationCorrection(original: "Samoa", spelling: "Samual")
        let revisionSession = UUID()
        let revisionBaseline = store.entries
        let revisionChanges = try store.learn([unscopedRevision], candidates: [], sessionID: revisionSession,
            replacing: [], baseline: revisionBaseline)
        expect(store.entries.first?.context == context, "Revising a contextual spelling retains its scope")
        expect(DictationCorrection.applying(store.entries, to: "Ask about Samoa.") == "Ask about Samual.",
            "The revised spelling applies in its original context")
        expect(DictationCorrection.applying(store.entries, to: "I live in Samoa.") == "I live in Samoa.",
            "A revised contextual spelling still leaves unrelated text alone")
        _ = try store.learn([], candidates: [], sessionID: revisionSession,
            replacing: revisionChanges, baseline: revisionBaseline)

        _ = try store.learn([], candidates: [], sessionID: secondSession,
            replacing: secondChanges, baseline: secondBaseline)
        expect(DictationCorrection.applying(store.entries, to: "Haptel said to ask about Samoa.")
            == "Hubtel said to ask about Samoa.",
            "Undo restores the dictionary before the latest dictation")

        let thirdSession = UUID()
        let thirdBaseline = store.entries
        let thirdChanges = try store.learn([original], candidates: [], sessionID: thirdSession,
            replacing: [], baseline: thirdBaseline)
        expect(thirdChanges.map(\.spelling) == ["Huptel"], "A new dictation can revise a previously undone correction")
        let manual = DictationCorrection(original: "Haptel", spelling: "Manual", isManual: true)
        try store.record(manual)
        _ = try store.learn([], candidates: [], sessionID: thirdSession, replacing: thirdChanges, baseline: thirdBaseline)
        _ = try store.learn([revised], candidates: [], sessionID: UUID(), replacing: [], baseline: store.entries)
        expect(store.entries.count == 1 && store.entries.first?.isManual == true && store.entries.first?.spelling == "Manual",
            "Learning and undo preserve a manual entry for the same word")
    }

    private static func testCorrectionWriteFailure() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dictation-corrections-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let fileURL = folder.appending(path: "corrections.json")
        let store = DictationCorrectionStore(fileURL: fileURL)
        let correction = DictationCorrection(original: "Haptel", spelling: "Hubtel")
        let candidate = DictationCorrection(original: "Samoa", spelling: "Samuel")
        _ = try store.learn([], candidates: [candidate], sessionID: UUID(), replacing: [], baseline: [])
        let secondSession = UUID()
        do {
            _ = try store.learn([correction], candidates: [candidate], sessionID: secondSession, replacing: [], baseline: [])
            fatalError("Writing corrections should fail while the parent directory is missing")
        } catch {
            expect(store.entries.isEmpty, "A failed batch write publishes no partial dictionary changes")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let saved = try store.learn([correction], candidates: [candidate], sessionID: secondSession,
            replacing: [], baseline: [])
        expect(Set(saved.map(\.spelling)) == ["Hubtel", "Samuel"], "A retry preserves the prior candidate observation")
    }

    private static func testShortcutOwnership() async throws {
        let toggle = Fixture()
        toggle.coordinator.pressed(.toggle)
        try await wait { toggle.capture.isRecording }
        toggle.coordinator.pressed(.pushToTalk)
        toggle.coordinator.releasedHold()
        toggle.coordinator.cancelHold()
        expect(toggle.capture.isRecording, "A hold gesture leaves the toggle recording active")
        toggle.coordinator.pressed(.toggle)
        try await wait { toggle.models.pending != nil }
        toggle.coordinator.cancel()
        toggle.models.finish("")
        try await wait { toggle.models.finished }

        let hold = Fixture()
        hold.coordinator.pressed(.pushToTalk)
        try await wait { hold.capture.isRecording }
        hold.coordinator.pressed(.toggle)
        expect(hold.capture.isRecording, "Toggle leaves a held recording active")
        hold.coordinator.releasedHold()
        try await wait { hold.models.pending != nil }
        hold.coordinator.cancel()
        hold.models.finish("")
        try await wait { hold.models.finished }
    }

    private static func testShortcutFollowsFocusDuringProcessing() async throws {
        let fixture = Fixture()
        let original = ComposerTextView()
        let destination = ComposerTextView()
        fixture.focusedTarget = .ownEditor(original)
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.capture.isRecording }
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.models.pending != nil }
        fixture.focusedTarget = .ownEditor(destination)
        fixture.models.finish("Switched inputs")
        try await wait { !fixture.transcripts.isEmpty }
        expect(original.string.isEmpty, "Shortcut dictation leaves the original input untouched")
        expect(destination.string == "Switched inputs", "Shortcut dictation inserts into the newly focused input")
        expect(fixture.messages.isEmpty, "Switching inputs during processing does not report a paste failure")
    }

    private static func testScopedCancellation() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        fixture.coordinator.toggle(into: editor)
        expect(fixture.panel.isVisible && !fixture.capture.isRecording, "The pill opens during microphone setup")
        fixture.coordinator.cancel(in: editor)
        expect(!fixture.panel.isVisible, "Cancelling startup closes the pill immediately")
        try await wait { fixture.capture.stopCount > 0 }
        expect(fixture.coordinator.field == nil, "Cancellation covers a recording still starting")
        expect(!fixture.capture.isRecording, "A canceled start cannot leave recording active")

        try await fixture.start(into: editor)
        fixture.coordinator.cancel(in: ComposerTextView())
        expect(fixture.capture.isRecording, "Another editor cannot cancel this session")
        expect(fixture.coordinator.field != nil, "Unrelated teardown preserves the field owner")
        fixture.coordinator.cancel(in: editor)
        try await wait { !fixture.capture.isRecording }
    }

    private static func testChatSwitch() async throws {
        let fixture = Fixture()
        let state = SurfaceState()
        let first = state.chat
        let second = Draft("Second draft")
        let surface = Surface(state: state, dictation: fixture.coordinator)
        defer { surface.close() }
        try await wait { surface.editor != nil }
        let editor = surface.editor!
        try await fixture.start(into: editor)
        fixture.coordinator.accept()
        try await wait { fixture.models.pending != nil }
        state.chat = second
        try await wait { surface.editor?.string == second.text }
        expect(surface.editor === editor, "Chat switching exercises the same reused editor")
        expect(fixture.coordinator.field == nil, "Rebinding cancels the old chat's transcription")
        fixture.models.finish("Late speech for the first chat")
        try await wait { fixture.models.finished }
        await fixture.queue.drain()
        expect(first.text == "First draft", "Canceled transcription leaves the original draft intact")
        expect(second.text == "Second draft", "Canceled transcription cannot enter the new chat")
        expect(fixture.messages.isEmpty, "Destination cancellation does not report an insertion error")
    }

    private static func testWindowClose() async throws {
        let fixture = Fixture()
        let state = SurfaceState()
        let surface = Surface(state: state, dictation: fixture.coordinator)
        try await wait { surface.editor != nil }
        let oldEditor = surface.editor!
        try await fixture.start(into: oldEditor)
        surface.close()
        try await wait { fixture.coordinator.field == nil && !fixture.capture.isRecording }
        expect(!oldEditor.isEditable, "Teardown rejects delayed in-process writes")
        expect(oldEditor.delegate == nil, "Teardown releases the old draft binding")
        expect(oldEditor.onDropFiles == nil, "Teardown releases attachment callbacks")

        let reopened = Surface(state: state, dictation: fixture.coordinator)
        defer { reopened.close() }
        try await wait { reopened.editor != nil }
        expect(reopened.editor !== oldEditor, "Reopening creates a fresh editor")
        try await fixture.start(into: reopened.editor!)
        expect(fixture.capture.isRecording, "The reopened field can start its own recording")
        fixture.coordinator.cancel(in: reopened.editor!)
        try await wait { !fixture.capture.isRecording }
    }

    private static func testQueuedCancellation(closing: Bool) async throws {
        let fixture = Fixture()
        let state = SurfaceState()
        let first = state.chat
        let surface = Surface(state: state, dictation: fixture.coordinator)
        defer { surface.close() }
        try await wait { surface.editor != nil }
        let editor = surface.editor!
        var release: CheckedContinuation<Void, Never>?
        fixture.queue.enqueue(isAutomatic: false) {
            await withCheckedContinuation { release = $0 }
        }
        try await wait { release != nil }
        try await fixture.start(into: editor)
        fixture.coordinator.accept()
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Already transcribed")
        try await wait { fixture.panel.releasedForDelivery }
        expect(fixture.coordinator.field?.isTranscribing == true, "Queued insertion retains its session")

        if closing {
            surface.close()
        } else {
            state.chat = Draft("New chat")
            try await wait { surface.editor?.string == "New chat" }
        }
        try await wait { fixture.coordinator.field == nil }
        release?.resume()
        await fixture.queue.drain()
        expect(first.text == "First draft", "Queued speech cannot write into its canceled draft")
        expect(state.chat.text == (closing ? "First draft" : "New chat"), "Queued speech cannot cross chats")
        expect(fixture.messages.isEmpty, "Discarding queued speech is silent")
    }

    private static func testDeliveryFailure() async throws {
        Paster.copies = []
        let fixture = Fixture()
        let editor = ComposerTextView()
        try await fixture.start(into: editor)
        editor.isEditable = false
        fixture.coordinator.accept()
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Spoken words")
        try await wait { !fixture.messages.isEmpty }
        expect(
            fixture.messages == ["Couldn't paste here, so the dictation was copied"],
            "A failed paste is reported once")
        expect(fixture.transcripts == ["Spoken words"], "A failed paste still saves its completed transcript")
        expect(fixture.pasteAppIDs == [nil], "History leaves the app blank when a paste fails")
        expect(Paster.copies == ["Spoken words"], "A failed paste copies the transcript")
    }

    private static func testCountdown() {
        let limit = DictationWire.maximumSamples
        let rate = DictationWire.sampleRate
        expect(DictationWire.remainingSeconds(afterCapturing: 0) == nil, "No countdown at the start")
        expect(DictationWire.remainingSeconds(afterCapturing: 9 * 60 * rate - 1) == nil, "No countdown before the final minute")
        expect(DictationWire.remainingSeconds(afterCapturing: limit - 60 * rate) == 60, "The final minute starts at 60")
        expect(DictationWire.remainingSeconds(afterCapturing: limit - 1) == 1, "A partial second rounds up")
        expect(DictationWire.remainingSeconds(afterCapturing: limit) == nil, "The limit itself shows no countdown")
        expect(DictationWire.remainingSeconds(afterCapturing: limit + rate) == nil, "Overshoot shows no countdown")
    }

    private static func testShortTapIsSilent() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        try await fixture.start(into: editor)
        fixture.capture.sampleCount = DictationWire.sampleRate / 4 - 1
        fixture.coordinator.accept()
        try await wait { fixture.coordinator.field == nil }
        try await Task.sleep(for: .milliseconds(20))
        expect(fixture.messages.isEmpty && fixture.models.pending == nil, "A tap under 250 ms is silent")
    }

    private static func testNoSpeech() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        try await fixture.start(into: editor)
        fixture.coordinator.accept()
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("  ")
        try await wait { !fixture.messages.isEmpty }
        expect(fixture.messages == ["No speech detected"], "An empty result reports no speech")
        expect(fixture.transcripts.isEmpty, "An empty result saves nothing")
    }

    private static func testBusyDuringTranscription() async throws {
        let fixture = Fixture()
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.capture.isRecording }
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.models.pending != nil }
        fixture.coordinator.pressed(.toggle)
        expect(fixture.messages == ["Still finishing the last dictation"], "A start during transcription says why")
        fixture.coordinator.cancel()
        fixture.models.finish("")
        try await wait { fixture.models.finished }
    }

    private static func testAppSwitchCopies() async throws {
        Paster.copies = []
        let own = ProcessInfo.processInfo.processIdentifier
        guard let other = NSWorkspace.shared.runningApplications.first(where: { $0.processIdentifier != own })
        else { return }
        let fixture = Fixture()
        let editor = ComposerTextView()
        fixture.focusedTarget = .external(other)
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.capture.isRecording }
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.models.pending != nil }
        fixture.focusedTarget = .ownEditor(editor)
        fixture.models.finish("Moved on")
        try await wait { !fixture.messages.isEmpty }
        expect(editor.string.isEmpty, "Text never lands in an app the user switched to")
        expect(Paster.copies == ["Moved on"], "A switched app gets the transcript on the clipboard")
        expect(fixture.messages == ["Copied dictation because you switched apps"], "The copy is explained")
        expect(fixture.transcripts == ["Moved on"], "History keeps the copied transcript")
    }

    private static func testRetryAfterCancel() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        fixture.focusedTarget = .ownEditor(editor)
        fixture.coordinator.pressed(.toggle)
        try await wait { fixture.capture.isRecording }
        fixture.coordinator.cancel()
        try await wait { fixture.capture.stopCount > 0 }
        try await Task.sleep(for: .milliseconds(20))
        fixture.coordinator.retryLastRecording(into: .ownEditor(editor))
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Second try")
        try await wait { !fixture.transcripts.isEmpty }
        expect(editor.string == "Second try", "Retry transcribes the cancelled recording")
        fixture.coordinator.retryLastRecording(into: .ownEditor(editor))
        expect(fixture.messages == ["No recent recording to try again"], "A recording is retried once")
    }

    private static func testSoundsOff() async throws {
        let fixture = Fixture()
        fixture.settings.dictationPlaysSounds = false
        let editor = ComposerTextView()
        AudioEvents.log = []
        fixture.coordinator.toggle(into: editor)
        expect(AudioEvents.log.isEmpty, "Without sounds, recording starts quietly")
        try await wait { fixture.capture.isRecording }
        fixture.coordinator.toggle(into: editor)
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Spoken words")
        try await wait { fixture.coordinator.field == nil }
        expect(
            !AudioEvents.log.contains("start cue") && !AudioEvents.log.contains("stop cue"),
            "No cue plays unless sounds are on")
    }

    private static func testSounds() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        AudioEvents.log = []
        try await fixture.start(into: editor)
        try await Task.sleep(for: .milliseconds(20))
        expect(AudioEvents.log.isEmpty, "The start cue waits for the microphone's first samples")
        fixture.capture.onLevels?([])
        try await wait { AudioEvents.log.contains("start cue") }
        expect(
            AudioEvents.log == ["start cue"],
            "The start cue plays on the first samples")
        fixture.coordinator.toggle(into: editor)
        expect(
            AudioEvents.log == ["start cue", "stop cue"],
            "The stop cue plays after the start cue")
        expect(fixture.capture.isRecording, "The microphone is still open when the stop cue plays")
        try await wait { fixture.models.pending != nil }
        fixture.models.finish("Spoken words")
        try await wait { fixture.coordinator.field == nil }
        expect(editor.string == "Spoken words", "Sounds leave the transcript untouched")
    }

    private static func testCancelSilently() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        AudioEvents.log = []
        try await fixture.start(into: editor)
        fixture.capture.onLevels?([])
        try await wait { AudioEvents.log.contains("start cue") }
        fixture.coordinator.cancel(in: editor)
        try await wait { !fixture.capture.isRecording }
        try await Task.sleep(for: .milliseconds(50))
        expect(!AudioEvents.log.contains("stop cue"), "Cancelling plays no stop cue")
    }

    private static func testCancelDuringStartCue() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        AudioEvents.log = []
        try await fixture.start(into: editor)
        fixture.capture.isBluetooth = true
        fixture.capture.onLevels?([])
        fixture.coordinator.cancel(in: editor)
        try await Task.sleep(for: .milliseconds(600))
        expect(
            AudioEvents.log.isEmpty,
            "A session cancelled before its start cue plays no sound")
    }

    private static func testBluetoothStartCue() async throws {
        let fixture = Fixture()
        let editor = ComposerTextView()
        AudioEvents.log = []
        try await fixture.start(into: editor)
        fixture.capture.isBluetooth = true
        let samples = ContinuousClock.now
        fixture.capture.onLevels?([])
        try await wait { AudioEvents.log.contains("start cue") }
        expect(
            ContinuousClock.now - samples >= .milliseconds(500),
            "A Bluetooth microphone delays the start cue until its headset has switched output")
        fixture.coordinator.cancel(in: editor)
    }

    private static func wait(timeout: Duration = .seconds(2), until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else { throw CocoaError(.coderInvalidValue) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
        print("PASS  \(message)")
    }

    @MainActor
    private final class Fixture {
        let settings = AppSettings()
        let models = DictationModelStore()
        let queue = DeliveryQueue()
        var messages: [String] = []
        var transcripts: [String] = []
        var originalTranscripts: [String?] = []
        var pasteAppIDs: [pid_t?] = []
        var focusedTarget: InjectionTarget?
        let correctionFileURL = FileManager.default.temporaryDirectory
            .appending(path: "dictation-corrections-\(UUID()).json")
        lazy var coordinator = DictationCoordinator(
            settings: settings, hotKeys: HotKeyManager(), models: models,
            corrections: DictationCorrectionStore(fileURL: correctionFileURL, isKnownWord: isKnownWord),
            injector: TextInjector(
                clipboardManager: ClipboardManager(), settings: settings, deliveryQueue: queue),
            focusedTarget: { [weak self] in self?.focusedTarget },
            confirmEnable: { false },
            showMessage: { [weak self] message, _ in self?.messages.append(message) },
            recordTranscript: { [weak self] text, original, app in
                self?.transcripts.append(text)
                self?.originalTranscripts.append(original)
                self?.pasteAppIDs.append(app?.processIdentifier)
            })

        var capture: DictationCapture { DictationCapture.latest! }
        var panel: DictationPanelController { DictationPanelController.latest! }

        func start(into editor: ComposerTextView) async throws {
            coordinator.toggle(into: editor)
            try await wait { capture.isRecording }
            expect(coordinator.field?.editor == ObjectIdentifier(editor), "The session belongs to its editor")
        }
    }

    private final class CorrectionWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    @MainActor
    @Observable
    fileprivate final class Draft {
        let id = UUID()
        var text: String
        init(_ text: String) { self.text = text }
    }

    @MainActor
    @Observable
    fileprivate final class SurfaceState {
        var chat = Draft("First draft")
    }

    private struct Root: View {
        let state: SurfaceState
        let dictation: DictationCoordinator

        var body: some View { Composer(chat: state.chat, dictation: dictation) }
    }

    private struct Composer: View {
        let chat: Draft
        let dictation: DictationCoordinator
        @State private var handle = ComposerTextViewHandle()
        @State private var targeted = false

        var body: some View {
            @Bindable var chat = chat
            ChatComposerTextView(
                text: $chat.text, focusKey: chat.id, maximumTextHeight: 180, handle: handle,
                isFileDragTargeted: $targeted, onDropFiles: { _ in },
                onInvalidate: { dictation.cancel(in: $0) }, onSubmit: {})
        }
    }

    @MainActor
    private final class Surface {
        private var window: NSWindow?

        init(state: SurfaceState, dictation: DictationCoordinator) {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 200),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Root(state: state, dictation: dictation))
            window.contentView?.layoutSubtreeIfNeeded()
            self.window = window
        }

        var editor: ComposerTextView? { window?.contentView.flatMap(Self.findEditor) }

        func close() {
            window?.close()
            window = nil
        }

        private static func findEditor(_ view: NSView) -> ComposerTextView? {
            if let editor = view as? ComposerTextView { return editor }
            return view.subviews.lazy.compactMap(findEditor).first
        }
    }
}

@MainActor
final class AppSettings {
    var snippetsEnabled = false
    var dictationEnabled = true
    var dictationModel = DictationModel.redux
    var dictationUsesApple = false
    var dictationMicrophone: String?
    var dictationLanguage: String?
    var dictationAdaptsCapitalization = true
    var dictationFormatsByApp = true
    var dictationAppFormats = DictationAppFormats()
    var dictationDetectsWebApps = true
    var dictationDetectsTerminalAgents = true
    var dictationRemovesFillerWords = false
    var dictationCleanupMode: DictationCleanupMode = .off
    var dictationAppOverrides: [String: [String: String]] = [:]
    var dictationAutoLearnsWords = false
    var dictationPlaysSounds = true
    var dictationIndicatorStyle = DictationIndicatorStyle.compact
    var dictationLivePreview = false
    var dictationTwoLinePreview = false
    var dictationAnimateTranscript = true
    var dictationIdleIndicator = false
}

enum HotKeyAction { case dictationHold }

@MainActor
final class HotKeyManager {
    struct Binding { var supportsHold: Bool }
    func binding(for action: HotKeyAction) -> Binding? { nil }
    func conflictOwner(of binding: Binding, excluding action: HotKeyAction) -> String? { nil }
}

@MainActor
final class DictationCapture {
    nonisolated static let maximumSegmentSamples = 30 * DictationWire.sampleRate
    func recentSamples(seconds: Int) async -> [Float] { [] }
    func samples(from start: Int, limit: Int, fallback: Int) async -> (start: Int, samples: [Float]) { (start, []) }
    func nextSegment(after start: Int) async -> (end: Int, samples: [Float])? { nil }
    static weak var latest: DictationCapture?
    var onLevels: (([Float]) -> Void)?
    var onLimit: (() -> Void)?
    var onCountdown: ((Int) -> Void)?
    var sampleCount = DictationWire.sampleRate / 2
    var isRecording = false
    var isBluetooth = false
    var stopCount = 0

    init() { Self.latest = self }
    func start(microphoneID: String?, stream: AsyncStream<[Float]>.Continuation? = nil) async throws {
        try Task.checkCancellation()
        isRecording = true
    }
    func stop() async -> [Float] {
        isRecording = false
        stopCount += 1
        return [Float](repeating: 0, count: sampleCount)
    }
}

enum DictationWorker {
    enum Purpose { case preview, segment, final }
}

@MainActor
final class DictationModelStore {
    var pending: CheckedContinuation<String, any Error>?
    var finished = false

    func isInstalled(_ model: DictationModel) -> Bool { true }
    func beginRecording(_ model: DictationModel) {}
    var isPreparing: Bool { false }
    func endRecording() {}
    func download(_ model: DictationModel) async throws {}
    func delete(_ model: DictationModel) async throws {}
    func stop() async {}
    func prepareForTermination() {}

    func transcribe(
        _ samples: [Float], model: DictationModel, language: String?,
        purpose: DictationWorker.Purpose = .final
    ) async throws -> DictationRecognition {
        defer { finished = true }
        return DictationRecognition(text: try await withCheckedThrowingContinuation { pending = $0 })
    }

    func finish(_ text: String) {
        let continuation = pending
        pending = nil
        continuation?.resume(returning: text)
    }
}

@MainActor
final class DictationPanelController {
    @MainActor
    final class State {
        var animatesTranscript = true
        var twoLinePreview = false
        var levels: [Float] = []
        var transcript = ""
    }
    static weak var latest: DictationPanelController?
    let state = State()
    var onAccept: (() -> Void)?
    var onCancel: (() -> Void)?
    var onStart: (() -> Void)?
    var isVisible = false
    init(settings: AppSettings) { Self.latest = self }
    func showStarting(style: DictationIndicatorStyle) { isVisible = true }
    func showListening() {}
    func showPreview(_ preview: DictationPreviewStabilizer.Preview, twoLines: Bool) { state.transcript = preview.text }
    func hidePreview() {}
    func showIdle(style: DictationIndicatorStyle) { isVisible = true }
    private(set) var releasedForDelivery = false
    func releaseForDelivery() { releasedForDelivery = true }
    func collapsePill(onDismiss: @escaping @MainActor () -> Void) { onDismiss() }
    func applyTextVisibility() {}
    func showTranscribing() {}
    func showCountdown(_ seconds: Int) {}
    func close() { isVisible = false }
}

@MainActor
enum AudioEvents {
    static var log: [String] = []
}

@MainActor
final class DictationCueRunner {
    enum Cue { case start, stop }

    func play(_ cue: Cue) { AudioEvents.log.append(cue == .start ? "start cue" : "stop cue") }
}

@MainActor
final class ClipboardManager {
    static let internalType = NSPasteboard.PasteboardType("com.tinycast.internal")
    func prepareForTinycastPasteboardMutation() {}
    func synchronizeAfterTinycastPasteboardMutation(changeCount: Int) {}
    func pauseCapture() {}
    func resumeCapture() {}
}

enum Permissions {
    @discardableResult
    static func ensureAccessibility() -> Bool { false }
    static func isAccessibilityTrusted() -> Bool { false }
}

@MainActor
enum Paster {
    static let tinycastEventTag: Int64 = 0x54494E59
    static var copies: [String] = []
    @discardableResult
    static func copyPlainText(_ text: String) -> Bool {
        copies.append(text)
        return true
    }
    static func postCommandV(toPid pid: pid_t? = nil) {}
    static func postCommandC(toPid pid: pid_t? = nil) {}
}

enum DialogTone { case neutral, success, danger }
