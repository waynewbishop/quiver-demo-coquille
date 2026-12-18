// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

final class PaywallTests: XCTestCase {

    // The paywall's Terms of Use and Privacy Policy addresses parse as secure web pages,
    // since an address that doesn't parse leaves its link without a page.
    func testPolicyLinksAreSecureAddresses() throws {
        for address in [PaywallView.termsOfUse, PaywallView.privacyPolicy] {
            let url = try XCTUnwrap(URL(string: address), address)
            XCTAssertEqual(url.scheme, "https", address)
            XCTAssertNotNil(url.host(), address)
        }
    }
}
