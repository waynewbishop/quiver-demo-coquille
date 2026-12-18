// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// How serious a linter issue is, modeled on the layers of compiler and linter feedback.
///
/// An error is French that would not "compile" and blocks playback and translation
/// until it is fixed or ignored. A warning is valid but risky or ambiguous French.
/// A suggestion is correct French with a more idiomatic alternative.
nonisolated enum Severity: String, CaseIterable, Codable, Equatable, Sendable {
    case error
    case warning
    case suggestion

    /// Whether an unresolved issue of this severity keeps playback and translation locked.
    var blocksPlayback: Bool {
        self == .error
    }
}
