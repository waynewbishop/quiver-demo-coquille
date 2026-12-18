// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Quiver

nonisolated extension LogisticRegression {

    /// Whether the coefficients fit the model: one per feature, plus the intercept when
    /// there is one, and every one a finite number.
    ///
    /// Prediction reads the coefficients by position, so a model file with too few would
    /// crash on its first word. The language pack rejects such a file when it loads instead.
    var hasUsableCoefficients: Bool {
        coefficients.count == featureCount + (hasIntercept ? 1 : 0)
            && coefficients.allSatisfy(\.isFinite)
    }
}
