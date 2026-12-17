// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The immutable input to one lint pass. Character offsets in tokens and issues refer to `text`.
nonisolated struct LintContext: Sendable {
    let text: String
    let tokens: [Token]
    /// The tokens with the part-of-speech layer's verdicts, decided once for every rule.
    let tagged: TaggedText

    /// Tokenizes `text` and tags it with `tag`, or leaves every word without a verdict.
    init(text: String, tag: (@Sendable ([Token]) -> TaggedText)? = nil) {
        self.text = text
        tokens = FrenchTokenizer.tokens(in: text)
        tagged = tag?(tokens) ?? TaggedText(untagged: tokens)
    }
}
