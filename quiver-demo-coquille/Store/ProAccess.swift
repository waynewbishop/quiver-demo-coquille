// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// Where a learner stands with Coquille Pro, as the Settings section and the gates need it.
enum ProAccess: Equatable {
    /// No Pro: never subscribed, or the subscription ended.
    case free
    /// In the free introductory period, which ends on `ends`.
    case trial(ends: Date?)
    /// Subscribed, and set to renew on `renews`.
    case renewing(renews: Date?)
    /// Subscribed and cancelled, but still active until `expires`.
    case cancelledButActive(expires: Date?)
    /// A renewal payment failed; Pro stays on while Apple retries.
    case billingProblem
    /// A purchase is pending: it needs another step before Pro turns on, such as an
    /// approval from the person who manages purchases (Ask to Buy), or a payment that
    /// hasn't finished.
    case purchasePending
    /// Pro ended on `ended`, after a subscription that lapsed or was refunded.
    case expired(ended: Date?)

    /// Whether Pro features are on. A billing problem keeps them on during Apple's grace period.
    var hasPro: Bool {
        switch self {
        case .trial, .renewing, .cancelledButActive, .billingProblem: true
        case .free, .purchasePending, .expired: false
        }
    }
}
