// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

final class GentleReminderTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testEveryReminderHasARealPainting() {
        for nudge in Nudge.all {
            let tableau = TableauCatalog.tableau(withID: nudge.paintingID)
            XCTAssertNotNil(tableau, nudge.paintingID)
            XCTAssertEqual(tableau?.retired, false, nudge.paintingID)
        }
        XCTAssertEqual(Set(Nudge.all.map(\.paintingID)).count, Nudge.all.count, "each reminder has its own painting")
    }

    func testPickNeverRepeatsTheLastLine() {
        var generator = SystemRandomNumberGenerator()
        for nudge in Nudge.all {
            for _ in 0..<50 {
                XCTAssertNotEqual(Nudge.pick(after: nudge.id, using: &generator).id, nudge.id)
            }
        }
    }

    func testUsualHourIsTheMostCommonHour() {
        let times = [date(1, 21), date(2, 21), date(3, 7), date(4, 21), date(5, 23)]
        XCTAssertEqual(GentleReminderPlan.usualHour(times, calendar: calendar), 21)
    }

    func testUsualHourWaitsForAHabit() {
        XCTAssertEqual(GentleReminderPlan.usualHour([date(1, 7)], calendar: calendar), GentleReminderPlan.defaultHour)
    }

    func testUsualHourKeepsQuietHours() {
        let times = (1...6).map { date($0, 23) }
        XCTAssertEqual(GentleReminderPlan.usualHour(times, calendar: calendar), GentleReminderPlan.latestHour)
    }

    func testFirstNudgeComesTwoDaysAfterTheLatestEntry() {
        // Written Tuesday Dec 15: the nudge is Thursday Dec 17 at 9 pm.
        let fire = GentleReminderPlan.nextFire(latestEntry: date(15, 9), lastNudge: nil, sent: 0, hour: 21,
                                               now: date(15, 10), calendar: calendar)
        XCTAssertEqual(fire, date(17, 21))
    }

    func testAnIgnoredNudgeBacksOffAWeek() {
        let fire = GentleReminderPlan.nextFire(latestEntry: date(15, 9), lastNudge: date(17, 21), sent: 1, hour: 21,
                                               now: date(18, 8), calendar: calendar)
        XCTAssertEqual(fire, date(24, 21))
    }

    func testSilentAfterTwoNudges() {
        XCTAssertNil(GentleReminderPlan.nextFire(latestEntry: date(1), lastNudge: date(10, 21), sent: 2, hour: 21,
                                                 now: date(11), calendar: calendar))
    }

    func testNoEntriesNoNudge() {
        XCTAssertNil(GentleReminderPlan.nextFire(latestEntry: nil, lastNudge: nil, sent: 0, hour: 21,
                                                 now: date(11), calendar: calendar))
    }

    func testAPastDateMovesToTheNextDay() {
        // Turned on late at night long after the last entry: the first nudge is tomorrow evening, not at once.
        let fire = GentleReminderPlan.nextFire(latestEntry: date(1, 9), lastNudge: nil, sent: 0, hour: 21,
                                               now: date(18, 22), calendar: calendar)
        XCTAssertEqual(fire, date(19, 21))
    }
}
