import Foundation

/// OpenAI Whisper Large v3 Turbo, from the pinned Argmax model repository.
enum WhisperModel: String, CaseIterable {
    case largev3Turbo = "openai_whisper-large-v3-v20240930_turbo"
    var displayName: String { "Whisper Large v3 Turbo (~1.6GB)" }
}

enum DictationLanguageMode: String, Codable, CaseIterable {
    case english, auto, chosen
}

struct SpeechRequestOptions: Codable, Equatable {
    let languageMode: DictationLanguageMode
    let languages: [String]
    let vocabulary: [String]

    var previewLanguage: String? {
        switch languageMode {
        case .english: return "en"
        case .chosen: return languages.count == 1 ? languages.first : nil
        case .auto: return nil
        }
    }

    func languageForTranslation(_ language: String?, translate: Bool) -> String? {
        translate && language == "en" && languageMode == .english ? nil : language
    }
}

struct SpeechTranscriptionResult {
    let text: String
    let language: String?
}
