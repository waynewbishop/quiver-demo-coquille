// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The linguistic idea a filter demonstrates, from surface spelling to sentence meaning.
nonisolated enum LinguisticLayer: String, Codable, CaseIterable, Sendable {
    case orthography
    case localMorphosyntax
    case relationalGrammar
    case contextualSemantics
}
