// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// One English writing prompt from the catalog shared by the app and its widget.
nonisolated struct WritingPrompt: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let text: String
    let level: String
    let topic: String
    let lesson: String
    /// French that opens the answer, ending in a space, for prompts that give the learner a start.
    var starter: String? = nil
    /// The day this prompt replaces the rotation: `"easter"` or a fixed `"MM-DD"` such as `"12-25"`.
    var holiday: String? = nil
    /// The French greeting the widget shows on that day, such as "Joyeux Noël".
    var greeting: String? = nil
}
