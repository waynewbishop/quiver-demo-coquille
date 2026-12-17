// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation
import Translation

/// Whether Apple's French–English pack can be used, in the terms Settings shows.
nonisolated enum TranslationPackStatus: Equatable, Sendable {
    case installed
    case notInstalled
    case unsupported

    /// Reads the system's availability answer.
    init(_ status: LanguageAvailability.Status) {
        switch status {
        case .installed: self = .installed
        case .supported: self = .notInstalled
        default: self = .unsupported
        }
    }

    /// The status as Settings words it.
    var label: String {
        switch self {
        case .installed: "Installed"
        case .notInstalled: "Not Installed"
        case .unsupported: "Unsupported"
        }
    }

    /// Whether the learner can ask the system to download the pack.
    var canDownload: Bool {
        self == .notInstalled
    }
}

/// The language pair Settings reports on and downloads.
nonisolated enum TranslationPack {
    static let french = Locale.Language(identifier: "fr")
    static let english = Locale.Language(identifier: "en")

    /// Posted after a download request finishes, so the English pane can try again.
    static let didChange = Notification.Name("CoquilleTranslationPackDidChange")

    /// Asks the system whether the pack is installed.
    static func status() async -> TranslationPackStatus {
        TranslationPackStatus(await LanguageAvailability().status(from: french, to: english))
    }
}
