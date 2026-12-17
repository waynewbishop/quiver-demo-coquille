// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// One self-contained linguistic check. Deterministic rules and model-backed checks share
/// this contract, so the pipeline and resolution policy stay independent of either approach.
/// The synchronous pipeline stays on the main actor with the existing editor and spellchecker.
@MainActor protocol LinguisticFilter {
    var identifier: String { get }
    var layer: LinguisticLayer { get }
    var targetLevel: CefrLevel { get }
    func evaluate(_ context: LintContext) -> [Issue]
}
