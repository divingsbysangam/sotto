import XCTest
@testable import Sotto

final class SpeechRequestOptionsTests: XCTestCase {
    func testTranslationFromEnglishUsesLanguageDetection() throws {
        let request = SpeechRequestOptions(languageMode: .english, languages: [], vocabulary: ["Sotto"])
        XCTAssertNil(request.languageForTranslation("en", translate: true))
        XCTAssertEqual(request.languageForTranslation("en", translate: false), "en")
        XCTAssertEqual(try JSONDecoder().decode(SpeechRequestOptions.self, from: JSONEncoder().encode(request)), request)
    }

    func testPreviewUsesSingleChosenLanguageButDetectsMixedLanguages() {
        let one = SpeechRequestOptions(languageMode: .chosen, languages: ["es"], vocabulary: [])
        let several = SpeechRequestOptions(languageMode: .chosen, languages: ["en", "es"], vocabulary: [])
        XCTAssertEqual(one.previewLanguage, "es")
        XCTAssertNil(several.previewLanguage)
    }
}
