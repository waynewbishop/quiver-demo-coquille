// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import WidgetKit

/// Écrire: the one Coquille control. It carries on with the writing already open, or starts
/// today's entry with the day's prompt, keyboard up and never a save question. It keeps the
/// old Coquille control's kind, so a control already placed becomes Écrire.
struct EcrireControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.waynebishop.coquille.open") {
            ControlWidgetButton(action: OpenCoquilleRouteIntent(link: CoquilleRoute.writeLink)) {
                Label("Écrire", systemImage: "pencil.and.scribble")
            }
        }
        .displayName("Écrire")
        .description("Write a journal entry in Coquille.")
    }
}
