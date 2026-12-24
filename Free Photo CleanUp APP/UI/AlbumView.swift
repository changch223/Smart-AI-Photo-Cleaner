//
//  AlbumView.swift
//  Free Photo CleanUp APP
//
//  ベストアルバム：パックで選んだ写真を、選んだ月ごとに並べる
//

import SwiftUI

struct AlbumView: View {
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var router: Router
    @State private var live: Set<String>?
    @ObservedObject private var meta = AssetMeta.shared
    @State private var zoom: String?

    private struct Month: Identifiable {
        let id: String
        let title: String
        let ids: [String]
    }

    private var months: [Month] {
        guard let live else { return [] }
        let entries = store.data.album.filter { live.contains($0.id) }.sorted { $0.chosenAt > $1.chosenAt }
        let grouped = Dictionary(grouping: entries) { String(GameData.dayKey($0.chosenAt).prefix(7)) }
        return grouped.keys.sorted(by: >).map { key in
            let list = grouped[key] ?? []
            return Month(id: key, title: list[0].chosenAt.formatted(.dateTime.year().month(.wide)), ids: list.map(\.id))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    stat("\(store.data.points)", L("result_points"))
                    stat("\(store.data.daysPlayed(inMonthOf: Date()))", L("album_days"))
                }
                .cardSurface(padding: 16)

                if live != nil && months.isEmpty {
                    VStack(spacing: 14) {
                        CatIllustration()
                            .frame(width: 150, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        Text(L("album_empty"))
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                        Button(L("pack_play")) {
                            // 下に前のパックが残っていても、新しいパックを開く
                            router.popToRoot()
                            Task {
                                try? await Task.sleep(nanoseconds: 600_000_000)
                                if router.path.isEmpty { router.push(.pack) }
                            }
                        }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                }

                ForEach(months) { m in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(m.title).font(.system(.title2, design: .rounded).weight(.bold))
                        page(m.ids)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("album_title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { live = await DeletionService.existingIDs(among: store.data.album.map(\.id)) }
        .fullScreenCover(isPresented: Binding(get: { zoom != nil }, set: { if !$0 { zoom = nil } })) {
            if let zoom { PhotoViewer(id: zoom) }
        }
    }

    /// 最新の 1 枚を大きく、残りを 3 列で
    private func page(_ ids: [String]) -> some View {
        VStack(spacing: 6) {
            if let first = ids.first { tile(first, ratio: 1.4, side: 400) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(ids.dropFirst(), id: \.self) { tile($0, ratio: 1, side: 130) }
            }
        }
    }

    private func tile(_ id: String, ratio: CGFloat, side: CGFloat) -> some View {
        Button { zoom = id } label: {
            Color.clear.aspectRatio(ratio, contentMode: .fit)
                .overlay { AssetImage(id: id, side: side) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(AssetMeta.dateString(id))
        .contextMenu {
            Button(L("album_remove"), systemImage: "minus.circle") { store.removeFromAlbum(id) }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(Color.brand).monospacedDigit()
            Text(label).font(.footnote).foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
