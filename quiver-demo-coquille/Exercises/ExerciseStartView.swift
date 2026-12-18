// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// Confirms an exercise link before it can replace any writing in the editor.
struct ExerciseStartView: View {
    let exercise: ExercisePrompt
    let start: (ExercisePrompt) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Type each answer in French. Coquille supplies the prompts, never the answers.")
                            .font(.plexSans(16, relativeTo: .body))
                            .foregroundStyle(.secondary)
                        ForEach(Array(exercise.prompts.enumerated()), id: \.offset) { index, prompt in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("\(index + 1).")
                                    .font(.plexMono(15, relativeTo: .body))
                                    .foregroundStyle(Color.brand)
                                Text(prompt)
                                    .font(.plexSans(18, relativeTo: .body))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(24)
                }
                Button("Start writing") { start(exercise) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(.bar)
            }
            .navigationTitle(exercise.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(.brand)
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }
}
