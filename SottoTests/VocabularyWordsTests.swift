import XCTest
@testable import Sotto

final class VocabularyWordsTests: XCTestCase {
    private func isolatedDefaults() -> UserDefaults {
        let name = "com.divingsbysangam.sotto.tests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testLegacyWordsMigrateInOrderWithFirstSpellingAndStableIDs() {
        let defaults = isolatedDefaults()
        let legacy = " Sotto, Core ML,,core ml , Telugu "
        defaults.set(legacy, forKey: "customVocabulary")

        let settings = AppSettings(defaults: defaults)
        let words = settings.vocabularyWords
        XCTAssertEqual(words.map(\.text), ["Sotto", "Core ML", "Telugu"])
        XCTAssertEqual(Set(words.map(\.id)).count, 3)
        XCTAssertEqual(settings.vocabularyWords, words)
        XCTAssertEqual(AppSettings(defaults: defaults).vocabularyWords, words)
        XCTAssertEqual(defaults.string(forKey: "customVocabulary"), legacy)
        XCTAssertTrue(defaults.bool(forKey: "didMigrateVocabularyWords"))
    }

    func testMigrationDoesNotRepeatAfterEditingOrClearingWords() {
        let defaults = isolatedDefaults()
        defaults.set("Legacy", forKey: "customVocabulary")
        let settings = AppSettings(defaults: defaults)
        let edited = [VocabWord(text: "New")]
        settings.vocabularyWords = edited
        XCTAssertEqual(AppSettings(defaults: defaults).vocabularyWords, edited)

        settings.vocabularyWords = []
        // Simulate words added by an older build after a downgrade.
        defaults.set("Legacy, Older build addition", forKey: "customVocabulary")
        XCTAssertTrue(AppSettings(defaults: defaults).vocabularyWords.isEmpty)
    }

    func testExistingTypedStorageWinsWithoutMigrationFlag() throws {
        let defaults = isolatedDefaults()
        let words = [VocabWord(text: "Current")]
        defaults.set(try JSONEncoder().encode(words), forKey: "vocabularyWords")
        defaults.set("Legacy", forKey: "customVocabulary")

        XCTAssertEqual(AppSettings(defaults: defaults).vocabularyWords, words)
        XCTAssertTrue(defaults.bool(forKey: "didMigrateVocabularyWords"))
    }

    func testExistingEmptyTypedStorageDoesNotReimportLegacyWords() {
        let defaults = isolatedDefaults()
        defaults.set(Data("[]".utf8), forKey: "vocabularyWords")
        defaults.set("Legacy", forKey: "customVocabulary")
        XCTAssertTrue(AppSettings(defaults: defaults).vocabularyWords.isEmpty)
    }

    func testNoLegacyWordsCompletesMigrationWithoutWritingWordData() {
        for legacy in [nil, " , \n , "] as [String?] {
            let defaults = isolatedDefaults()
            if let legacy { defaults.set(legacy, forKey: "customVocabulary") }
            let settings = AppSettings(defaults: defaults)
            XCTAssertTrue(settings.vocabularyWords.isEmpty)
            XCTAssertTrue(defaults.bool(forKey: "didMigrateVocabularyWords"))
            XCTAssertNil(defaults.data(forKey: "vocabularyWords"))
            XCTAssertEqual(defaults.string(forKey: "customVocabulary"), legacy)
        }
    }

    func testAddingWordsDeduplicatesAndPreservesExistingIDs() {
        let settings = AppSettings(defaults: isolatedDefaults())
        settings.addToVocabulary(["Sotto"])
        let original = settings.vocabularyWords[0]

        XCTAssertEqual(settings.addToVocabulary(["sotto", "New", "NEW"]), ["New"])
        XCTAssertEqual(settings.vocabularyList, ["Sotto", "New"])
        XCTAssertEqual(settings.vocabularyWords[0], original)
        let words = settings.vocabularyWords
        XCTAssertEqual(settings.addToVocabulary(["SOTTO"]), [])
        XCTAssertEqual(settings.vocabularyWords, words)
    }

    func testCommaInputStillAddsSeparateTrimmedWords() {
        let settings = AppSettings(defaults: isolatedDefaults())
        XCTAssertEqual(settings.addToVocabulary([" a, b ", "", "A, c"]), ["a", "b", "c"])
        XCTAssertEqual(settings.vocabularyList, ["a", "b", "c"])
    }

    func testRemovingOneWordPreservesOtherIDs() {
        let settings = AppSettings(defaults: isolatedDefaults())
        settings.addToVocabulary(["Sotto", "Core ML", "Telugu"])
        let words = settings.vocabularyWords
        settings.removeVocabularyWord(id: words[1].id)
        XCTAssertEqual(settings.vocabularyWords, [words[0], words[2]])
        settings.removeVocabularyWord(id: UUID())
        XCTAssertEqual(settings.vocabularyWords, [words[0], words[2]])
    }

    func testMutationsLeaveLegacyKeyUntouched() {
        let defaults = isolatedDefaults()
        defaults.set("Legacy", forKey: "customVocabulary")
        let settings = AppSettings(defaults: defaults)
        settings.addToVocabulary(["New"])
        settings.removeVocabularyWord(id: settings.vocabularyWords[0].id)
        settings.vocabularyWords = []
        XCTAssertEqual(defaults.string(forKey: "customVocabulary"), "Legacy")
    }

    func testVocabularyListProjectsTypedWordTexts() {
        let settings = AppSettings(defaults: isolatedDefaults())
        settings.vocabularyWords = [VocabWord(text: "Core ML"), VocabWord(text: "Sotto")]
        XCTAssertEqual(settings.vocabularyList, ["Core ML", "Sotto"])
    }

    func testExportRoundTripKeepsStringFormatAndDoesNotDuplicateWords() throws {
        // AppSettings.shared is isolated by the test scheme's SOTTO_TESTING environment.
        XCTAssertEqual(ProcessInfo.processInfo.environment["SOTTO_TESTING"], "1")
        let settings = AppSettings.shared
        let savedWords = settings.vocabularyWords
        let savedReplacements = settings.replacements
        let savedSnippets = settings.snippets
        defer {
            settings.vocabularyWords = savedWords
            settings.replacements = savedReplacements
            settings.snippets = savedSnippets
        }
        settings.vocabularyWords = []
        settings.replacements = []
        settings.snippets = []
        settings.addToVocabulary(["Sotto", "Core ML", "Telugu"])
        let words = settings.vocabularyWords
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let json = directory.appendingPathComponent("vocabulary.json")
        try VocabularyImportService.exportJSON(VocabularyImportService.current, to: json)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
        XCTAssertEqual(object["words"] as? [String], ["Sotto", "Core ML", "Telugu"])
        XCTAssertEqual(object["sotto"] as? Int, 1)
        let csv = directory.appendingPathComponent("vocabulary.csv")
        try VocabularyImportService.exportCSV(VocabularyImportService.current, to: csv)

        for url in [json, csv] {
            let imported = try VocabularyImportService.loadSottoExport(from: url)
            XCTAssertEqual(imported.words, settings.vocabularyList)
            let preview = VocabularyImportService.preview(imported)
            XCTAssertTrue(preview.allSatisfy(\.isDuplicate))
            VocabularyImportService.apply(preview)
            XCTAssertEqual(settings.vocabularyWords, words)
        }
    }
}
