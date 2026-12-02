// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import XCTest
@testable import quiver_demo_coquille

/// Covers the journal's month of paintings.
@MainActor
final class MonthMosaicTests: XCTestCase {

    private let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return calendar
    }()

    /// Noon on a November 2026 day in Paris.
    private func november(_ day: Int) throws -> Date {
        try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 12)))
    }

    /// An entry on a November day, with a painting line when `painting` is given, its
    /// file created `minute` minutes after midnight.
    private func entry(_ day: Int, _ painting: String?, name: String? = nil, minute: Int = 0) throws -> Journal.Entry {
        let text = (painting.map { "//: tableau \($0)\n" } ?? "") + "Bonjour."
        let created = try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 11, day: day, minute: minute)))
        return Journal.Entry(url: URL(filePath: "/tmp/2026-11-\(day)\(name ?? "").txt"), date: try november(day),
                             modified: try november(day), title: nil, text: text, created: created)
    }

    /// The summary of November 2026 seen from the 16th.
    private func summary(_ entries: [Journal.Entry]) throws -> MonthSummary {
        MonthSummary(entries: entries, month: try november(10), today: try november(16), calendar: paris)
    }

    /// November 2026 starts on a Sunday, so a Monday-first grid starts with six blanks.
    func testMonthStartsOnMonday() throws {
        let month = try summary([])
        XCTAssertEqual(month.leadingBlanks, 6)
        XCTAssertEqual(month.days.count, 30)
        XCTAssertEqual(month.frenchTitle(calendar: paris), "Novembre 2026")
    }

    /// Days show their painting, a dot without one, and nothing without an entry; later days are future.
    func testDays() throws {
        let month = try summary([try entry(2, "Le thé du matin"), try entry(8, nil), try entry(16, "Le parc")])
        XCTAssertEqual(month.days[1].tableau?.id, "le-the-du-matin")
        XCTAssertEqual(month.days[7].entries.count, 1)
        XCTAssertNil(month.days[7].tableau)
        XCTAssertTrue(month.days[2].entries.isEmpty)
        XCTAssertFalse(month.days[15].isFuture)
        XCTAssertTrue(month.days[16].isFuture)
    }

    /// Two entries on one day: the day shows the first painting, and lists both.
    func testADayShowsItsFirstPainting() throws {
        let month = try summary([try entry(5, nil, name: "a", minute: 10), try entry(5, "La pluie", name: "b", minute: 20)])
        XCTAssertEqual(month.days[4].tableau?.id, "la-pluie")
        XCTAssertEqual(month.days[4].entries.map(\.url.lastPathComponent), ["2026-11-5a.txt", "2026-11-5b.txt"])
        XCTAssertEqual(month.entryCount, 2)
    }

    /// A day's entries are listed in the order their files were created, whatever their names.
    func testADayListsItsEntriesInTheOrderWritten() throws {
        let month = try summary([
            try entry(18, "Les deux coureuses", name: " Course", minute: 605),
            try entry(18, nil, name: " (3)", minute: 1270),
            try entry(18, "Au bord de l’eau", name: " Lac", minute: 580),
        ])
        let day = month.days[17]
        XCTAssertEqual(day.entries.map(\.url.lastPathComponent),
                       ["2026-11-18 Lac.txt", "2026-11-18 Course.txt", "2026-11-18 (3).txt"])
        XCTAssertEqual(day.tableau?.id, "au-bord-de-l-eau")
        XCTAssertEqual(day.entries.map(\.preview), ["Bonjour.", "Bonjour.", "Bonjour."])
    }

    /// Every entry's painting counts and gives its word, not just each day's first.
    func testSeveralPaintingsInADayAllCount() throws {
        let month = try summary([
            try entry(18, "Au bord de l’eau", name: "a", minute: 1),
            try entry(18, "Les deux coureuses", name: "b", minute: 2),
            try entry(18, nil, name: "c", minute: 3),
        ])
        XCTAssertEqual(month.countsLine, "3 entries · 2 with a painting")
        XCTAssertEqual(month.words.map(\.word), ["l’eau", "ensemble"])
    }

    /// The counts line, the words once each in date order, and entries from other months left out.
    func testCountsAndWords() throws {
        let october = Journal.Entry(url: URL(filePath: "/tmp/2026-10-30.txt"),
                                    date: try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 12))),
                                    modified: .now, title: nil, text: "//: tableau La neige\nBonjour.")
        let month = try summary([
            try entry(9, "Le parc"), try entry(3, "Le marché"), try entry(12, "Le parc"), try entry(8, nil), october,
        ])
        XCTAssertEqual(month.countsLine, "4 entries · 3 with a painting")
        XCTAssertEqual(month.words.map(\.word), ["le marché", "le parc"])
    }

    /// A painting's word counts as written only when its own entry has it; the painting alone doesn't.
    func testWordsAreWrittenOnlyWhenInTheEntry() throws {
        let written = Journal.Entry(url: URL(filePath: "/tmp/2026-11-3.txt"), date: try november(3),
                                    modified: try november(3), title: nil,
                                    text: "//: tableau Le parc\nJe marche dans le parc.")
        let month = try summary([written, try entry(9, "Le marché")])
        XCTAssertEqual(month.words, [
            MonthSummary.PaintingWord(word: "le parc", isWritten: true),
            MonthSummary.PaintingWord(word: "le marché", isWritten: false),
        ])
    }

    /// A word repeated across the month is written when any of its entries has it.
    func testARepeatedWordIsWrittenIfAnyEntryHasIt() throws {
        let written = Journal.Entry(url: URL(filePath: "/tmp/2026-11-12.txt"), date: try november(12),
                                    modified: try november(12), title: nil,
                                    text: "//: tableau Le parc\nLe parc est calme.")
        let month = try summary([try entry(9, "Le parc"), written])
        XCTAssertEqual(month.words, [MonthSummary.PaintingWord(word: "le parc", isWritten: true)])
    }

    /// The match is exact: capitals and the apostrophe's shape don't matter; accents,
    /// plurals, longer words and notes do.
    func testWritesMatchesTheExactWord() {
        XCTAssertTrue(MonthSummary.writes("la joie", in: "Quelle joie !"))
        XCTAssertTrue(MonthSummary.writes("la joie", in: "Joie et soleil."))
        XCTAssertTrue(MonthSummary.writes("l’eau", in: "Je bois de l'eau."))
        XCTAssertTrue(MonthSummary.writes("l’eau", in: "L’eau est froide."))
        XCTAssertTrue(MonthSummary.writes("le pont suspendu", in: "Le pont suspendu bouge."))
        XCTAssertTrue(MonthSummary.writes("Noël", in: "Joyeux noël."))
        XCTAssertFalse(MonthSummary.writes("la voiture", in: "Deux voitures."))
        XCTAssertFalse(MonthSummary.writes("le parc", in: "Les parcs sont grands."))
        XCTAssertFalse(MonthSummary.writes("le basket", in: "Le basket-ball."))
        XCTAssertFalse(MonthSummary.writes("le thé", in: "Le the est chaud."))
        XCTAssertFalse(MonthSummary.writes("la joie", in: "Je suis joyeux."))
        XCTAssertFalse(MonthSummary.writes("le parc", in: "//: tableau Le parc\nBonjour."))
        XCTAssertFalse(MonthSummary.writes("le parc", in: "Bonjour. /* le parc */"))
    }

    /// The entry's title counts too, in any capitals, and only with the exact word.
    func testWritesSearchesTheTitle() {
        XCTAssertTrue(MonthSummary.writes("la voiture", in: "Bonjour.", title: "La Voiture Rouge"))
        XCTAssertTrue(MonthSummary.writes("la voiture", in: "Bonjour.", title: "VOITURE"))
        XCTAssertFalse(MonthSummary.writes("la voiture", in: "Bonjour.", title: "Les voitures"))
        XCTAssertFalse(MonthSummary.writes("la voiture", in: "Bonjour.", title: nil))
    }

    /// A title with the word makes the month's chip written.
    func testATitleMakesTheWordWritten() throws {
        let titled = Journal.Entry(url: URL(filePath: "/tmp/2026-11-4 Au parc.txt"), date: try november(4),
                                   modified: try november(4), title: "Au parc",
                                   text: "//: tableau Le parc\nBonjour.")
        let month = try summary([titled])
        XCTAssertEqual(month.words, [MonthSummary.PaintingWord(word: "le parc", isWritten: true)])
    }

    /// The calendar runs from the oldest entry's month to this month, or further to a future-dated entry.
    func testMonthRange() throws {
        let month = { (year: Int, number: Int) in
            try XCTUnwrap(self.paris.date(from: DateComponents(year: year, month: number, day: 1)))
        }
        let today = try november(16)
        let august = Journal.Entry(url: URL(filePath: "/tmp/a.txt"), date: try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 8, day: 20, hour: 12))),
                                   modified: today, title: nil, text: "Bonjour.")
        let christmas = Journal.Entry(url: URL(filePath: "/tmp/c.txt"), date: try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))),
                                      modified: today, title: nil, text: "Joyeux Noël.")

        XCTAssertEqual(MonthSummary.monthRange(of: [], today: today, calendar: paris), try month(2026, 11)...month(2026, 11))
        XCTAssertEqual(MonthSummary.monthRange(of: [august, try entry(3, nil)], today: today, calendar: paris),
                       try month(2026, 8)...month(2026, 11))
        XCTAssertEqual(MonthSummary.monthRange(of: [august, christmas], today: today, calendar: paris),
                       try month(2026, 8)...month(2026, 12))
    }
}
