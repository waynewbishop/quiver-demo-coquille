// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The learner level at which a filter's feedback is appropriate to introduce.
nonisolated enum CefrLevel: String, Codable, CaseIterable, Comparable, Sendable {
    case a1, a2, b1, b2, c1, c2

    /// Orders levels from beginner to mastery, so a linter can run every filter up to a learner's level.
    static func < (lhs: CefrLevel, rhs: CefrLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    /// The level's position from A1, since enums with raw values get no synthesized ordering.
    private var rank: Int {
        switch self {
        case .a1: 0
        case .a2: 1
        case .b1: 2
        case .b2: 3
        case .c1: 4
        case .c2: 5
        }
    }
}
