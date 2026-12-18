// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
import SwiftUI
@testable import quiver_demo_coquille

@MainActor
final class SettingsTests: XCTestCase {

    func testAppearanceChoices() {
        XCTAssertNil(Appearance.system.colorScheme)
        XCTAssertEqual(Appearance.light.colorScheme, .light)
        XCTAssertEqual(Appearance.dark.colorScheme, .dark)
    }

    func testExistingAppearanceValuesRemainValid() {
        XCTAssertEqual(Appearance(rawValue: "light"), .light)
        XCTAssertEqual(Appearance(rawValue: "dark"), .dark)
        XCTAssertNil(Appearance(rawValue: "unknown"))
    }

    func testVersionLabelMarksZeroVersionsAsBeta() {
        XCTAssertEqual(Bundle.versionLabel(version: "0.1.0", build: "2"), "0.1.0 Beta (2)")
        XCTAssertEqual(Bundle.versionLabel(version: "0.1.0", build: nil), "0.1.0 Beta")
        XCTAssertEqual(Bundle.versionLabel(version: "1.0.0", build: "7"), "1.0.0 (7)")
        XCTAssertEqual(Bundle.versionLabel(version: "10.0", build: "3"), "10.0 (3)")
    }
}
