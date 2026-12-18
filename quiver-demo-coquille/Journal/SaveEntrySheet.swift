// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// Asks for a title before new writing is saved to the journal, filled in with the
/// story's title when the on-device model has one. The date is added to the file's
/// name automatically, so the Finder keeps the journal in order.
struct SaveEntrySheet: View {

    let suggestedTitle: String
    /// The file name a title would give, such as "2026-10-31 Une journée au marché".
    let proposedName: (String) -> String
    /// Whether this is Save as New Entry, which leaves the open entry as it was saved.
    let isNewEntry: Bool
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @FocusState private var titleIsFocused: Bool

    var body: some View {
        #if os(macOS)
        macBody
        #else
        phoneBody
        #endif
    }

    #if !os(macOS)
    /// iPhone and iPad: a titled form with Cancel and Save in the navigation bar.
    private var phoneBody: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (optional)", text: $title)
                        .focused($titleIsFocused)
                        .submitLabel(.done)
                        .onSubmit { save(title) }
                } footer: {
                    Text("Saved as “\(proposedName(title)).txt”")
                }
            }
            .navigationTitle(isNewEntry ? "Save as New Entry" : "Save to Your Journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(title) }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            title = suggestedTitle
            titleIsFocused = true
        }
    }
    #endif

    /// The Mac sheet: the title field with Cancel and Save beneath it.
    private var macBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNewEntry ? "Save as New Entry" : "Save to Your Journal")
                .font(.headline)
            TextField("Title (optional)", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($titleIsFocused)
                .onSubmit { save(title) }
            Text("Saved as “\(proposedName(title)).txt”")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save(title) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(minWidth: 360)
        .presentationDetents([.height(220)])
        .onAppear {
            title = suggestedTitle
            titleIsFocused = true
        }
    }
}
