// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// An exercise's optional nudge, hidden until the learner asks for it.
struct ExerciseHintView: View {
    let hint: String
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(hint)
                .font(.plexSans(15, relativeTo: .callout))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            Label("Hint", systemImage: "lightbulb")
                .font(.plexSans(14, weight: .medium, relativeTo: .callout))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.brand.opacity(0.06))
        .accessibilityHint(isExpanded ? "" : "Shows a hint without adding an answer")
    }
}
