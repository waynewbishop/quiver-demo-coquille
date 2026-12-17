// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// A language's grammar rules: the seam where a second language plugs in.
///
/// Agreement and contraction rules are code rather than data, so each language
/// implements its own conformer. The linter never asks which language it is checking:
/// it runs each rule family as its own filter, tagged with its layer and CEFR level.
nonisolated protocol Grammar: Sendable {
    /// The language's rule families, in the order they run.
    var rules: [GrammarRule] { get }

    /// Decides the ambiguous words in `tokens` once, for every rule in a pass to read.
    func tag(_ tokens: [Token]) -> TaggedText
}

nonisolated extension Grammar {
    /// Returns every grammar issue in `text` from every rule, ordered by position.
    func check(_ text: String) -> [Issue] {
        let tagged = tag(FrenchTokenizer.tokens(in: text))
        return rules.flatMap { $0.check(tagged) }.sorted { $0.offset < $1.offset }
    }
}
