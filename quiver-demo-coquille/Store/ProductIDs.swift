// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The App Store identifiers for Coquille Pro, kept in one place.
///
/// While testing, these match `Coquille.storekit`. Before release they must match the
/// subscription group and product made in App Store Connect.
enum ProductIDs {
    /// The subscription group's ID. App Store Connect assigns this when the group is made.
    static let groupID = "21540000"
    /// The annual Coquille Pro subscription.
    static let annual = "coquille.pro.annual"
}
