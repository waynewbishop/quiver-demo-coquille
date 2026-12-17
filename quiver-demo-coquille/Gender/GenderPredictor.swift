// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// A guess at a noun's gender, with the evidence behind it.
nonisolated struct GenderPrediction: Equatable, Sendable {
    let gender: Gender
    /// The model's probability for `gender`, in (0, 1).
    let probability: Double
    /// The longest word ending that points toward `gender`, such as "ette", or `nil`
    /// when only single letters do.
    let ending: String?
}

/// Predicts the gender of a noun the lexicon doesn't know.
///
/// Known nouns never reach a predictor: the lexicon answers them exactly. A
/// predictor's verdicts only ever produce warnings, and only when they name an ending.
nonisolated protocol GenderPredictor: Sendable {
    /// Returns a prediction for a normalized noun, or `nil` when the model has no evidence.
    func gender(of noun: String) -> GenderPrediction?
}
