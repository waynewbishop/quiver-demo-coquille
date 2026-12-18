// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

final class SeverityTests: XCTestCase {

    // Only errors gate play and English; warnings and suggestions never block.
    func testOnlyErrorsBlockPlayback() {
        XCTAssertTrue(Severity.error.blocksPlayback)
        XCTAssertFalse(Severity.warning.blocksPlayback)
        XCTAssertFalse(Severity.suggestion.blocksPlayback)
    }

    // Severity round-trips through JSON, since issues are logged for learner stats.
    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(Severity.allCases)
        let decoded = try JSONDecoder().decode([Severity].self, from: data)
        XCTAssertEqual(decoded, Severity.allCases)
    }
}
