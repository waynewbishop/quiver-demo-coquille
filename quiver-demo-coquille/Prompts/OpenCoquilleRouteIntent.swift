// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import AppIntents
import Observation

/// Holds a link from a widget button until the root view picks it up.
@MainActor @Observable
final class RouteInbox {
    static let shared = RouteInbox()

    /// The link waiting to be opened, which goes through the same validation as a URL.
    var link: String?
}

/// Opens Coquille at one destination. It builds into both the app and the widget, so the
/// button lives in the widget while the work runs in the app.
struct OpenCoquilleRouteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open in Coquille"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Link") var link: String

    init() {}

    init(link: String) {
        self.link = link
    }

    /// Leaves the link for the root view to open.
    @MainActor
    func perform() async throws -> some IntentResult {
        RouteInbox.shared.link = link
        return .result()
    }
}
