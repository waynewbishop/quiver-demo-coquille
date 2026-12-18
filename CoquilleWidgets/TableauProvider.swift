// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import WidgetKit

/// Supplies today's prompt and painting, changing each local midnight.
struct TableauProvider: TimelineProvider {

    /// Shows a fixed prompt while the widget loads.
    func placeholder(in context: Context) -> TableauEntry {
        .sample
    }

    /// Shows a fixed prompt in the widget gallery, and the real day otherwise.
    func getSnapshot(in context: Context, completion: @escaping (TableauEntry) -> Void) {
        completion(context.isPreview ? .sample : .make(on: .now))
    }

    /// Refreshes just after the next local midnight rather than after a fixed 24 hours.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TableauEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let entry = TableauEntry.make(on: now, calendar: calendar)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let refresh = calendar.date(byAdding: .minute, value: 1, to: tomorrow) else {
            completion(Timeline(entries: [entry], policy: .atEnd))
            return
        }
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }
}
