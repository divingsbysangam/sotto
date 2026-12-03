import Foundation

enum TranscriptExportService {
    enum Format: String, Sendable {
        case plainText = "txt"
        case markdown = "md"
        case json
    }

    struct Record: Encodable, Sendable {
        private static let contentCharacters = CharacterSet.whitespacesAndNewlines.inverted
        let timestamp: Date
        let text: String

        init?(_ entry: TranscriptionEntry) {
            guard !entry.isFailed, entry.text.rangeOfCharacter(from: Self.contentCharacters) != nil else { return nil }
            timestamp = entry.timestamp
            text = entry.text
        }
    }

    private struct File: Encodable {
        let sotto = 1
        let kind = "transcripts"
        let transcripts: [Record]
    }

    static func encode(_ records: [Record], as format: Format) throws -> Data {
        switch format {
        case .plainText:
            return Data(records.map(\.text).joined(separator: "\n\n").utf8)
        case .markdown:
            let sections = records.map { record in
                let fence = markdownFence(for: record.text)
                return "## \(record.timestamp.ISO8601Format())\n\n\(fence)\n\(record.text)\n\(fence)"
            }
            return Data(sections.joined(separator: "\n\n").utf8)
        case .json:
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(File(transcripts: records))
        }
    }

    static func write(_ records: [Record], as format: Format, to url: URL) throws {
        try encode(records, as: format).write(to: url, options: .atomic)
    }

    private static func markdownFence(for text: String) -> String {
        var longest = 0
        var run = 0
        for byte in text.utf8 {
            if byte == UInt8(ascii: "`") {
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }
}
