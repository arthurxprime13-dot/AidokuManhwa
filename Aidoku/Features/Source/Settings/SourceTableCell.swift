//
//  SourceTableCell.swift
//  Aidoku
//
//  Created by Skitty on 8/18/23.
//

import SwiftUI
import AidokuRunner

struct SourceTableCell: View {
    let source: AidokuRunner.Source
    @AppStorage(FavoriteNavigation.domainKey) private var domain = "e-hentai.org"

    var body: some View {
        HStack(spacing: 12) {
            SourceIconView(sourceId: source.key, imageUrl: source.imageUrl)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(FavoriteNavigation.name(source.name, key: source.key, domain: domain))
                    Text("v\(source.version)")
                        .foregroundStyle(.secondary)

                    if source.contentRating != .safe {
                        let (text, background) = if source.contentRating == .containsNsfw {
                            ("17+", Color.orange.opacity(0.3))
                        } else {
                            ("18+", Color.red.opacity(0.3))
                        }

                        Text(text)
                            .foregroundStyle(.secondary)
                            .font(.system(size: 10))
                            .padding(.vertical, 3)
                            .padding(.horizontal, 5)
                            .background(background)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(.leading, 3)
                    }
                }
                Text(
                    SourceLanguage.displayName(for: SourceLanguage.primaryCode(for: source.languages))
                )
                .foregroundStyle(.secondary)
            }
            .font(.system(size: 16))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
