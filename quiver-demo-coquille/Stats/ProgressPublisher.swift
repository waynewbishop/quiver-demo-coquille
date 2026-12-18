// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import WidgetKit

/// Builds the progress widgets' snapshot from the journal and the stats, and writes it to
/// the App Group only when something changed, since WidgetKit budgets reloads.
@MainActor
enum ProgressPublisher {

    /// The widget kind to reload, matching `ProgressWidget.kind` in the extension.
    static let widgetKind = "com.waynebishop.coquille.progress"

    /// How many days of words the snapshot keeps.
    static let dayWindow = 28

    /// Writes a new snapshot if it differs from the saved one, then reloads the widget.
    static func publish(stats: LearnerStats, entries: [Journal.Entry], hasPro: Bool,
                        now: Date = .now, calendar: Calendar = .current, fileURL: URL? = ProgressSnapshot.fileURL) {
        let snapshot = makeSnapshot(stats: stats, entries: entries, hasPro: hasPro, now: now, calendar: calendar)
        guard snapshot.withoutDate != ProgressSnapshot.read(from: fileURL)?.withoutDate else { return }
        do {
            try snapshot.write(to: fileURL)
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        } catch {
            // A failed write keeps the last snapshot; the next change tries again.
        }
    }

    /// The snapshot for `now`: four weeks of words, the dated checked days the streak is
    /// worked out from and, with Pro only, the tricky words and two weeks of fixes.
    ///
    /// The widget derives the streak and the weak spot for the day it shows, so neither
    /// goes stale after midnight while the app isn't running.
    static func makeSnapshot(stats: LearnerStats, entries: [Journal.Entry], hasPro: Bool,
                             now: Date, calendar: Calendar = .current) -> ProgressSnapshot {
        let today = calendar.startOfDay(for: now)
        let key = { (date: Date) in LearnerStats.dayKey(for: date, calendar: calendar) }
        let day = { (offset: Int) in calendar.date(byAdding: .day, value: offset, to: today) ?? today }

        let wordsStart = key(day(-(dayWindow - 1)))
        let todayKey = key(today)
        var words: [String: Int] = [:]
        for entry in entries {
            let entryKey = key(entry.date)
            guard entryKey >= wordsStart, entryKey <= todayKey else { continue }
            let count = frenchWords(in: entry.text)
            if count > 0 {
                words[entryKey, default: 0] += count
            }
        }

        let windowStart = key(day(-(ProgressSnapshot.checkedWindow - 1)))
        let checked = Set(stats.days.filter { $0.key >= windowStart && $0.key <= todayKey && !$0.value.checked.isEmpty }.keys)
        var before = 0
        var earlier = day(-ProgressSnapshot.checkedWindow)
        while !(stats.days[key(earlier)]?.checked.isEmpty ?? true) {
            before += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: earlier) else { break }
            earlier = previous
        }

        return ProgressSnapshot(
            updated: now,
            wordsByDay: words,
            checkedDays: checked,
            windowStart: windowStart,
            streakBeforeWindow: before,
            hasPro: hasPro,
            trickyWords: hasPro ? trickyWords(in: stats) : [],
            fixesByDay: hasPro ? fixesByDay(in: stats, since: key(day(-13)), calendar: calendar) : [:]
        )
    }

    /// The French words the learner wrote in an entry, counted the way the checker reads
    /// it: notes, `//:` markers, `/* */` blocks and the generated date heading left out.
    static func frenchWords(in text: String) -> Int {
        Notes.masked(text)
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !isGeneratedHeading($0.trimmingCharacters(in: .whitespaces)) }
            .reduce(0) { $0 + FrenchTokenizer.tokens(in: String($1)).count }
    }

    /// The French months as a new entry's heading writes them.
    private static let frenchMonths = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    /// Whether a line is exactly the date heading Coquille writes on a new entry, as in
    /// "Jeudi 17 décembre 2026" or "Vendredi 1er janvier 2027". A learner's own line that
    /// starts with a weekday, such as "Lundi 3 amis sont venus", still counts.
    static func isGeneratedHeading(_ line: String) -> Bool {
        let parts = line.split(separator: " ").map(String.init)
        guard parts.count == 4, Journal.frenchWeekdays.contains(parts[0]),
              parts[1] == "1er" || (Int(parts[1]).map { (1...31).contains($0) } ?? false),
              frenchMonths.contains(parts[2]),
              parts[3].count == 4, Int(parts[3]) != nil else { return false }
        return true
    }

    /// The top five tricky words, with how often each was corrected.
    static func trickyWords(in stats: LearnerStats) -> [ProgressSnapshot.TrickyWord] {
        stats.trickyWords.prefix(5).map { word in
            ProgressSnapshot.TrickyWord(word: word, times: stats.correctedWords[word] ?? 0)
        }
    }

    /// Day key → mistake kind's name → fixes that day, from `since` on.
    static func fixesByDay(in stats: LearnerStats, since start: String, calendar: Calendar) -> [String: [String: Int]] {
        var result: [String: [String: Int]] = [:]
        for correction in stats.corrections {
            let day = LearnerStats.dayKey(for: correction.date, calendar: calendar)
            guard day >= start, let kind = IssueKind(rawValue: correction.kind) else { continue }
            result[day, default: [:]][kind.displayName, default: 0] += 1
        }
        return result
    }
}

/// Publishes the widgets' snapshot when the journal, the stats or Pro change, and when the
/// app goes to the background as a backstop.
struct ProgressPublishing: ViewModifier {
    let stats: StatsStore
    let journal: Journal
    let proStore: ProStore
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: journal.entries, initial: true) { publish() }
            .onChange(of: stats.stats) { publish() }
            .onChange(of: proStore.hasPro) { publish() }
            .onChange(of: scenePhase) {
                if scenePhase == .background { publish() }
            }
    }

    private func publish() {
        ProgressPublisher.publish(stats: stats.stats, entries: journal.entries, hasPro: proStore.hasPro)
    }
}
