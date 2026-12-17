// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// Splits French text into words, keeping each word's position for underlining.
nonisolated enum FrenchTokenizer {

    /// Words that end in an apostrophe when elided before a vowel, such as l'école.
    /// Other apostrophes stay inside the word, as in aujourd'hui.
    static let elisionPrefixes: Set<String> = [
        "l", "d", "j", "m", "t", "s", "n", "c", "qu", "jusqu", "lorsqu", "puisqu", "quoiqu"
    ]

    /// Returns the words of `text` in order, each with its offset and trailing gap.
    ///
    /// - Complexity: O(n) in the number of characters.
    static func tokens(in text: String) -> [Token] {
        let characters = Array(text)
        var spans: [(start: Int, end: Int)] = []
        var start: Int?
        var index = 0

        while index < characters.count {
            let character = characters[index]
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            let nextIsLetter = next?.isLetter ?? false

            if character.isLetter {
                if start == nil { start = index }
            } else if start != nil, character == "-", nextIsLetter {
                // A hyphen inside a word, as in grand-mère, keeps the word whole.
            } else if let wordStart = start, character == "'" || character == "’" {
                let prefix = normalize(String(characters[wordStart..<index]))
                if elisionPrefixes.contains(prefix) {
                    // Elision: the apostrophe closes this word, as in l' + école.
                    spans.append((wordStart, index + 1))
                    start = nil
                } else if !nextIsLetter {
                    spans.append((wordStart, index))
                    start = nil
                }
            } else if let wordStart = start {
                spans.append((wordStart, index))
                start = nil
            }
            index += 1
        }
        if let wordStart = start {
            spans.append((wordStart, characters.count))
        }

        var tokens: [Token] = []
        tokens.reserveCapacity(spans.count)
        for (position, span) in spans.enumerated() {
            let gapEnd = position + 1 < spans.count ? spans[position + 1].start : characters.count
            let word = String(characters[span.start..<span.end])
            tokens.append(Token(
                text: word,
                normalized: normalize(word),
                offset: span.start,
                gap: String(characters[span.end..<gapEnd])
            ))
        }
        return tokens
    }

    /// Lowercases a word and folds the typographic apostrophe to the one Lexique uses.
    static func normalize(_ word: String) -> String {
        word.lowercased().replacingOccurrences(of: "’", with: "'")
    }
}
