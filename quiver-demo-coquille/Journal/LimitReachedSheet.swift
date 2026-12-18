// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// Says a new entry would pass the free limit, that the writing is safe as a draft, and
/// offers Coquille Pro or a way to free a slot.
struct LimitReachedSheet: View {

    let limit: Int
    let choose: (EditorScreen.LimitChoice) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28))
                .foregroundStyle(.tint)
                .frame(width: 56, height: 56)
                .background(.tint.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
                .padding(.top, 24)

            Text("Your entry is safe as a draft")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .padding(.top, 16)

            Text("You have \(limit) saved entries, the free limit. Coquille Pro gives you an unlimited journal, or you can delete an entry to free a slot.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)

            VStack(spacing: 10) {
                Button { choose(.seePro) } label: {
                    Text("See Coquille Pro").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

                Button { choose(.manageEntries) } label: {
                    Text("Manage Entries").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)

                Button("Keep Writing") { choose(.keepWriting) }
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.large)
            .padding(.top, 24)

            Text("The draft stays in the editor, even if you close Coquille.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .frame(minWidth: 340)
        .presentationDetents([.medium])
    }
}
