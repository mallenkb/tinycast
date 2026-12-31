import SwiftUI

enum DictationModelChoice: Hashable {
    case speech(DictationModel)
    case cleanup(DictationCleanupModel.Variant)
    case appleSpeech
    case appleCleanup

    var name: String {
        switch self {
        case .speech(let model): "\(model.family.rawValue) \(model.variantTitle)"
        case .cleanup(let model): model.name
        case .appleSpeech: String(localized: "Apple Dictation")
        case .appleCleanup: String(localized: "Apple Intelligence")
        }
    }

    var detail: String {
        switch self {
        case .speech(.ultra): String(localized: "Balances speed and accuracy.")
        case .speech(.v3): String(localized: "The earlier multilingual Parakeet model.")
        case .speech(.tinyASR): String(localized: "Small download with live previews.")
        case .speech(.whisperBase): String(localized: "Runs Whisper on your Mac’s GPU.")
        case .speech(.tsttAccurate): String(localized: "Adds punctuation while running on the CPU.")
        case .speech(.cohereNano): String(localized: "Live previews in multiple languages.")
        case .speech(.fluidPro), .speech(.fluidMini), .speech(.phonon2):
            String(localized: "Fast and memory-efficient")
        case .speech(.qwenSmall): String(localized: "Supports 22 Chinese dialects.")
        case .speech(let model): model.summary
        case .cleanup(.hexV31): String(localized: "Quickly fixes punctuation and removes fillers.")
        case .cleanup(.s1Mini): String(localized: "Formats spoken lists and removes repetitions.")
        case .cleanup(.s1ASRCleanup): String(localized: "Splits longer dictation into paragraphs.")
        case .cleanup(.emberon2): String(localized: "Applies spoken corrections and formats numbers.")
        case .appleSpeech: String(localized: "Uses your Mac’s preferred language and downloads speech assets as needed.")
        case .appleCleanup: String(localized: "Uses the writing model built into macOS.")
        }
    }

    var recommended: Bool { self == .speech(.ultra) || self == .cleanup(.hexV31) }

    var size: String {
        switch self {
        case .speech(let model):
            (Int64(model.approximateInstalledMegabytes) * 1_000_000).formatted(.byteCount(style: .file))
        case .cleanup(let model): model.downloadBytes.formatted(.byteCount(style: .file))
        case .appleSpeech, .appleCleanup: String(localized: "Built into macOS")
        }
    }

    var metadata: String {
        guard case .speech(let model) = self else { return size }
        let languages = if model.isEnglishOnly {
            String(localized: "English")
        } else if model.isQwen {
            String(localized: "30 languages")
        } else {
            model.coverage
        }
        return "\(languages) · \(size)"
    }

    var mark: Image {
        switch self {
        case .speech(.phonon2): Image("DictationFermion")
        case .speech(let model):
            switch model.family {
            case .parakeet: Image("DictationNVIDIA")
            case .fluidSpeech: Image("DictationFluid")
            case .tstt: Image("DictationSPE")
            case .cohere: Image("DictationCohere")
            case .qwen: Image("DictationQwen")
            case .tinyASR: Image("DictationTelegram")
            case .whisperBlood: Image("DictationOpenAI")
            }
        case .cleanup(.s1Mini), .cleanup(.s1ASRCleanup): Image("DictationSuperwhisper")
        case .cleanup(.hexV31): Image("DictationHex")
        case .cleanup(.emberon2): Image("DictationPromethic")
        case .appleSpeech, .appleCleanup: Image(systemName: "apple.logo")
        }
    }

    func installed(in status: MainAppStatus) -> Bool {
        switch self {
        case .speech(let model): status.dictationModels.isInstalled(model)
        case .cleanup(let model): status.cleanup.isInstalled(model)
        case .appleSpeech, .appleCleanup: true
        }
    }
}
