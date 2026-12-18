// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The learner's appearance choice, remembered between launches.
enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    /// The `AppStorage` key holding the choice; absent means follow the system.
    static let storageKey = "appearance"

    var id: Self { self }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The color scheme to force, or `nil` to follow the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// Applies the choice to the whole app at the platform level.
    ///
    /// `preferredColorScheme(nil)` doesn't reliably undo an earlier light or dark choice,
    /// which left the text editor drawing dark-mode text on a light page. Setting the
    /// platform's own override, or clearing it, also reaches the Settings and
    /// Corrections windows and sheets, which sit outside the editor's view tree.
    @MainActor
    func apply() {
        #if os(macOS)
        NSApplication.shared.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        #else
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
        #endif
    }
}

#if os(macOS)
/// View › Appearance on the Mac: System, Light or Dark, beside Font Size. It's the same
/// choice as in Settings, so changing either changes both.
struct AppearanceCommands: Commands {

    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { appearance in
                    Text(appearance.label).tag(appearance)
                }
            }
            .onChange(of: appearance) { appearance.apply() }
        }
    }
}
#endif
