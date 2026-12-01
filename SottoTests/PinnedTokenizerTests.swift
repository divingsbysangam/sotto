import Foundation
import XCTest
import WhisperKit
@testable import Sotto

final class PinnedTokenizerTests: XCTestCase {
    func testManifestRejectsMissingAndUnpinnedFiles() throws {
        XCTAssertThrowsError(try PinnedTokenizerStore.manifest(at: nil))
        let manifest = try PinnedTokenizerStore.manifest(at: Bundle.main.url(forResource: "tokenizer-manifest", withExtension: "json"))
        XCTAssertFalse(PinnedTokenizerStore.isVerified(folder: FileManager.default.temporaryDirectory, manifest: manifest))
    }

    func testLocalTokenizerParityOnPinnedFixture() async throws {
        guard let path = ProcessInfo.processInfo.environment["SOTTO_TEST_TOKENIZER_DIR"], !path.isEmpty else {
            throw XCTSkip("Pinned tokenizer fixture is not supplied")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let manifest = try PinnedTokenizerStore.manifest(at: Bundle.main.url(forResource: "tokenizer-manifest", withExtension: "json"))
        XCTAssertTrue(PinnedTokenizerStore.isVerified(folder: folder, manifest: manifest))
        let wrapper = try await AutoTokenizerWrapper.from(modelFolder: folder)
        let local = try LocalWhisperTokenizer(wrapper)
        let original = try await ModelUtilities.loadTokenizer(for: .largev3, tokenizerFolder: folder)
        XCTAssertEqual(local.specialTokens.endToken, original.specialTokens.endToken)
        XCTAssertEqual(local.allLanguageTokens, original.allLanguageTokens)
        for text in ["Hello, world!", "¿Dónde está el café?", "こんにちは世界", "हिंदी भाषा"] {
            let tokens = original.encode(text: text)
            XCTAssertEqual(local.encode(text: text), tokens)
            XCTAssertEqual(local.decode(tokens: tokens), original.decode(tokens: tokens))
            let expected = original.splitToWordTokens(tokenIds: tokens)
            let actual = local.splitToWordTokens(tokenIds: tokens)
            XCTAssertEqual(actual.words, expected.words)
            XCTAssertEqual(actual.wordTokens, expected.wordTokens)
        }
    }
}
