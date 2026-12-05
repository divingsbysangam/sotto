import XCTest
@testable import Sotto

final class DashboardStatisticsIdentityTests: XCTestCase {
    func testSourceKeepsItsIdentityWhenWordCountsChangeItsRank() {
        let before = [
            AppUsage(appName: "Mail", wordCount: 4),
            AppUsage(appName: "Scratchpad", wordCount: 1)
        ]
        let after = [
            AppUsage(appName: "Scratchpad", wordCount: 6),
            AppUsage(appName: "Mail", wordCount: 4)
        ]

        XCTAssertEqual(before.map(\.id), ["Mail", "Scratchpad"])
        XCTAssertEqual(after.map(\.id), ["Scratchpad", "Mail"])
    }

    func testActivityKeepsItsDayIdentityWhenCountsChange() {
        let day = Date(timeIntervalSince1970: 1_728_000)
        let nextDay = Date(timeIntervalSince1970: 1_814_400)
        let empty = DailyActivity(date: day, wordCount: 0, transcriptCount: 0)
        let updated = DailyActivity(date: day, wordCount: 5, transcriptCount: 1)
        let next = DailyActivity(date: nextDay, wordCount: 5, transcriptCount: 1)

        XCTAssertEqual(empty.id, day)
        XCTAssertEqual(updated.id, empty.id)
        XCTAssertEqual(next.id, nextDay)
    }
}
