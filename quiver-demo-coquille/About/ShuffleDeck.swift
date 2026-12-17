// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// A shuffle bag over the paintings: each one comes up once, at random, before any repeats.
struct ShuffleDeck: Equatable {
    private let count: Int
    /// The paintings' positions in the catalog, the one on top first.
    private(set) var upcoming: [Int]

    /// A fresh shuffle of `count` paintings; an empty catalog leaves an empty deck.
    init(count: Int) {
        self.count = count
        upcoming = Array(0..<count).shuffled()
    }

    /// The painting on top of the stack, or 0 when the catalog is empty.
    var top: Int { upcoming.first ?? 0 }

    /// Drops the top painting. When fewer than four are left, a fresh shuffle goes on the end,
    /// with the one just shown kept out of its first six places.
    mutating func advance() {
        guard count > 1, !upcoming.isEmpty else { return }
        let shown = upcoming.removeFirst()
        guard upcoming.count < 4 else { return }
        let queued = Set(upcoming)
        var fresh = (0..<count).filter { !queued.contains($0) }.shuffled()
        if let at = fresh.firstIndex(of: shown), at < 6 {
            fresh.remove(at: at)
            fresh.append(shown)
        }
        upcoming += fresh
    }
}
