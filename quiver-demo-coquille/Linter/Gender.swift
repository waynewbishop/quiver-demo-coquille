// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// A noun's grammatical gender.
///
/// Stored as classes rather than a Boolean so a language with a neuter gender can
/// add a case later without changing how genders flow through the linter.
nonisolated enum Gender: String, CaseIterable, Codable, Equatable, Sendable {
    case masculine
    case feminine

    /// The singular definite article for this gender.
    var definiteArticle: String {
        self == .masculine ? "le" : "la"
    }

    /// The singular indefinite article for this gender.
    var indefiniteArticle: String {
        self == .masculine ? "un" : "une"
    }
}

/// Whether a word is singular or plural.
nonisolated enum GrammaticalNumber: String, CaseIterable, Codable, Equatable, Sendable {
    case singular
    case plural
}
