// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// A validated, prompt-only exercise handed to Coquille by another app.
nonisolated struct ExercisePrompt: Identifiable, Equatable, Sendable {
    let id = UUID()
    let title: String
    let prompts: [String]
    let hint: String?

    init(title: String = "Exercise", prompts: [String], hint: String? = nil) {
        self.title = title
        self.prompts = prompts
        self.hint = hint
    }
}
