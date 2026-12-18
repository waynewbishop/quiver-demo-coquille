// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// Runs one grammar rule family as its own filter, so each rule carries its own layer and level.
struct GrammarRuleFilter: LinguisticFilter {
    let rule: GrammarRule

    var identifier: String { rule.identifier }
    var layer: LinguisticLayer { rule.layer }
    var targetLevel: CefrLevel { rule.targetLevel }

    /// Runs the rule on the pass's shared tagged text, so the text is tokenized and tagged once.
    func evaluate(_ context: LintContext) -> [Issue] {
        rule.check(context.tagged)
    }
}
