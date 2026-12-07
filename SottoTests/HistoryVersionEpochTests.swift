import Foundation
import SQLite3
import XCTest
@testable import Sotto

/// Earlier versions of an entry used to be stored in seconds since 1970 while every other time in
/// history.sqlite is seconds since 2001. These tests pin the shared epoch, the one-time conversion of
/// old rows, and the repair of rows an older build writes after the conversion.
final class HistoryVersionEpochTests: XCTestCase {
    private var url: URL!
    private let offset = Date.timeIntervalBetween1970AndReferenceDate

    override func setUpWithError() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("sotto-version-epoch-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        url = root.appendingPathComponent("history.sqlite")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    }

    // MARK: - Helpers

    private func entry(_ text: String = "Dictated words") -> TranscriptionEntry {
        TranscriptionEntry(text: text, duration: 2, sourceApp: "TextEdit", outputMethod: .paste,
                           rawText: text.lowercased(), cleanedText: text, modeName: "Test mode")
    }

    private func sql(_ statements: String) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, statements, nil, nil, nil), SQLITE_OK)
    }

    private func doubles(_ query: String) throws -> [Double] {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, query, -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        var values: [Double] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            values.append(sqlite3_column_double(statement, 0))
        }
        return values
    }

    private func userVersion() throws -> Int {
        Int(try XCTUnwrap(doubles("PRAGMA user_version").first))
    }

    /// A store holding one saved entry, closed again so raw SQL can shape the file.
    private func seededEntry() throws -> TranscriptionEntry {
        let item = entry()
        let store = try XCTUnwrap(HistoryStore(url: url))
        XCTAssertTrue(store.save(item))
        return item
    }

    /// Inserts a version the way builds before the epoch fix wrote it: seconds since 1970.
    private func insertLegacyVersion(of id: UUID, at date: Date, reason: String) throws {
        try sql("""
            INSERT INTO transcript_versions (transcript_id, created_at, text, reason)
            VALUES ('\(id.uuidString)', \(date.timeIntervalSince1970), 'old text', '\(reason)');
            """)
    }

    private func rawCreatedAt() throws -> [Double] {
        try doubles("SELECT created_at FROM transcript_versions ORDER BY id")
    }

    // MARK: - Tests

    func testNewVersionsAreStoredInTheSameEpochAsTranscripts() throws {
        let store = try XCTUnwrap(HistoryStore(url: url))
        let item = entry()
        XCTAssertTrue(store.save(item))
        store.addVersion(of: item, reason: "re-cleaned")

        let raw = try XCTUnwrap(try rawCreatedAt().first)
        XCTAssertEqual(raw, Date().timeIntervalSinceReferenceDate, accuracy: 5, "seconds since 2001")
        XCTAssertEqual(try userVersion(), 1)
        let version = try XCTUnwrap(store.versions(of: item.id).first)
        XCTAssertEqual(version.createdAt.timeIntervalSinceNow, 0, accuracy: 5)
    }

    func testVersionAndTranscriptTimesCanBeComparedDirectly() throws {
        let store = try XCTUnwrap(HistoryStore(url: url))
        let item = entry()
        XCTAssertTrue(store.save(item))
        store.addVersion(of: item, reason: "re-cleaned")

        let gap = try XCTUnwrap(try doubles("""
            SELECT v.created_at - t.timestamp FROM transcript_versions v JOIN transcripts t ON t.id = v.transcript_id
            """).first)
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 60, "both columns count seconds from the same moment")
    }

    func testLegacyVersionsAreConvertedOnceAndKeepTheirDates() throws {
        let item = try seededEntry()
        let date = Date(timeIntervalSinceReferenceDate: 820_000_000)
        try sql("PRAGMA user_version = 0")
        try insertLegacyVersion(of: item.id, at: date, reason: "legacy")

        for _ in 0..<2 {
            let store = try XCTUnwrap(HistoryStore(url: url))
            XCTAssertEqual(store.versions(of: item.id).map(\.createdAt), [date])
        }
        XCTAssertEqual(try rawCreatedAt(), [date.timeIntervalSinceReferenceDate], "shifted exactly once")
        XCTAssertEqual(try userVersion(), 1)
    }

    func testConvertedAndNewVersionsKeepNewestFirstOrder() throws {
        let item = try seededEntry()
        let older = Date(timeIntervalSinceReferenceDate: 810_000_000)
        let newer = older.addingTimeInterval(3600)
        try sql("PRAGMA user_version = 0")
        try insertLegacyVersion(of: item.id, at: older, reason: "older")
        try insertLegacyVersion(of: item.id, at: newer, reason: "newer")

        let store = try XCTUnwrap(HistoryStore(url: url))
        store.addVersion(of: item, reason: "latest")

        let versions = store.versions(of: item.id)
        XCTAssertEqual(versions.map(\.reason), ["latest", "newer", "older"])
        XCTAssertEqual(versions[1].createdAt, newer)
        XCTAssertEqual(versions[2].createdAt, older)
    }

    func testOlderBuildRowsInAConvertedTableAreRepaired() throws {
        let item = try seededEntry()
        let converted = Date(timeIntervalSinceReferenceDate: 815_000_000)
        try sql("""
            INSERT INTO transcript_versions (transcript_id, created_at, text, reason)
            VALUES ('\(item.id.uuidString)', \(converted.timeIntervalSinceReferenceDate), 'text', 'converted');
            """)
        XCTAssertEqual(try userVersion(), 1)
        let olderBuild = converted.addingTimeInterval(600)
        try insertLegacyVersion(of: item.id, at: olderBuild, reason: "older build")

        let store = try XCTUnwrap(HistoryStore(url: url))

        XCTAssertEqual(store.versions(of: item.id).map(\.createdAt), [olderBuild, converted])
        XCTAssertEqual(try rawCreatedAt(), [converted.timeIntervalSinceReferenceDate, olderBuild.timeIntervalSinceReferenceDate])
    }

    func testFailedRepairOnAConvertedStoreKeepsTheNewEpoch() throws {
        let item = try seededEntry()
        let converted = Date(timeIntervalSinceReferenceDate: 815_000_000)
        try sql("""
            INSERT INTO transcript_versions (transcript_id, created_at, text, reason)
            VALUES ('\(item.id.uuidString)', \(converted.timeIntervalSinceReferenceDate), 'text', 'converted');
            """)
        try insertLegacyVersion(of: item.id, at: converted.addingTimeInterval(600), reason: "older build")
        try sql("""
            CREATE TRIGGER reject_update BEFORE UPDATE ON transcript_versions
            BEGIN SELECT RAISE(ABORT, 'test failure'); END;
            """)

        let store = try XCTUnwrap(HistoryStore(url: url))

        XCTAssertEqual(try userVersion(), 1)
        XCTAssertEqual(store.versions(of: item.id).first { $0.reason == "converted" }?.createdAt, converted)
        store.addVersion(of: item, reason: "new")
        let written = try XCTUnwrap(try rawCreatedAt().last)
        XCTAssertEqual(written, Date().timeIntervalSinceReferenceDate, accuracy: 5, "a converted store never goes back to 1970")
    }

    func testFailedConversionKeepsHistoryUsableAndRetriesNextLaunch() throws {
        let item = try seededEntry()
        let date = Date(timeIntervalSinceReferenceDate: 805_000_000)
        try sql("PRAGMA user_version = 0")
        try insertLegacyVersion(of: item.id, at: date, reason: "legacy")
        try sql("""
            CREATE TRIGGER reject_update BEFORE UPDATE ON transcript_versions
            BEGIN SELECT RAISE(ABORT, 'test failure'); END;
            """)

        do {
            let store = try XCTUnwrap(HistoryStore(url: url), "history still opens")
            XCTAssertEqual(try userVersion(), 0)
            XCTAssertEqual(try rawCreatedAt(), [date.timeIntervalSince1970], "rolled back untouched")
            XCTAssertEqual(store.versions(of: item.id).map(\.createdAt), [date])
            store.addVersion(of: item, reason: "during failure")
            let written = try XCTUnwrap(try rawCreatedAt().last)
            XCTAssertEqual(written, Date().timeIntervalSince1970, accuracy: 5, "kept in the old epoch until converted")
        }

        try sql("DROP TRIGGER reject_update")
        let store = try XCTUnwrap(HistoryStore(url: url))
        XCTAssertEqual(try userVersion(), 1)
        let versions = store.versions(of: item.id)
        XCTAssertEqual(versions.map(\.reason), ["during failure", "legacy"])
        XCTAssertEqual(versions[0].createdAt.timeIntervalSinceNow, 0, accuracy: 5)
        XCTAssertEqual(versions[1].createdAt, date)
    }
}
