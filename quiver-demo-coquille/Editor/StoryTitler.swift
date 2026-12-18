// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation
import FoundationModels

/// Names the learner's story in a few French words for the Mac window title.
///
/// A small extra, not part of the linter: it uses Apple's on-device language model,
/// so it needs Apple Intelligence. Without it, the window keeps the app's name. It
/// only ever sees French with no errors, so it can't quietly correct a mistake.
enum StoryTitler {

    /// A short French title for a journal entry.
    @Generable
    struct StoryTitle {
        @Guide(description: "A title in French, two to five words, with no final punctuation.")
        let title: String
    }

    /// Returns a short French title for correct French, or `nil` when the model isn't
    /// available or fails.
    static func title(for text: String) async -> String? {
        let model = SystemLanguageModel.default
        guard case .available = model.availability,
              model.supportsLocale(Locale(identifier: "fr")) else { return nil }
        let session = LanguageModelSession(instructions: """
            Write a short French title for a learner's French journal entry. Use only \
            words and ideas from the entry. Never correct, translate or add to it.
            """)
        do {
            let response = try await session.respond(to: text, generating: StoryTitle.self)
            let title = response.content.title.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return title.isEmpty ? nil : title
        } catch {
            return nil
        }
    }
}
