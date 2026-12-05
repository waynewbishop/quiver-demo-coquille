// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import SwiftUI

/// The page shown in the About window, picked from the tabs across the top.
private enum AboutPage: CaseIterable {
    case about
    case credits
    case privacy

    /// The tab's label, in the tour's mono caps.
    var label: String {
        switch self {
        case .about: "ABOUT"
        case .credits: "CREDITS"
        case .privacy: "PRIVACY"
        }
    }
}

/// The About window, in the welcome tour's layout: the stack of painting stamps on the
/// stage, and About, Credits and Privacy as tabs where the tour shows its step.
///
/// The Mac shows it in its own window, and iPhone and iPad in a sheet. The paintings stay
/// in place while the tabs change, so the stack keeps its order.
struct AboutView: View {

    /// The Mac window's scene identifier, used by the app menu and Settings.
    static let windowID = "about"

    @Environment(\.dismiss) private var dismiss
    @State private var page = AboutPage.about
    @State private var deck = ShuffleDeck(count: TableauCatalog.available.count)

    var body: some View {
        TourFrame(close: { dismiss() }) {
            tabs
        } stage: {
            #if os(macOS)
            StampStack(deck: $deck, stampWidth: 300, titleSize: 24)
            #else
            StampStack(deck: $deck, stampWidth: 210, titleSize: 19)
            #endif
        } page: {
            switch page {
            case .about: aboutPage
            case .credits: creditsPage
            case .privacy: privacyPage
            }
        } footer: {
            footer
        }
    }

    /// About, Credits and Privacy, with the current one in the brand color and underlined.
    private var tabs: some View {
        HStack(spacing: 18) {
            ForEach(AboutPage.allCases, id: \.self) { tab in
                Button(tab.label) { page = tab }
                    .buttonStyle(.plain)
                    .font(.plexMono(12, weight: .medium, relativeTo: .caption))
                    .tracking(1)
                    .foregroundStyle(tab == page ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .padding(.bottom, 3)
                    .overlay(alignment: .bottom) {
                        if tab == page {
                            Rectangle().fill(.tint).frame(height: 2)
                        }
                    }
                    #if !os(macOS)
                    .frame(minHeight: 44)
                    #endif
                    .accessibilityAddTraits(tab == page ? .isSelected : [])
            }
        }
    }

    /// The app's name, tagline and what it is, with the version.
    @ViewBuilder
    private var aboutPage: some View {
        TourTitle("Coquille")
        Text(french("Un compilateur pour votre français."))
            .font(.cormorant(22, weight: .medium, relativeTo: .title3))
            .padding(.top, 6)
        #if os(macOS)
        TourBody("Write in French, see each mistake, and fix it yourself. Coquille checks your writing on this Mac, with no account and nothing sent to a server.")
        TourKeyRows(rows: [(Bundle.main.versionAndBuild, "Version"), ("Offline", "No account needed")])
        #else
        TourBody("Write in French, see each mistake, and fix it yourself. Version \(Bundle.main.versionAndBuild).")
        #endif
    }

    /// What Coquille is built on, each with its license.
    @ViewBuilder
    private var creditsPage: some View {
        TourTitle("Built on good work.")
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                credit("Quiver", link: "https://waynewbishop.github.io/quiver", "Spelling suggestions, the part-of-speech layer, the gender of unknown nouns and phrasebook search. Apache License 2.0.")
                credit("Lexique 3.83", link: "http://www.lexique.org", "The French word list behind spelling, gender and conjugation. By Boris New and Christophe Pallier. CC BY-SA 4.0.")
                credit("Universal Dependencies", "The French GSD, Rhapsodie and ParisStories treebanks behind the part-of-speech models and the verb preposition list. CC BY-SA 4.0.")
                credit("Cormorant Garamond", link: "https://github.com/CatharsisFonts/Cormorant", "The italic of painting titles, the calendar and postcards. By Christian Thalmann. SIL Open Font License 1.1.")
                credit("Paintings", "Made for Coquille, in the style of Monet and Cézanne.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        #if os(macOS)
        .padding(.top, 14)
        #endif
    }

    /// One credit: its name, linked to its site when it has one, then what it does and its license.
    private func credit(_ name: String, link: String? = nil, _ detail: String) -> some View {
        var title = AttributedString(name)
        title.font = .plexSans(14, weight: .medium, relativeTo: .callout)
        title.foregroundColor = link == nil ? .primary : .brand
        if let link, let url = URL(string: link) {
            title.link = url
        }
        var rest = AttributedString(" · " + detail)
        rest.foregroundColor = .secondary
        return Text(title + rest)
            .font(.plexSans(14, relativeTo: .callout))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Where the learner's writing goes, which is nowhere but this device.
    @ViewBuilder
    private var privacyPage: some View {
        Text(french("Votre français reste chez vous."))
            #if os(macOS)
            .font(.plexSans(28, weight: .medium, relativeTo: .largeTitle))
            .padding(.top, 10)
            #else
            .font(.plexSans(26, weight: .medium, relativeTo: .largeTitle))
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        #if os(macOS)
        TourBody("Your journal and your stats stay on this device, and Coquille doesn't sync them. The checker, Explain, translation and French playback all run here. Nothing you write is sent to a server.")
        TourKeyRows(rows: [("0", "Accounts"), ("None", "Ads or tracking")])
        #else
        TourBody("Your journal stays on this device. Checking, translation and playback run here. No account, no ads, no tracking.")
        #endif
    }

    /// The copyright, and on the Mac a Done button that closes the window.
    private var footer: some View {
        HStack(spacing: 10) {
            #if os(macOS)
            copyright
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            #else
            copyright
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            #endif
        }
    }

    private var copyright: some View {
        Text("© 2026 Wayne W Bishop. All rights reserved.")
            .font(.cormorant(fixed: 15, weight: .medium))
            .foregroundStyle(.secondary)
    }
}

/// The paintings as a stack of stamps: the top one lifts away every few seconds to show the next.
private struct StampStack: View {
    @Binding var deck: ShuffleDeck
    /// The top stamp's width.
    var stampWidth: CGFloat = 300
    /// The painting title's size under the top stamp.
    var titleSize: CGFloat = 24

    /// How long each stamp stays on top.
    private let interval = Duration.seconds(4)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLifting = false

    private var paintings: [Tableau] { TableauCatalog.available }

    var body: some View {
        ZStack {
            // Only the top three are views, so only three images are ever loaded.
            ForEach(Array(deck.upcoming.prefix(3).enumerated()), id: \.element) { place, index in
                let p = placement(place)
                PaintingStamp(tableau: paintings[index], width: stampWidth, tilt: p.angle, titleSize: titleSize)
                    .offset(x: p.x, y: p.y)
                    .opacity(p.opacity)
                    .zIndex(Double(3 - place))
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .task { await run() }
    }

    /// Where a stamp sits: 0 is the top stamp, 1 and 2 peek out beneath it.
    private func placement(_ place: Int) -> (x: CGFloat, y: CGFloat, angle: Double, opacity: Double) {
        if place == 0 && isLifting {
            return reduceMotion ? (0, 0, 1.5, 0) : (30, -90, -9, 0)
        }
        switch place {
        case 0: return (0, 0, 1.5, 1)
        case 1: return (-10, 8, -3, 1)
        default: return (12, 14, 4, 1)
        }
    }

    /// The VoiceOver label naming the top painting, its title tagged French.
    private var label: AttributedString {
        var text = AttributedString("A stack of painting stamps. On top: ")
        text += french(paintings[deck.top].title)
        text += AttributedString(".")
        return text
    }

    /// Lifts the top stamp away every few seconds until the view goes away.
    private func run() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            let lift = reduceMotion ? 0.4 : 0.7
            withAnimation(.easeInOut(duration: lift)) { isLifting = true }
            try? await Task.sleep(for: .seconds(lift))
            guard !Task.isCancelled else { return }
            // With Reduce Motion the stamps beneath take their places without sliding.
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) {
                deck.advance()
                isLifting = false
            }
        }
    }
}

/// French text tagged so VoiceOver reads it with a French voice.
private func french(_ string: String) -> AttributedString {
    var text = AttributedString(string)
    text.languageIdentifier = "fr"
    return text
}

extension Bundle {
    /// The version and build, as in "0.1.0 Beta (2)".
    var versionAndBuild: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String
        return Bundle.versionLabel(version: version, build: build)
    }

    /// Formats a version and build, marking any 0.x version as a beta.
    static func versionLabel(version: String, build: String?) -> String {
        let name = version.hasPrefix("0.") ? "\(version) Beta" : version
        guard let build else { return name }
        return "\(name) (\(build))"
    }
}

#if os(macOS)
/// Replaces the standard About Coquille in the app menu with this dialog.
struct AboutCommands: Commands {

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Coquille") { openWindow(id: AboutView.windowID) }
        }
    }
}
#endif

#Preview {
    AboutView()
}
