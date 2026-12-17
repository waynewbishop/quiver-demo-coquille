// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import WidgetKit

/// Le tableau du jour: one prompt and one painting a day, always in full color. The kind
/// stays the same so widgets already placed carry over.
struct TableauWidget: Widget {
    private let kind = "CoquilleTodaysPrompt"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TableauProvider()) { entry in
            TableauWidgetView(entry: entry)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .configurationDisplayName("Le tableau du jour")
        .description("A French writing prompt and a painting for every day. Tap to start writing.")
        .supportedFamilies(Self.families)
        .contentMarginsDisabled()
    }

    /// Home Screen sizes everywhere, extra large on iPad and the Mac desktop, and the Lock
    /// Screen on iPhone and iPad. iPhone leaves out extra large on its own.
    private static var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryCircular]
        #else
        [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        #endif
    }
}

#Preview("Small", as: .systemSmall) {
    TableauWidget()
} timeline: {
    TableauEntry.sample
}

#Preview("Medium", as: .systemMedium) {
    TableauWidget()
} timeline: {
    TableauEntry.sample
}

#Preview("Large", as: .systemLarge) {
    TableauWidget()
} timeline: {
    TableauEntry.sample
}

#Preview("Extra large", as: .systemExtraLarge) {
    TableauWidget()
} timeline: {
    TableauEntry.sample
}
