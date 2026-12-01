import Foundation
import CryptoKit
import XCTest
@testable import Sotto

final class ModelStorageMigrationTests: XCTestCase {
    private func setupRepos() throws -> (URL, URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let old = root.appendingPathComponent("old", isDirectory: true)
        let new = root.appendingPathComponent("new", isDirectory: true)
        try FileManager.default.createDirectory(at: old.appendingPathComponent("turbo"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: old.appendingPathComponent(".cache/huggingface/download/turbo"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: old.appendingPathComponent("medium"), withIntermediateDirectories: true)
        try Data("model".utf8).write(to: old.appendingPathComponent("turbo/weights"))
        try Data("metadata".utf8).write(to: old.appendingPathComponent(".cache/huggingface/download/turbo/weights.metadata"))
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return (root, old, new)
    }

    func testMovesOnlyModelAndMetadata() throws {
        let (_, old, new) = try setupRepos()
        let source = old.appendingPathComponent("turbo/weights")
        let modified = try source.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        XCTAssertEqual(try ModelStorageMigration.migrate(oldRepo: old, newRepo: new, variant: "turbo"), .moved)
        XCTAssertEqual(try new.appendingPathComponent("turbo/weights").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, modified)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent(".cache/huggingface/download/turbo/weights.metadata").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent("medium").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.appendingPathComponent("turbo").path))
        XCTAssertEqual(try ModelStorageMigration.migrate(oldRepo: old, newRepo: new, variant: "turbo"), .alreadyPresent)
    }

    func testMetadataFailureRollsBackModel() throws {
        let (_, old, new) = try setupRepos()
        var count = 0
        XCTAssertThrowsError(try ModelStorageMigration.migrate(oldRepo: old, newRepo: new, variant: "turbo") { source, destination in
            count += 1
            if count == 2 { throw CocoaError(.fileWriteNoPermission) }
            try ModelStorageMigration.renameOnVolume(source, destination)
        })
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent("turbo/weights").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent(".cache/huggingface/download/turbo/weights.metadata").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.appendingPathComponent("turbo").path))
    }

    func testTokenizerCopyPreservesOriginalAndDoesNotOverwriteDestination() throws {
        let (root, _, _) = try setupRepos()
        let source = root.appendingPathComponent("old-tokenizer")
        let destination = root.appendingPathComponent("new-tokenizer")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let files = try PinnedTokenizerStore.filenames.sorted().map { name in
            let bytes = Data(name.utf8)
            try bytes.write(to: source.appendingPathComponent(name))
            return PinnedTokenizerStore.Manifest.File(path: name, size: bytes.count,
                sha256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
        }
        let manifest = PinnedTokenizerStore.Manifest(repo: PinnedTokenizerStore.repository, revision: String(repeating: "a", count: 40), files: files)
        XCTAssertEqual(try ModelStorageMigration.copyTokenizer(oldFolder: source, newFolder: destination, manifest: manifest), .copied)
        XCTAssertTrue(PinnedTokenizerStore.isVerified(folder: source, manifest: manifest))
        XCTAssertTrue(PinnedTokenizerStore.isVerified(folder: destination, manifest: manifest))
        XCTAssertEqual(try ModelStorageMigration.copyTokenizer(oldFolder: source, newFolder: destination, manifest: manifest), .alreadyPresent)
    }
}
