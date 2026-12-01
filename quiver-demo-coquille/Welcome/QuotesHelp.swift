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

/// One page of the Quotes and Notes help.
private enum QuotesPage: Int, CaseIterable {
    case quotes
    case notes
    case typing

    /// "2 OF 3".
    var step: String { "\(rawValue + 1) OF \(Self.allCases.count)" }

    /// The page's heading.
    var title: String {
        switch self {
        case .quotes: "Quote what shouldn't be checked."
        case .notes: "Leave yourself a note."
        case .typing: "Typing « and »."
        }
    }

    /// The page's explanation, shorter on iPhone and iPad so every page fits.
    var body: String {
        switch self {
        case .quotes:
            #if os(macOS)
            return "A name, a title, a line of someone else's dialogue. Wrap it in quotation marks and Coquille leaves it alone while it checks the French around it. Close each quote on the same line: if the closing mark is missing, Coquille warns you and skips the rest of that line."
            #else
            return "Names, titles and dialogue in quotes are skipped. The French around them is still checked. Close each quote on the same line."
            #endif
        case .notes:
            #if os(macOS)
            return "Notes stay out of checking, playback and translation. Start one with //: to ask a teacher or another learner, and it travels with your draft when you use Share Text."
            #else
            return "Notes after // aren't checked. Start one with //: to ask your reviewer."
            #endif
        case .typing:
            #if os(macOS)
            return "On a U.S. keyboard, Option-\\ types « and Option-Shift-\\ types ». On iPhone or iPad, tap 123, then touch and hold the double-quote key."
            #else
            return "Tap 123, then touch and hold the double-quote key. Slide to « or » and let go. Ordinary double quotes work too."
            #endif
        }
    }

    /// The marks or keys this page teaches, shown on the Mac as the tour shows its shortcuts.
    var keys: [(key: String, action: String)] {
        switch self {
        case .quotes: [("« … »", "French quotation marks"), ("“…”  \"…\"", "Ordinary quotes work too")]
        case .notes: [("//  /* */", "A note just for you"), ("//: natural", "A question for your reviewer")]
        case .typing: [("⌥\\", "Opening «"), ("⇧⌥\\", "Closing »")]
        }
    }
}

/// A short guide to the text Coquille leaves alone, quoted words and `//` notes, paged in
/// the welcome tour's layout.
///
/// Separate from the welcome tour, which stays about writing a first entry.
struct QuotesHelp: View {

    /// The Mac window's ID, opened from Help › Quotes and Notes.
    static let windowID = "quotes-help"

    @Environment(\.dismiss) private var dismiss
    @State private var page = QuotesPage.quotes

    var body: some View {
        TourFrame(close: { dismiss() }) {
            TourStepLabel(page.step)
        } stage: {
            QuotesStage(page: page)
                .id(page)
        } page: {
            TourTitle(page.title)
            TourBody(page.body)
            #if os(macOS)
            TourKeyRows(rows: page.keys)
            #endif
        } footer: {
            footer
        }
    }

    /// The label on the forward button.
    private var nextLabel: String {
        if page == .typing { return "Done" }
        #if os(macOS)
        return "Continue"
        #else
        return "Next"
        #endif
    }

    /// Goes to the next page, or closes the help from the last.
    private func forward() {
        if let next = QuotesPage(rawValue: page.rawValue + 1) {
            withAnimation(.snappy(duration: 0.25)) { page = next }
        } else {
            dismiss()
        }
    }

    /// Goes back a page.
    private func back() {
        if let previous = QuotesPage(rawValue: page.rawValue - 1) {
            withAnimation(.snappy(duration: 0.25)) { page = previous }
        }
    }

    private var dots: some View {
        TourPageDots(count: QuotesPage.allCases.count, current: page.rawValue)
    }

    #if os(macOS)
    /// The dots, Back and Continue, as at the foot of the tour.
    private var footer: some View {
        HStack(spacing: 10) {
            Spacer()
            dots
                .padding(.trailing, 8)
            if page != .quotes {
                Button("Back", action: back)
                    .controlSize(.large)
            }
            Button(nextLabel, action: forward)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
    }
    #else
    /// The dots, then Back and a full-width Next, as at the foot of the tour.
    private var footer: some View {
        VStack(spacing: 16) {
            dots
            HStack(spacing: 10) {
                if page != .quotes {
                    Button("Back", action: back)
                        .font(.plexSans(17, weight: .medium, relativeTo: .body))
                        .frame(minHeight: 50)
                        .padding(.horizontal, 22)
                }
                Button(action: forward) {
                    Text(nextLabel)
                        .font(.plexSans(17, weight: .medium, relativeTo: .body))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }
    #endif
}

/// The demonstration on each page's stage.
private struct QuotesStage: View {

    let page: QuotesPage

    var body: some View {
        switch page {
        case .quotes: quotes
        case .notes: notes
        case .typing: typing
        }
    }

    /// A sentence with a quoted word left alone and a mistake beside it still underlined.
    private var quotes: some View {
        TourSampleCard(spacing: 18) {
            Text("Samedi, nous avons fait un \(Text("« potluck »").foregroundStyle(Color.brand)) chez Marie et j'ai apporté \(Text("une").underline(color: .red)) gâteau.")
                .font(.cormorant(sampleSize, weight: .medium, relativeTo: .title2))
                .fixedSize(horizontal: false, vertical: true)
            #if os(macOS)
            VStack(alignment: .leading, spacing: 8) {
                legend("Quoted, so not checked", color: .brand)
                legend("Everything around it is still checked", color: .red)
            }
            #endif
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example: the quoted word potluck isn't checked, and the mistake une gâteau is still underlined.")
    }

    /// A sentence followed by a private note and a note for a reviewer.
    private var notes: some View {
        TourSampleCard {
            Text("Samedi, j'ai fait les courses au marché.")
                .font(.cormorant(sampleSize, weight: .medium, relativeTo: .title2))
                .fixedSize(horizontal: false, vertical: true)
            Text("// first time using « faire les courses »")
                .font(.plexMono(13, weight: .medium, relativeTo: .callout))
                .foregroundStyle(.secondary)
            Text("//: natural — would a French speaker say this?")
                .font(.plexMono(13, weight: .medium, relativeTo: .callout))
                .foregroundStyle(Color.brand)
        }
        .accessibilityElement(children: .combine)
    }

    #if os(macOS)
    /// The two Mac shortcuts as large keycaps.
    private var typing: some View {
        VStack(spacing: 22) {
            keys(["⌥", "\\"], make: "«")
            keys(["⇧", "⌥", "\\"], make: "»")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Option backslash types «. Option Shift backslash types ».")
    }

    /// One shortcut: its keys, an arrow and the mark it types.
    private func keys(_ caps: [String], make mark: String) -> some View {
        HStack(spacing: 10) {
            ForEach(caps, id: \.self) { cap in
                Text(cap)
                    .font(.plexMono(20, weight: .medium, relativeTo: .title3))
                    .frame(minWidth: 64, minHeight: 56)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
            }
            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            Text(mark)
                .font(.cormorant(fixed: 44, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(width: 40)
        }
    }
    #else
    /// The double-quote key with its press-and-hold choices, « picked.
    private var typing: some View {
        VStack(spacing: 14) {
            Text("\"")
                .font(.system(size: 22))
                .frame(width: 44, height: 52)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack(spacing: 6) {
                ForEach(["“", "«", "»", "„"], id: \.self) { mark in
                    Text(mark)
                        .font(.cormorant(fixed: 28, weight: .medium))
                        .foregroundStyle(mark == "«" ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: 38, height: 44)
                        .background(mark == "«" ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Touch and hold the double-quote key, then slide to «.")
    }
    #endif

    /// The sample sentence's size: larger in the Mac's wider stage.
    private var sampleSize: Double {
        #if os(macOS)
        26
        #else
        23
        #endif
    }

    /// One line of the legend under the sample.
    private func legend(_ text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
        .font(.plexSans(13, weight: .medium, relativeTo: .footnote))
        .foregroundStyle(.secondary)
    }
}

#Preview {
    QuotesHelp()
}
