// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import WidgetKit

/// Le tableau du jour on the Home Screen, Lock Screen and StandBy, and the Écrire control.
@main
struct CoquilleWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TableauWidget()
        ProgressWidget()
        EcrireControl()
    }
}
