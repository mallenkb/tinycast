import Foundation
import Observation

@MainActor
@Observable
final class HotKeyManager {
    var recordingAction: Int?
    var isRecording: Bool { recordingAction != nil }
    var bindsDictationKey = true
}
