import Foundation

enum DictationModel: String, CaseIterable, Identifiable, Codable, Sendable {
    struct WeightFile: Sendable {
        let filename: String
        let bytes: Int64
        let sha256: String
    }

    struct ParakeetConfiguration: Sendable {
        let encoder: String
        let encoderFunction: String?
        let joint: String
        let blankToken: Int
        let encoderUsesGPU: Bool
    }
    enum Family: String, CaseIterable, Identifiable {
        case parakeet = "Parakeet", fluidSpeech = "Fluid Speech", qwen = "Qwen", cohere = "Cohere"
        case tstt = "tstt", tinyASR = "TinyASR", whisperBlood = "whisper.blood"
        var id: Self { self }
        var defaultModel: DictationModel {
            switch self {
            case .parakeet: .ultra
            case .fluidSpeech: .fluidMini
            case .qwen: .qwenSmall
            case .cohere: .cohereQ8
            case .tstt: .tsttAccurate
            case .tinyASR: .tinyASR
            case .whisperBlood: .whisperBase
            }
        }
        var summary: String {
            switch self {
            case .parakeet, .fluidSpeech, .tstt, .tinyASR, .whisperBlood: String(localized: "Fast and memory-efficient")
            case .qwen: String(localized: "More languages, but slower")
            case .cohere: String(localized: "Higher accuracy, more memory.")
            }
        }
    }
    case v3
    case unified
    case ultra
    case redux
    case fluidMini = "fluid-speech-mini"
    case fluidPro = "fluid-speech-pro"
    case phonon2 = "phonon-2"
    case v2
    case qwenSmall = "qwen-0.6b"
    case qwenLarge = "qwen-1.7b"
    case cohereNano = "cohere-nano"
    case cohereQ8 = "cohere-q8"
    case tinyASR = "tinyasr-en"
    case whisperBase = "whisper-blood-base-en"
    case tsttTiny = "tstt-tiny"
    case tsttAccurate = "tstt-accurate"

    var id: Self { self }
    var title: String { "\(family.rawValue) · \(variantTitle)" }
    var variantTitle: String {
        switch self {
        case .unified: "Unified"
        case .ultra: "Ultra"
        case .redux: "Redux"
        case .fluidMini: "Mini"
        case .fluidPro: "Pro"
        case .v3: "V3"
        case .v2: "V2"
        case .phonon2: "Phonon-2"
        case .qwenSmall: "0.6B"
        case .qwenLarge: "1.7B"
        case .cohereNano: "Transcribe 2 Nano Q8"
        case .cohereQ8: "Transcribe Q8"
        case .tinyASR: "INT4"
        case .whisperBase: "base.en"
        case .tsttTiny: "Tiny"
        case .tsttAccurate: "Accurate"
        }
    }

    var summary: String {
        switch self {
        case .unified: String(localized: "Most accurate fast model. English only.")
        case .ultra: String(localized: "Best balance for 25 languages.")
        case .v3: String(localized: "25 languages. Ultra replaces it.")
        case .tsttTiny: String(localized: "Smallest English model.")
        case .fluidMini, .fluidPro, .phonon2, .cohereNano, .tsttAccurate, .tinyASR, .whisperBase: coverage
        case .redux: String(localized: "Smallest download for 25 languages.")
        case .cohereQ8: String(localized: "Most accurate. Slow, with no live preview.")
        case .qwenSmall: String(localized: "30 languages and 22 Chinese dialects.")
        case .v2: String(localized: "Older English model. Unified replaces it.")
        case .qwenLarge: String(localized: "Larger Qwen. Uses more memory.")
        }
    }

    var family: Family {
        switch self {
        case .ultra, .redux, .v3, .v2, .phonon2, .unified: .parakeet
        case .fluidMini, .fluidPro: .fluidSpeech
        case .qwenSmall, .qwenLarge: .qwen
        case .cohereNano, .cohereQ8: .cohere
        case .tsttTiny, .tsttAccurate: .tstt
        case .tinyASR: .tinyASR
        case .whisperBase: .whisperBlood
        }
    }
    var isQwen: Bool { family == .qwen }
    var isCohere: Bool { family == .cohere }
    var supportsLivePreview: Bool { self != .cohereQ8 }
    var parakeetConfiguration: ParakeetConfiguration? {
        switch self {
        case .ultra, .redux:
            .init(
                encoder: "Encoder", encoderFunction: nil, joint: "JointDecisionv3",
                blankToken: 8192, encoderUsesGPU: self == .redux)
        case .v3:
            .init(
                encoder: "Encoder_v2", encoderFunction: nil, joint: "JointDecisionv3",
                blankToken: 8192, encoderUsesGPU: false)
        case .fluidMini, .fluidPro:
            .init(
                encoder: "Encoder", encoderFunction: nil, joint: "JointDecision",
                blankToken: 8192, encoderUsesGPU: false)
        case .v2:
            .init(
                encoder: "Encoder", encoderFunction: nil, joint: "JointDecision",
                blankToken: 1024, encoderUsesGPU: false)
        case .phonon2:
            .init(
                encoder: "Encoder", encoderFunction: "enc_15000ms", joint: "JointDecisionv3",
                blankToken: 8192, encoderUsesGPU: false)
        case .qwenSmall, .qwenLarge, .unified, .cohereNano, .cohereQ8, .tsttTiny, .tsttAccurate, .tinyASR, .whisperBase: nil
        }
    }
    var isEnglishOnly: Bool {
        switch self {
        case .fluidMini, .v2, .phonon2, .unified, .tsttTiny, .tsttAccurate, .tinyASR, .whisperBase: true
        default: false
        }
    }
    var coverage: String {
        switch self {
        case .fluidPro, .ultra, .redux, .v3: String(localized: "25 languages")
        case .fluidMini, .v2, .phonon2, .unified, .tsttTiny, .tsttAccurate, .tinyASR, .whisperBase:
            String(localized: "English only")
        case .qwenSmall, .qwenLarge: String(localized: "30 languages and 22 Chinese dialects")
        case .cohereNano, .cohereQ8: String(localized: "14 languages")
        }
    }
    var folderName: String { family == .parakeet ? "parakeet-\(rawValue)" : rawValue }
    var approximateInstalledMegabytes: Int {
        switch self {
        case .unified: 615
        case .ultra: 632
        case .fluidMini: 253
        case .fluidPro: 652
        case .redux: 220
        case .v3: 633
        case .v2: 464
        case .phonon2: 378
        case .qwenSmall: 940
        case .qwenLarge: 2352
        case .cohereNano: 504
        case .cohereQ8: 2190
        case .tinyASR: 34
        case .whisperBase: 148
        case .tsttTiny: 14
        case .tsttAccurate: 117
        }
    }

    static let nanoWeights = "cohere-transcribe-2-nano-q8_0.gguf"

    static let tinyASRWeights = "models/en-es-it-pt.tzf.gz"
    static let tinyASRVoiceDetector = "models/silero_vad.onnx.gz"
    static let whisperWeights = "ggml-base.en.bin"

    var pinnedFiles: [WeightFile] {
        switch self {
        case .tinyASR:
            [
                .init(filename: Self.tinyASRWeights, bytes: 32_201_841,
                      sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"),
                .init(filename: Self.tinyASRVoiceDetector, bytes: 1_936_861,
                      sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13")
            ]
        case .whisperBase:
            [.init(filename: Self.whisperWeights, bytes: 147_964_211,
                   sha256: "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002")]
        case .tsttTiny:
            [.init(filename: "tiny.q8.tstt", bytes: 13_939_686,
                   sha256: "780722eb868f312ee1725bcd627de8b97627b54db12c932839c42935a83ad3fb")]
        case .tsttAccurate:
            [.init(filename: "accurate.q8.tstt", bytes: 116_518_407,
                   sha256: "2a817b96d9c9e134d413fbab0d6815bc95dd320a9bafb75f8d03434f04bfbc70")]
        default: []
        }
    }

    var components: Set<String> {
        if !pinnedFiles.isEmpty { return Set(pinnedFiles.map(\.filename)) }
        if self == .cohereNano { return [Self.nanoWeights] }
        if self == .cohereQ8 {
            return ["q8/cohere_encoder.mlmodelc", "q8/cohere_decoder_cache_external_v3.mlmodelc", "vocab.json"]
        }
        if isQwen { return ["encoder.mlmodelc", "decoder.mlmodelc", "embedding.mlmodelc", "config.json"] }
        if self == .unified {
            return ["parakeet_unified_preprocessor.mlmodelc", "parakeet_unified_encoder_int8.mlmodelc",
                    "parakeet_unified_decoder.mlmodelc", "parakeet_unified_joint_decision_single_step.mlmodelc",
                    "vocab.json"]
        }
        guard let configuration = parakeetConfiguration else { return [] }
        return [
            "Preprocessor.mlmodelc", configuration.encoder + ".mlmodelc", "Decoder.mlmodelc",
            configuration.joint + ".mlmodelc", "parakeet_vocab.json"
        ]
    }

    var requiredFiles: Set<String> { components.union(isQwen ? ["vocab.json", "merges.txt"] : []) }

    var repository: String {
        switch self {
        case .unified: "FluidInference/parakeet-unified-en-0.6b-coreml"
        case .ultra, .redux: "FluidInference/\(folderName)-coreml"
        case .v3, .v2: "FluidInference/parakeet-tdt-0.6b-\(rawValue)-coreml"
        case .phonon2: "FluidInference/phonon-2-coreml"
        case .fluidMini, .fluidPro: "FluidVoice-Labs/\(rawValue)-coreml"
        case .qwenSmall: "UniMocha/Qwen3-ASR-0.6B-CoreML-INT8"
        case .qwenLarge: "UniMocha/Qwen3-ASR-1.7B-CoreML-INT8"
        case .cohereNano: "cstr/cohere-transcribe-2.0-nano-GGUF"
        case .cohereQ8: "FluidInference/cohere-transcribe-03-2026-coreml"
        case .tinyASR: "TelegramMessenger/TinyASR"
        case .whisperBase: "ggerganov/whisper.cpp"
        case .tsttTiny, .tsttAccurate: "spelabs-ai/tstt"
        }
    }

    var revision: String {
        switch self {
        case .unified: "d32e972dd4315f1dc3f6be28fb2aab0ab3e80358"
        case .ultra: "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
        case .redux: "8c5ef97a29cd120dc76b354b3f22b7fec3b486f9"
        case .v3: "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe"
        case .v2: "ee09c569f73759e6d44c9bd16766f477b2b36d39"
        case .fluidMini: "d81c3160dfe5a5e1f8f7267164a07d30617a3a1a"
        case .fluidPro: "3b9d38a93d606f84011e5a0a669b7ea146375a22"
        case .phonon2: "1702fc22e76f203d5ca464cd5d3ef130a45ce2c0"
        case .qwenSmall: "27b7a26835d7c2cd1cf774b4c490eb5519ca71a0"
        case .qwenLarge: "06312fbac1383cd22e1000c28b017634e03251a2"
        case .cohereNano: "9a191d6b52e9f34aeb69411cb801c0ec4931f857"
        case .cohereQ8: "e1ce10d4cae2ca9a8b36cef5786fa3660f070050"
        case .tinyASR: "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
        case .whisperBase: "5359861c739e955e79d9a303bcbc70fb988958b1"
        case .tsttTiny, .tsttAccurate: "v0.2.0"
        }
    }
}
