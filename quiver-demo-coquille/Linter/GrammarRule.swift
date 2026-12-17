// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// One rule family in a language's grammar, with the layer it demonstrates and the
/// learner level its feedback suits. The level lives on the rule, not on the grammar
/// as a whole, because one grammar spans A1 article gender to B1 si clauses.
nonisolated struct GrammarRule: Sendable {
    let identifier: String
    let layer: LinguisticLayer
    let targetLevel: CefrLevel
    /// Returns the rule's issues for one tagged text.
    let check: @Sendable (TaggedText) -> [Issue]
}
