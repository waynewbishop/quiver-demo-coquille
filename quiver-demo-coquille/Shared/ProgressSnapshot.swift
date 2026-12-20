// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The small summary of the learner's progress that the widgets show.
///
/// The widgets can't open the journal or the stats file, which live in the app's own
/// container, so the app writes this snapshot into the shared App Group whenever something
/// changes, and the widgets only read it. It stays on the device.
nonisolated struct ProgressSnapshot: Codable, Equatable, Sendable {

    /// When the app wrote it.
    var updated: Date
    /// Day key ("2026-12-17") → French words written that day, notes and date headings left
    /// out. The last 28 days.
    var wordsByDay: [String: Int]
    /// Day keys with at least one checked sentence, from `LearnerStats.days`, back to
    /// `windowStart`. The widget works out the streak from these for the day it shows,
    /// so the streak ends at midnight even when the app hasn't run.
    var checkedDays: Set<String>
    /// The first day key in `checkedDays`' window.
    var windowStart: String
    /// The streak that ended on the day before `windowStart`, for a run longer than the window.
    var streakBeforeWindow: Int
    /// Whether the learner has Coquille Pro. Without it, the Pro details below stay empty,
    /// so the widget never holds what it can't show.
    var hasPro: Bool
    /// The words the learner corrects most often, most often first. Empty without Pro.
    var trickyWords: [TrickyWord] = []
    /// Day key → mistake kind's name → fixes that day, the last 14 days. Empty without Pro.
    var fixesByDay: [String: [String: Int]] = [:]

    /// One word the learner keeps getting wrong.
    struct TrickyWord: Codable, Equatable, Sendable {
        let word: String
        let times: Int
    }

    /// The kind of mistake that came up most in a week.
    struct WeakSpot: Equatable, Sendable {
        /// The issue kind's short French name, as in "Accents" or "Orthographe".
        let label: String
        let count: Int
    }

    /// How many days the checked-days window keeps.
    static let checkedWindow = 60

    // MARK: - Reading the days

    /// French words written over the seven days ending on `date`.
    func wordsThisWeek(asOf date: Date, calendar: Calendar = .current) -> Int {
        lastDays(7, endingOn: date, calendar: calendar).reduce(0) { $0 + $1.words }
    }

    /// The `count` days ending on `date`, oldest first, each with its words.
    /// The last `count` days, oldest first, with their words and whether the learner wrote
    /// that day. A day counts as written when it has saved words or a checked sentence,
    /// the same days the streak counts, so the bars and the streak never disagree.
    func lastDays(_ count: Int, endingOn date: Date, calendar: Calendar = .current) -> [(date: Date, words: Int, wrote: Bool)] {
        let today = calendar.startOfDay(for: date)
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key = Self.dayKey(for: day, calendar: calendar)
            let words = wordsByDay[key] ?? 0
            return (day, words, words > 0 || checkedDays.contains(key))
        }
    }

    /// Whether the learner has written French on `date`'s day.
    func wroteOn(_ date: Date, calendar: Calendar = .current) -> Bool {
        (wordsByDay[Self.dayKey(for: date, calendar: calendar)] ?? 0) > 0
    }

    /// Days in a row with a checked sentence, ending on `date`'s day, or the day before
    /// so a streak isn't lost before the learner writes, as `LearnerStats.streak` counts it.
    func streak(asOf date: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: date)
        if !checkedDays.contains(Self.dayKey(for: day, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while true {
            let key = Self.dayKey(for: day, calendar: calendar)
            if key < windowStart {
                return count + streakBeforeWindow
            }
            guard checkedDays.contains(key) else { return count }
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return count }
            day = previous
        }
    }

    /// The kind of mistake fixed most in the seven days ending on `date`'s day, or `nil` with none.
    func weakSpot(asOf date: Date, calendar: Calendar = .current) -> WeakSpot? {
        var counts: [String: Int] = [:]
        for (day, _, _) in lastDays(7, endingOn: date, calendar: calendar) {
            for (label, count) in fixesByDay[Self.dayKey(for: day, calendar: calendar)] ?? [:] {
                counts[label, default: 0] += count
            }
        }
        guard let top = counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first else { return nil }
        return WeakSpot(label: top.key, count: top.value)
    }

    /// The snapshot without its time stamp, to tell whether anything really changed.
    var withoutDate: ProgressSnapshot {
        var copy = self
        copy.updated = .distantPast
        return copy
    }

    /// Returns the calendar day of `date` as "yyyy-MM-dd", as `LearnerStats.dayKey` does.
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: - The shared file

    /// The App Group that the app and the widget extension share.
    static let appGroup = "group.com.waynebishop.coquille"

    /// The snapshot's file in the App Group's container, or `nil` without the entitlement.
    static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "progress.json")
    }

    /// Reads the saved snapshot, or `nil` before the app's first write.
    static func read(from url: URL? = fileURL) -> ProgressSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(Self.self, from: data)
    }

    /// Writes the snapshot, replacing the old one in one step.
    func write(to url: URL? = Self.fileURL) throws {
        guard let url else { return }
        try Self.encoder.encode(self).write(to: url, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A sample week for the widget gallery and previews.
    static let sample: ProgressSnapshot = {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let words = [73, 73, 83, 78, 0, 78, 0]
        var byDay: [String: Int] = [:]
        var checked: Set<String> = []
        for (offset, count) in words.reversed().enumerated() where count > 0 {
            if let day = calendar.date(byAdding: .day, value: -offset, to: today) {
                byDay[dayKey(for: day, calendar: calendar)] = count
                if offset <= 4 { checked.insert(dayKey(for: day, calendar: calendar)) }
            }
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let start = calendar.date(byAdding: .day, value: -(checkedWindow - 1), to: today) ?? today
        return ProgressSnapshot(
            updated: .now, wordsByDay: byDay, checkedDays: checked, windowStart: dayKey(for: start, calendar: calendar),
            streakBeforeWindow: 0, hasPro: true,
            trickyWords: [TrickyWord(word: "à cause de", times: 3)],
            fixesByDay: [dayKey(for: yesterday, calendar: calendar): ["Accents": 4]]
        )
    }()
}
