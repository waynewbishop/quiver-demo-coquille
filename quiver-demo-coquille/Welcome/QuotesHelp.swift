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

/// Opens the Quotes and Notes help, as ContentView sets it.
struct ShowQuotesHelpAction {

    private let action: @MainActor () -> Void

    /// Creates the action from what opens the help.
    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// Opens the help.
    @MainActor func callAsFunction() {
        action()
    }
}

extension EnvironmentValues {
    /// Opens the Quotes and Notes help: its own window on the Mac, a sheet elsewhere.
    @Entry var showQuotesHelp = ShowQuotesHelpAction {}
}

/// A short reference for the text Coquille leaves alone: quoted words and `//` notes.
///
/// Separate from the welcome tour, which stays about writing a first entry.
struct QuotesHelp: View {

    /// The Mac window's ID, opened from Help › Quotes and Notes.
    static let windowID = "quotes-help"

    #if !os(macOS)
    @Environment(\.dismiss) private var dismiss
    #endif

    var body: some View {
        #if os(macOS)
        content
            .frame(width: 620)
            .frame(minHeight: 560)
        #else
        NavigationStack {
            content
                .navigationTitle("Help")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #endif
    }

    /// The scrolling page of sections.
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                intro
                example
                reference
                typing
                closeReminder
            }
            #if os(macOS)
            .padding(28)
            #else
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            #endif
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .tint(.brand)
    }

    /// The title and why quoting helps.
    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "WRITING HELP")
            Text("Quotes and Notes")
                .font(.cormorant(32, relativeTo: .largeTitle))
            Text("Some words shouldn't be checked: a name, a title, a line of someone else's dialogue. Wrap them in quotation marks and Coquille leaves them alone while it keeps checking the French around them.")
                .font(.plexSans(15, relativeTo: .body))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One sentence with a quoted name, and what Coquille does with it.
    private var example: some View {
        HelpCard {
            SectionLabel(text: "TRY IT")
            Text("Je suis allé au \(Text("« supermarché »").foregroundStyle(Color.brand)) pour acheter du fromage.")
                .font(.cormorant(22, weight: .medium, relativeTo: .title2))
                .textSelection(.enabled)
            Text("Coquille skips supermarché during spelling and grammar checks and still checks the rest of the sentence. To have the French inside a quotation checked, leave the marks off while you revise.")
                .font(.plexSans(14, relativeTo: .callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What each kind of mark does.
    private var reference: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "QUICK REFERENCE")
            HelpCard(spacing: 14) {
                ReferenceRow(marks: "« … »   “…”   \"…\"", meaning: "Skips the quoted words during checking and playback. Good for names and titles.")
                Divider()
                ReferenceRow(marks: "//   /* … */", meaning: "Leaves your notes out of checking, playback and translation.")
                Divider()
                ReferenceRow(marks: "//: natural\n//: ask …", meaning: "Adds a note for a human reviewer. The note travels with your draft when you use Share Text.")
            }
        }
    }

    /// How to type « and » on each kind of keyboard, the device in hand first.
    private var typing: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "TYPING « »")
            #if os(macOS)
            macTyping
            touchTyping
            #else
            touchTyping
            macTyping
            #endif
        }
    }

    /// The Mac shortcuts.
    private var macTyping: some View {
        HelpCard {
            Text("Typing « » on a Mac")
                .font(.plexSans(15, weight: .medium, relativeTo: .headline))
            Text("Option-\\ types «, and Option-Shift-\\ types ».")
                .font(.plexSans(14, relativeTo: .callout))
                .fixedSize(horizontal: false, vertical: true)
            Text("These are for a U.S. keyboard layout.")
                .font(.plexSans(13, relativeTo: .footnote))
                .foregroundStyle(.secondary)
        }
    }

    /// The press-and-hold gesture on iPhone and iPad.
    private var touchTyping: some View {
        HelpCard {
            Text("Typing « » on iPhone or iPad")
                .font(.plexSans(15, weight: .medium, relativeTo: .headline))
            Text("Tap 123, then touch and hold the double-quote key. Slide to « or » and let go.")
                .font(.plexSans(14, relativeTo: .callout))
                .fixedSize(horizontal: false, vertical: true)
            Text("The choices can vary by keyboard layout. Ordinary double quotes work the same way.")
                .font(.plexSans(13, relativeTo: .footnote))
                .foregroundStyle(.secondary)
        }
    }

    /// The one rule that catches people out: a quote closes on its own line.
    private var closeReminder: some View {
        Label {
            Text("**Close your quotes on the same line.** If a closing mark is missing, Coquille warns you and skips the rest of that line. Checking starts again on the next line. Quoted words stay in your entry, so they're still part of the English translation.")
                .font(.plexSans(14, relativeTo: .callout))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.orange)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 12))
    }
}

/// A small mono caps label in the brand color, as the painting labels use.
private struct SectionLabel: View {

    let text: String

    var body: some View {
        Text(text)
            .font(.plexMono(12, relativeTo: .caption))
            .tracking(0.96)
            .foregroundStyle(Color.brand)
    }
}

/// A rounded card that groups one section's content.
private struct HelpCard<Content: View>: View {

    var spacing: CGFloat = 10
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }
}

/// One row of the reference: the marks on the left, what they do on the right.
private struct ReferenceRow: View {

    let marks: String
    let meaning: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                marksText.frame(width: 170, alignment: .leading)
                meaningText
            }
            VStack(alignment: .leading, spacing: 4) {
                marksText
                meaningText
            }
        }
    }

    /// The marks, in mono so each one is easy to read.
    private var marksText: some View {
        Text(marks)
            .font(.plexMono(14, relativeTo: .callout))
            .foregroundStyle(Color.brand)
            .textSelection(.enabled)
    }

    /// What the marks do.
    private var meaningText: some View {
        Text(meaning)
            .font(.plexSans(14, relativeTo: .callout))
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    QuotesHelp()
}
