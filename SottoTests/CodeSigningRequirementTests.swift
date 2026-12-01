import XCTest
@testable import Sotto

final class CodeSigningRequirementTests: XCTestCase {
    func testTeamAndLeafRequirementsFailClosed() {
        XCTAssertNil(CodeSigningRequirement.make(identifier: "com.example.app", team: "TEAM123", leafSHA1: nil))
        let hash = String(repeating: "A", count: 40)
        XCTAssertEqual(CodeSigningRequirement.make(identifier: "com.example.app", team: "TEAM123", leafSHA1: hash),
                       "certificate leaf = H\"\(hash)\" and identifier \"com.example.app\"")
        XCTAssertEqual(CodeSigningRequirement.make(identifier: "com.example.app", team: nil, leafSHA1: hash),
                       "certificate leaf = H\"\(hash)\" and identifier \"com.example.app\"")
        XCTAssertNil(CodeSigningRequirement.make(identifier: "com.example.app", team: nil, leafSHA1: nil))
        XCTAssertNil(CodeSigningRequirement.make(identifier: "bad\"identifier", team: nil, leafSHA1: hash))
    }
}
