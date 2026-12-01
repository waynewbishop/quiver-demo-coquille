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

/// The welcome tour's layout, shared by the About and Quotes and Notes windows.
///
/// On the Mac it's one 960 by 600 window: the stage in a tinted panel on the left, and on
/// the right the header, the page's text and the footer. On iPhone and iPad the header
/// and a close button run across the top, the stage sits in a rounded card, and the page's
/// text and the footer follow. Only at the accessibility text sizes does the page scroll.
struct TourFrame<Header: View, Stage: View, Page: View, Footer: View>: View {

    /// The button at the top right on iPhone and iPad, such as Done.
    let closeLabel: String
    /// What the top-right button does.
    let close: () -> Void
    @ViewBuilder let header: Header
    @ViewBuilder let stage: Stage
    @ViewBuilder let page: Page
    @ViewBuilder let footer: Footer

    #if !os(macOS)
    /// The text size, which decides whether the page needs to scroll.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    /// Creates the frame from its header, stage, page and footer.
    init(
        closeLabel: String = "Done",
        close: @escaping () -> Void,
        @ViewBuilder header: () -> Header,
        @ViewBuilder stage: () -> Stage,
        @ViewBuilder page: () -> Page,
        @ViewBuilder footer: () -> Footer
    ) {
        self.closeLabel = closeLabel
        self.close = close
        self.header = header()
        self.stage = stage()
        self.page = page()
        self.footer = footer()
    }

    #if os(macOS)
    var body: some View {
        HStack(spacing: 0) {
            stage
                .padding(28)
                .frame(width: 500)
                .frame(maxHeight: .infinity)
                .background(.quaternary.opacity(0.35))
                .overlay(alignment: .trailing) { Divider() }

            VStack(alignment: .leading, spacing: 0) {
                header
                page
                Spacer(minLength: 16)
                footer
            }
            .padding(EdgeInsets(top: 44, leading: 40, bottom: 24, trailing: 40))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 960, height: 600)
        .background(Color.frenchPaper)
        .tint(.brand)
    }
    #else
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                header
                Spacer()
                Button(closeLabel, action: close)
                    .font(.plexSans(15, weight: .medium, relativeTo: .body))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
            }
            .frame(minHeight: 44)
            .padding(.leading, 24)
            .padding(.trailing, 20)

            if dynamicTypeSize.isAccessibilitySize {
                ScrollView { content }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                content
                    .frame(maxHeight: .infinity, alignment: .top)
            }

            footer
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .padding(.top, 8)
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color.frenchPaper.ignoresSafeArea())
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .tint(.brand)
    }

    /// The stage card, then the page's text.
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            stage
                .padding(20)
                .frame(height: 320)
                .frame(maxWidth: .infinity)
                .background(.quaternary.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.separator))
                .padding(.horizontal, 20)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 10) {
                page
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 12)
        }
    }
    #endif
}

/// A page heading in the tour's type: 28 points on the Mac, 26 on iPhone and iPad.
struct TourTitle: View {

    let text: String

    /// Creates a heading showing `text`.
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            #if os(macOS)
            .font(.plexSans(28, weight: .medium, relativeTo: .largeTitle))
            .padding(.top, 10)
            #else
            .font(.plexSans(26, weight: .medium, relativeTo: .largeTitle))
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A page's explanation in the tour's type, in the secondary color.
struct TourBody: View {

    let text: String

    /// Creates an explanation showing `text`.
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            #if os(macOS)
            .font(.plexSans(15, relativeTo: .body))
            .lineSpacing(4)
            .padding(.top, 14)
            #else
            .font(.plexSans(16, relativeTo: .body))
            .lineSpacing(3)
            #endif
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The small mono caps label the tour puts above its heading, such as "1 OF 3".
struct TourStepLabel: View {

    let text: String

    /// Creates a label showing `text`.
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.plexMono(12, weight: .medium, relativeTo: .caption))
            .tracking(1)
            .foregroundStyle(.secondary)
    }
}

/// A keycap or a short code beside what it does, as the tour lists its shortcuts.
struct TourKeyRows: View {

    let rows: [(key: String, action: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.key) { row in
                HStack(spacing: 12) {
                    KeyCap(row.key)
                    Text(row.action)
                        .font(.plexSans(14, relativeTo: .callout))
                }
            }
        }
        .padding(.top, 20)
    }
}

/// The tour's page dots, with the current page drawn wide.
struct TourPageDots: View {

    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: index == current ? 22 : 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

/// A white card on the stage, holding a sample of writing.
struct TourSampleCard<Content: View>: View {

    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
    }
}
