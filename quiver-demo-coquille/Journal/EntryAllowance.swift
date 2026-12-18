// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// How many journal entries the free plan keeps, and whether a new one fits.
///
/// Saved entries count at any time, so deleting one frees a slot. Entries past the limit
/// are never blocked or hidden: a learner who already has more than the limit keeps every
/// one, and only creating another waits for a free slot or Pro.
struct EntryAllowance: Equatable {

    /// The free plan's saved-entry limit.
    static let freeLimit = 7

    /// The entries saved now.
    let savedCount: Int
    /// The limit being checked, which is `freeLimit` unless a test says otherwise.
    var limit = EntryAllowance.freeLimit

    /// Free slots left, never below zero.
    var slotsLeft: Int { max(limit - savedCount, 0) }

    /// Whether one more entry fits the free plan.
    var canAddEntry: Bool { savedCount < limit }

    /// Whether no free slot is left.
    var isFull: Bool { !canAddEntry }

    /// Whether the learner has more saved entries than the free plan keeps.
    var isOver: Bool { savedCount > limit }

    /// The line the Settings meter shows: "3 of 7 left", or "Limit reached" once no slot is
    /// left, with no count, since the learner's own total isn't something to track.
    var summary: String {
        isFull ? "Limit reached" : "\(slotsLeft) of \(limit) left"
    }

    /// Whether a new entry may be created, given Pro: Pro always may, Free needs a slot.
    func allowsNewEntry(hasPro: Bool) -> Bool {
        hasPro || canAddEntry
    }
}
