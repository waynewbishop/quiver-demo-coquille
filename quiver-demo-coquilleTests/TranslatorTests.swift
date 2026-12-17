// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

/// Covers keeping the English laid out line for line like the French.
final class TranslatorTests: XCTestCase {

    // The translator adds a blank line after each line, which the French doesn't have.
    func testSingleLineBreaksStaySingle() {
        let result = AppleTranslator.matchingLineBreaks(
            of: "Bonjour.\nJe vais bien.\nIl fait beau.",
            in: "Hello.\n\nI'm doing well.\n\nIt's nice weather."
        )
        XCTAssertEqual(result, "Hello.\nI'm doing well.\nIt's nice weather.")
    }

    // A blank line the learner typed comes through as one blank line.
    func testBlankLinesInTheFrenchAreKept() {
        let result = AppleTranslator.matchingLineBreaks(of: "Bonjour.\n\nJe vais bien.", in: "Hello.\n\nI'm doing well.")
        XCTAssertEqual(result, "Hello.\n\nI'm doing well.")
    }

    // Blank lines at the start keep the first English line beside the first French one.
    func testLeadingBlankLinesAreKept() {
        let result = AppleTranslator.matchingLineBreaks(of: "\n\nBonjour.\nÀ demain.", in: "Hello.\n\nSee you tomorrow.")
        XCTAssertEqual(result, "\n\nHello.\nSee you tomorrow.")
    }

    // When the translator merges lines, there's no safe way to map them, so nothing changes.
    func testDifferentLineCountsLeaveTheTranslationAlone() {
        let translation = "I am going to the market."
        XCTAssertEqual(AppleTranslator.matchingLineBreaks(of: "Je vais\nau marché.", in: translation), translation)
    }

    // A single line has nothing to rebuild.
    func testSingleLineIsUnchanged() {
        XCTAssertEqual(AppleTranslator.matchingLineBreaks(of: "Bonjour.", in: "Hello."), "Hello.")
    }
}
