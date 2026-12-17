// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0


import XCTest
@testable import quiver_demo_coquille

/// Checks that the About dialog's stack shows every painting once before any repeats.
@MainActor
final class ShuffleDeckTests: XCTestCase {

    // A new deck holds every painting exactly once.
    func testNewDeckHoldsEveryPaintingOnce() {
        let deck = ShuffleDeck(count: 20)
        XCTAssertEqual(Set(deck.upcoming), Set(0..<20))
        XCTAssertEqual(deck.upcoming.count, 20)
    }

    // A painting never comes back within three places of its last showing.
    func testPaintingsSpaceOutBeforeRepeating() {
        var deck = ShuffleDeck(count: 20)
        var shown: [Int] = []
        for _ in 0..<60 {
            shown.append(deck.top)
            deck.advance()
        }
        for start in 0...(shown.count - 3) {
            XCTAssertEqual(Set(shown[start..<start + 3]).count, 3)
        }
    }

    // The deck never runs below three paintings, so the stack always has its three stamps.
    func testDeckKeepsAtLeastThreeUpcoming() {
        var deck = ShuffleDeck(count: 14)
        for _ in 0..<100 {
            deck.advance()
            XCTAssertGreaterThanOrEqual(deck.upcoming.count, 3)
        }
    }

    // An empty or single-painting catalog doesn't crash.
    func testTinyCatalogsAreSafe() {
        var empty = ShuffleDeck(count: 0)
        empty.advance()
        XCTAssertEqual(empty.top, 0)
        var one = ShuffleDeck(count: 1)
        one.advance()
        XCTAssertEqual(one.upcoming, [0])
    }
}
