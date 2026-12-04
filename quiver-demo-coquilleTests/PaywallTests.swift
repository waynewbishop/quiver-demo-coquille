// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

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
