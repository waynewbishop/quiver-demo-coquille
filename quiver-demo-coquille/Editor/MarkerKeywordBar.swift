// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI

/// The keywords that could finish the review marker being typed, shown under the editor.
/// Once a keyword is finished, its description takes the place of the list.
struct MarkerKeywordBar: View {

    let model: EditorModel

    var body: some View {
        let keywords = model.offeredMarkerKeywords
        let description = model.markerDescription
        if !keywords.isEmpty || description != nil {
            VStack(spacing: 0) {
                Divider()
                if !keywords.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(keywords, id: \.self) { keyword in
                                Button(keyword) { model.completeMarker(with: keyword) }
                                    .font(.plexMono(14, relativeTo: .callout))
                                    .accessibilityLabel("Marker: \(keyword)")
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    .buttonStyle(.bordered)
                } else if let description {
                    Text(description)
                        .font(.plexMono(14, relativeTo: .callout))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }
        }
    }
}
