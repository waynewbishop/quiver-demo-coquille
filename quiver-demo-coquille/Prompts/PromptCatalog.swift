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

import Foundation

/// Loads the bundled prompts and chooses one by whole local calendar day.
nonisolated enum PromptCatalog {

    /// A usable prompt when the bundled resource cannot be read.
    static let fallback = WritingPrompt(
        id: "daily-life-today",
        text: "What did you do today?",
        level: "A1",
        topic: "Daily life",
        lesson: "Your day"
    )

    /// Decodes prompts in their authored order, falling back when the data is unusable.
    static func decode(_ data: Data) -> [WritingPrompt] {
        guard let prompts = try? JSONDecoder().decode([WritingPrompt].self, from: data), !prompts.isEmpty else {
            return [fallback]
        }
        return prompts
    }

    /// The main bundle's prompts, decoded once per process.
    private static let mainBundled = load(from: .main)

    /// Loads the prompt list from a target's own bundle, reusing the decoded main bundle.
    static func bundled(in bundle: Bundle = .main) -> [WritingPrompt] {
        bundle == .main ? mainBundled : load(from: bundle)
    }

    /// Reads and decodes `fr.prompts.json` from `bundle`, falling back when it can't be read.
    private static func load(from bundle: Bundle) -> [WritingPrompt] {
        guard let url = bundle.url(forResource: "fr.prompts", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return [fallback]
        }
        return decode(data)
    }

    /// Returns the prompt with a stable catalog ID, or `nil` for an unknown ID.
    static func prompt(withID id: String, in bundle: Bundle = .main) -> WritingPrompt? {
        bundled(in: bundle).first { $0.id == id }
    }

    /// Chooses the bundled prompt for a local calendar day.
    static func prompt(on date: Date = .now, calendar: Calendar = .current, in bundle: Bundle = .main) -> WritingPrompt {
        prompt(on: date, calendar: calendar, from: bundled(in: bundle))
    }

    /// Chooses from `prompts`: a holiday's own prompt on its day, otherwise the daily rotation.
    /// Holiday prompts never join the rotation, so adding one leaves every other day unchanged.
    static func prompt(on date: Date, calendar: Calendar, from prompts: [WritingPrompt]) -> WritingPrompt {
        if let holiday = prompts.first(where: { isHoliday($0, on: date, calendar: calendar) }) {
            return holiday
        }
        return rotation(on: date, calendar: calendar, from: prompts.filter { $0.holiday == nil })
    }

    /// Whether `date`'s local day is `prompt`'s holiday.
    static func isHoliday(_ prompt: WritingPrompt, on date: Date, calendar: Calendar) -> Bool {
        guard let holiday = prompt.holiday else { return false }
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = day.year, let month = day.month, let dayOfMonth = day.day else { return false }
        if holiday == "easter" {
            let easter = easterSunday(year: year)
            return easter.month == month && easter.day == dayOfMonth
        }
        let parts = holiday.split(separator: "-").compactMap { Int($0) }
        return parts.count == 2 && parts[0] == month && parts[1] == dayOfMonth
    }

    /// Western (Gregorian) Easter Sunday for `year`, by the anonymous Gregorian algorithm.
    static func easterSunday(year: Int) -> (month: Int, day: Int) {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return (month, day)
    }

    /// Chooses from `prompts` using calendar-day arithmetic, including across DST changes.
    /// The choice looks random but holds all day, and each round of the list uses every prompt once.
    private static func rotation(on date: Date, calendar: Calendar, from prompts: [WritingPrompt]) -> WritingPrompt {
        guard !prompts.isEmpty,
              let reference = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)),
              let days = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: reference),
                to: calendar.startOfDay(for: date)
              ).day else {
            return fallback
        }
        let remainder = days % prompts.count
        let position = remainder < 0 ? remainder + prompts.count : remainder
        let round = (days - position) / prompts.count
        var order = shuffledIndices(count: prompts.count, round: round)
        // One round's last prompt mustn't open the next round, or a day would repeat.
        if prompts.count > 2, order[0] == shuffledIndices(count: prompts.count, round: round - 1).last {
            order.swapAt(0, 1)
        }
        return prompts[order[position]]
    }

    /// The prompt order for one round of the list, the same every time for that round.
    private static func shuffledIndices(count: Int, round: Int) -> [Int] {
        var generator = RoundGenerator(state: UInt64(truncatingIfNeeded: round))
        return Array(0..<count).shuffled(using: &generator)
    }

    /// A seeded SplitMix64 generator, so the app and its widget agree without shared storage.
    private struct RoundGenerator: RandomNumberGenerator {
        var state: UInt64

        /// Returns the next value in the seeded sequence.
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
