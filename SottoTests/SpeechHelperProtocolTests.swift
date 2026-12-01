import XCTest
@testable import Sotto

final class SpeechHelperProtocolTests: XCTestCase {
    func testStatusAndErrorRoundTrip() throws {
        let snapshot = SpeechHelperStatus(build: "15", phase: "downloading", progress: 0.4,
                                          verified: false, canRetry: true, message: nil)
        let response = SpeechHelperResponse(status: snapshot, code: .modelUnavailable,
                                            message: "Speech model is unavailable.")
        XCTAssertEqual(try JSONDecoder().decode(SpeechHelperResponse.self, from: JSONEncoder().encode(response)), response)
    }
}
