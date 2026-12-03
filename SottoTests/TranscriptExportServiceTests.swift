import XCTest
@testable import Sotto

final class TranscriptExportServiceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testExactFormatAndFieldAllowlist() throws {
        let text = "  नमस्ते 🌊\n````\n<a>\n\t"
        let entry = TranscriptionEntry(text: text, timestamp: Date(timeIntervalSince1970: 0), duration: 42,
            sourceApp: "Private App", windowTitle: "Private Title", sourceWebsite: "https://example.test",
            outputMethod: .imported, rawText: "Earlier raw", cleanedText: "Earlier clean", modeName: "Private Mode",
            timings: .init(record: 1, transcribe: 2, cleanup: 3, paste: 4), audioFileName: "private.m4a")
        let record = try XCTUnwrap(TranscriptExportService.Record(entry))
        let stamp = "1970-01-01T00:00:00Z"
        let section = "## \(stamp)\n\n`````\n\(text)\n`````"
        XCTAssertEqual(try TranscriptExportService.encode([record], as: .plainText), Data(text.utf8))
        XCTAssertEqual(try TranscriptExportService.encode([record, record], as: .plainText), Data("\(text)\n\n\(text)".utf8))
        XCTAssertEqual(try TranscriptExportService.encode([record, record], as: .markdown), Data("\(section)\n\n\(section)".utf8))

        let json = try TranscriptExportService.encode([record, record], as: .json)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["sotto", "kind", "transcripts"])
        XCTAssertEqual(object["sotto"] as? Int, 1)
        XCTAssertEqual(object["kind"] as? String, "transcripts")
        let expected = ["timestamp": stamp, "text": text]
        XCTAssertEqual(object["transcripts"] as? [[String: String]], [expected, expected])
    }

    func testSearchExportUsesHistoryOrderAndCurrentText() throws {
        // Start with legacy JSON so this also exercises migration, absent optional fields and SQLite search.
        let old = """
            {"id":"\(UUID().uuidString)","text":"Older match","duration":2,"timestamp":2,
             "outputMethod":"imported","transcriptionMode":"local"}
            """
        let legacy = try JSONDecoder().decode(TranscriptionEntry.self, from: Data(old.utf8))
        let edited = TranscriptionEntry(text: "Cleaned", timestamp: Date(timeIntervalSinceReferenceDate: 3),
            duration: 1, windowTitle: "Match", outputMethod: .paste, rawText: "Raw", cleanedText: "Cleaned")
        let unrelated = TranscriptionEntry(text: "Unrelated", duration: 1, outputMethod: .paste)
        let blank = TranscriptionEntry(text: " \t\n", duration: 1, outputMethod: .imported)
        let failed = TranscriptionEntry(text: "Match failure", duration: 1, outputMethod: .notPasted, failureReason: "Test failure")
        try JSONEncoder().encode([legacy, edited, unrelated, blank, failed]).write(to: directory.appendingPathComponent("history.json"))
        let manager = TranscriptionHistoryManager(directory: directory)
        func snapshot(_ query: String) -> [TranscriptExportService.Record] {
            manager.search(query).compactMap(TranscriptExportService.Record.init)
        }
        let original = snapshot("match")
        XCTAssertEqual(original.map(\.text), ["Cleaned", "Older match"])
        manager.setShowsRaw(true, for: edited)
        XCTAssertEqual(snapshot("match").map(\.text), ["Raw", "Older match"])
        XCTAssertEqual(original.first?.text, "Cleaned")
        manager.setShowsRaw(false, for: edited)
        XCTAssertEqual(snapshot(" ").map(\.text), ["Unrelated", "Cleaned", "Older match"])
        XCTAssertTrue(snapshot("missing").isEmpty)
        XCTAssertTrue(snapshot("failure").isEmpty)
        manager.replaceResult(for: failed.id, text: "Retried", rawText: nil, cleanedText: nil, modeName: nil, timings: nil, reason: "Retry")
        XCTAssertEqual(snapshot("Retried").map(\.text), ["Retried"])
    }

    func testWritesReplaceExistingFileAndSurfaceErrors() throws {
        let record = try XCTUnwrap(TranscriptExportService.Record(.init(text: "Replacement", duration: 1, outputMethod: .paste)))
        for format: TranscriptExportService.Format in [.plainText, .markdown, .json] {
            let url = directory.appendingPathComponent("transcripts").appendingPathExtension(format.rawValue)
            try Data("Old export".utf8).write(to: url)
            try TranscriptExportService.write([record], as: format, to: url)
            XCTAssertEqual(try Data(contentsOf: url), try TranscriptExportService.encode([record], as: format))
            XCTAssertThrowsError(try TranscriptExportService.write([record], as: format, to: url.appendingPathComponent("invalid")))
        }
    }
}
