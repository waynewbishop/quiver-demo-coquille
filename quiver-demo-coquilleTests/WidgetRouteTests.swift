// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

@MainActor
final class WidgetRouteTests: XCTestCase {

    /// Parses a link the way the app does.
    private func route(_ link: String) throws -> CoquilleRoute? {
        CoquilleRoute.parse(try XCTUnwrap(URL(string: link)))
    }

    // Each widget action's link reaches its destination.
    func testEveryActionLinkParses() throws {
        XCTAssertEqual(try route(CoquilleRoute.writeLink), .write)
        XCTAssertEqual(try route(CoquilleRoute.phrasebookLink), .phrasebook)
        XCTAssertEqual(try route(CoquilleRoute.journalLink), .journal)
        XCTAssertEqual(try route(CoquilleRoute.correctionsLink), .corrections)
    }

    // A destination takes nothing extra, and anything malformed is rejected.
    func testActionLinksRejectExtras() throws {
        XCTAssertNil(try route("coquille://journal?entry=1"))
        XCTAssertNil(try route("coquille://journal/old"))
        XCTAssertNil(try route("coquille://corrections#top"))
        XCTAssertNil(try route("coquille://progress"))
        XCTAssertNil(try route("other://journal"))
    }

    // A widget button leaves its link for the app's root view.
    func testIntentDeliversItsLink() async throws {
        RouteInbox.shared.link = nil
        _ = try await OpenCoquilleRouteIntent(link: CoquilleRoute.journalLink).perform()
        XCTAssertEqual(RouteInbox.shared.link, CoquilleRoute.journalLink)
        RouteInbox.shared.link = nil
    }
}
