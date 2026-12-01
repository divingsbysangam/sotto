import XCTest
@testable import Sotto

final class HelperIdleControllerTests: XCTestCase {
    func testFirstConnectionDisarmsLaunchTimer() {
        var idle = HelperIdleController()
        XCTAssertEqual(idle.start(), .arm)
        XCTAssertEqual(idle.connect(), .disarm)
    }
    func testWaitsForLastConnectionAndRequest() {
        var idle = HelperIdleController()
        XCTAssertEqual(idle.connect(), .none)
        XCTAssertEqual(idle.connect(), .none)
        XCTAssertEqual(idle.requestStarted(), .none)
        XCTAssertEqual(idle.disconnect(), .none)
        XCTAssertEqual(idle.disconnect(), .none)
        XCTAssertEqual(idle.requestEnded(), .arm)
        XCTAssertEqual(idle.connect(), .disarm)
        XCTAssertEqual(idle.disconnect(), .arm)
    }

    func testPressureRespectsConnections() {
        var idle = HelperIdleController()
        XCTAssertEqual(idle.pressure(.warning), .exit)
        _ = idle.connect()
        XCTAssertEqual(idle.pressure(.warning), .none)
        XCTAssertEqual(idle.pressure(.critical), .exit)
    }
}
