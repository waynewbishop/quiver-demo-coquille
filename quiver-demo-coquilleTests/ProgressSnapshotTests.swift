// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

@MainActor
final class ProgressSnapshotTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func date(_ day: Int, month: Int = 12, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func entry(_ text: String, on day: Int, month: Int = 12) -> Journal.Entry {
        Journal.Entry(url: URL(filePath: "/tmp/\(month)-\(day)-\(text.count).txt"), date: date(day, month: month, hour: 9),
                      modified: date(day, month: month, hour: 9), title: nil, text: text)
    }

    /// Stats with a checked sentence on each of `days` in December.
    private func stats(checkedOn days: [Int]) -> LearnerStats {
        var stats = LearnerStats()
        for day in days {
            stats.days[LearnerStats.dayKey(for: date(day), calendar: calendar)] = LearnerStats.Day(checked: ["Il fait beau."])
        }
        return stats
    }

    func testWordCountLeavesOutNotes() {
        let text = """
        // a note in English
        Ce matin, je fais une promenade facile. //: check
        /* a block
        of notes */
        """
        XCTAssertEqual(ProgressPublisher.frenchWords(in: text), 7)
    }

    // The heading Coquille writes on a new entry isn't the learner's French (Codex audit, Dec 17).
    func testWordCountLeavesOutTheDateHeading() {
        XCTAssertEqual(ProgressPublisher.frenchWords(in: "Jeudi 17 décembre 2026\nIl pleut."), 2)
        XCTAssertEqual(ProgressPublisher.frenchWords(in: "Jeudi 17 décembre 2026"), 0)
        XCTAssertEqual(ProgressPublisher.frenchWords(in: "Vendredi 1er janvier 2027"), 0)
        // Only the generated heading is left out, not the learner's own line (Codex audit, Dec 17).
        XCTAssertEqual(ProgressPublisher.frenchWords(in: "Lundi 3 amis sont venus"), 4)
    }

    // The widget works the streak out for the day it shows, so it ends at midnight
    // without the app republishing (Codex audit, Dec 17).
    func testStreakExpiresWithoutARepublish() {
        let snapshot = ProgressPublisher.makeSnapshot(stats: stats(checkedOn: [16, 17]), entries: [], hasPro: false,
                                                      now: date(17), calendar: calendar)
        XCTAssertEqual(snapshot.streak(asOf: date(17), calendar: calendar), 2)
        XCTAssertEqual(snapshot.streak(asOf: date(18), calendar: calendar), 2, "Kept until the learner has had a day to write")
        XCTAssertEqual(snapshot.streak(asOf: date(19), calendar: calendar), 0)
    }

    // A run longer than the checked-days window carries on from before it.
    func testStreakLongerThanTheWindow() {
        var long = LearnerStats()
        for offset in 0..<70 {
            let day = calendar.date(byAdding: .day, value: -offset, to: date(17))!
            long.days[LearnerStats.dayKey(for: day, calendar: calendar)] = LearnerStats.Day(checked: ["Oui."])
        }
        let snapshot = ProgressPublisher.makeSnapshot(stats: long, entries: [], hasPro: false, now: date(17), calendar: calendar)
        XCTAssertEqual(snapshot.streak(asOf: date(17), calendar: calendar), long.streak(asOf: date(17), calendar: calendar))
    }

    func testSnapshotSumsTheWeekByDay() {
        let entries = [entry("Il fait beau.", on: 17), entry("Il pleut.", on: 17), entry("J'aime le thé.", on: 15),
                       entry("Trop vieux.", on: 1, month: 11)]
        let snapshot = ProgressPublisher.makeSnapshot(stats: LearnerStats(), entries: entries, hasPro: true,
                                                      now: date(17), calendar: calendar)
        XCTAssertEqual(snapshot.wordsByDay["2026-12-17"], 5)
        XCTAssertEqual(snapshot.wordsByDay["2026-12-15"], 4)
        XCTAssertNil(snapshot.wordsByDay["2026-11-01"], "Older than four weeks")
        XCTAssertEqual(snapshot.wordsThisWeek(asOf: date(17), calendar: calendar), 9)
        XCTAssertTrue(snapshot.wroteOn(date(17), calendar: calendar))
        XCTAssertFalse(snapshot.wroteOn(date(16), calendar: calendar))
    }

    func testFreeSnapshotHoldsNoProDetail() {
        var stats = LearnerStats()
        stats.correctedWords = ["fromage": 3]
        let snapshot = ProgressPublisher.makeSnapshot(stats: stats, entries: [], hasPro: false,
                                                      now: date(17), calendar: calendar)
        XCTAssertTrue(snapshot.trickyWords.isEmpty)
        XCTAssertTrue(snapshot.fixesByDay.isEmpty)
        XCTAssertNil(snapshot.weakSpot(asOf: date(17), calendar: calendar))

        let pro = ProgressPublisher.makeSnapshot(stats: stats, entries: [], hasPro: true,
                                                 now: date(17), calendar: calendar)
        XCTAssertEqual(pro.trickyWords.first?.word, "fromage")
        XCTAssertEqual(pro.trickyWords.first?.times, 3)
    }

    func testSnapshotRoundTripsAndPublishesOnlyOnChange() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "progress-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }

        ProgressPublisher.publish(stats: LearnerStats(), entries: [entry("Il fait beau.", on: 17)], hasPro: false,
                                  now: date(17), calendar: calendar, fileURL: url)
        let first = try XCTUnwrap(ProgressSnapshot.read(from: url))
        XCTAssertEqual(first.wordsByDay["2026-12-17"], 3)

        // Same content an hour later: the file keeps its first time stamp.
        ProgressPublisher.publish(stats: LearnerStats(), entries: [entry("Il fait beau.", on: 17)], hasPro: false,
                                  now: date(17, hour: 13), calendar: calendar, fileURL: url)
        XCTAssertEqual(ProgressSnapshot.read(from: url)?.updated, first.updated)
    }

    func testSampleShowsAWeek() {
        XCTAssertGreaterThan(ProgressSnapshot.sample.wordsThisWeek(asOf: .now), 0)
    }
}
