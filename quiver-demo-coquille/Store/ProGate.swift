// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// Shows `content` for a learner with Coquille Pro, and a short offer in its place for
/// everyone else.
///
/// It gates a feature's screen, never the learner's own writing.
struct ProGate<Content: View>: View {

    @Environment(ProStore.self) private var pro
    let title: String
    let message: String
    @ViewBuilder let content: () -> Content
    @State private var showsPaywall = false

    var body: some View {
        if pro.grantsFeatures {
            content()
        } else {
            ContentUnavailableView {
                Label(title, systemImage: "lock")
            } description: {
                Text(message)
            } actions: {
                Button("See Coquille Pro") { showsPaywall = true }
                    .buttonStyle(.borderedProminent)
            }
            .sheet(isPresented: $showsPaywall) {
                PaywallView(store: pro)
                    .tint(.brand)
            }
        }
    }
}
