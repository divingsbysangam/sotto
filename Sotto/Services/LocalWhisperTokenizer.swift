import Foundation
import NaturalLanguage
@preconcurrency import WhisperKit

/// Adapts an explicitly local tokenizer to WhisperKit without its Hub fallback.
/// Token grouping follows WhisperKit's MIT-licensed `WhisperTokenizerWrapper`.
final class LocalWhisperTokenizer: WhisperTokenizer {
    private let tokenizer: TokenizerWrapper
    let specialTokens: SpecialTokens
    let allLanguageTokens: Set<Int>

    init(_ tokenizer: TokenizerWrapper) throws {
        func token(_ value: String) throws -> Int {
            guard let id = tokenizer.convertTokenToId(value) else {
                throw LocalTranscriptionError.modelLoadFailed("The pinned tokenizer is missing a required token.")
            }
            return id
        }
        let end = try token("<|endoftext|>")
        let special = SpecialTokens(
            endToken: end, englishToken: try token("<|en|>"), noSpeechToken: try token("<|nospeech|>"),
            noTimestampsToken: try token("<|notimestamps|>"), specialTokenBegin: end,
            startOfPreviousToken: try token("<|startofprev|>"), startOfTranscriptToken: try token("<|startoftranscript|>"),
            timeTokenBegin: try token("<|0.00|>"), transcribeToken: try token("<|transcribe|>"),
            translateToken: try token("<|translate|>"), whitespaceToken: tokenizer.convertTokenToId(" ") ?? 220
        )
        self.tokenizer = tokenizer
        self.specialTokens = special
        self.allLanguageTokens = Set(Constants.languages.values.compactMap { tokenizer.convertTokenToId("<|\($0)|>") }.filter { $0 > end })
    }

    func encode(text: String) -> [Int] { tokenizer.encode(text: text) }
    func decode(tokens: [Int]) -> String { tokenizer.decode(tokens: tokens) }
    func convertTokenToId(_ token: String) -> Int? { tokenizer.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { tokenizer.convertIdToToken(id) }

    func splitToWordTokens(tokenIds: [Int]) -> (words: [String], wordTokens: [[Int]]) {
        let decoded = tokenizer.decode(tokens: tokenIds.filter { $0 < specialTokens.specialTokenBegin })
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(decoded)
        let language = recognizer.dominantLanguage.flatMap { Locale(identifier: $0.rawValue).language.languageCode?.identifier }
        let noSpaces = ["zh", "ja", "th", "lo", "my", "yue"].contains(language)
        var pieces: [(String, [Int])] = []
        var pending: [Int] = []
        for id in tokenIds {
            pending.append(id)
            let piece = tokenizer.decode(tokens: pending)
            if !piece.contains("\u{fffd}") || decoded.contains("\u{fffd}") {
                pieces.append((piece, pending))
                pending = []
            }
        }
        if !pending.isEmpty { pieces.append((tokenizer.decode(tokens: pending), pending)) }
        if noSpaces { return (pieces.map(\.0), pieces.map(\.1)) }
        var words: [String] = []
        var groups: [[Int]] = []
        for (piece, tokens) in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            let punctuation = trimmed.unicodeScalars.count == 1 && trimmed.unicodeScalars.allSatisfy(CharacterSet.punctuationCharacters.contains)
            if words.isEmpty || piece.hasPrefix(" ") || punctuation || (tokens.first ?? 0) >= specialTokens.specialTokenBegin {
                words.append(piece)
                groups.append(tokens)
            } else {
                words[words.count - 1] += piece
                groups[groups.count - 1].append(contentsOf: tokens)
            }
        }
        return (words, groups)
    }
}
