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
    @EnvironmentObject private var purchase: PurchaseManager
    @AppStorage(CardTheme.storageKey) private var storedTheme = ""
    @State private var isReady = false
    @ObservedObject private var meta = AssetMeta.shared
    @State private var zoom: String?

    private struct Month: Identifiable {
        let id: String
        let title: String
        let ids: [String]
    }

    private var months: [Month] {
        guard isReady else { return [] }
        let entries = store.data.album.filter { !store.missing.contains($0.id) }.sorted { $0.chosenAt > $1.chosenAt }
        let grouped = Dictionary(grouping: entries) { String(GameData.dayKey($0.chosenAt).prefix(7)) }
        return grouped.keys.sorted(by: >).map { key in
            let list = grouped[key] ?? []
            return Month(id: key, title: list[0].chosenAt.formatted(.dateTime.year().month(.wide)), ids: list.map(\.id))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("album_title")).font(.system(.title, design: .rounded).weight(.bold))
                    HStack {
                        stat("\(store.data.points)", L("result_points"))
                        stat("\(store.data.daysPlayed(inMonthOf: Date()))", L("album_days"))
                    }
                }
                .modifier(ThemedCard(theme: .current(stored: storedTheme, owned: purchase.ownsThemes)))

                if isReady, !store.data.album.isEmpty {
                    ResultCard(icon: "calendar", tint: .brand, title: L("calendar_title"), subtitle: L("calendar_card")) {
                        router.push(.calendar)
                    }
                }

                if isReady && months.isEmpty {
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
                        page(m)
                        if m.ids.count >= 2 {
                            Button(store.winner(ofMonth: m.id) == nil ? L("final_decide") : L("final_again")) {
                                router.push(.final(month: m.id))
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("album_title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.refreshMissing()
            isReady = true }
        .fullScreenCover(isPresented: Binding(get: { zoom != nil }, set: { if !$0 { zoom = nil } })) {
            if let zoom { PhotoViewer(id: zoom) }
        }
    }

    /// 今月の 1 枚（まだなら最新の 1 枚）を大きく、残りを 3 列で
    private func page(_ m: Month) -> some View {
        let winner = store.winner(ofMonth: m.id)
        let ids = [winner].compactMap { $0 } + m.ids.filter { $0 != winner }
        return VStack(spacing: 6) {
            if let first = ids.first {
                tile(first, m.id, ratio: 1.4, side: 400)
                    .overlay(alignment: .topLeading) {
                        if winner != nil { CornerBadge(systemName: "crown.fill", color: .brand, size: 32).padding(10) }
                    }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(ids.dropFirst(), id: \.self) { tile($0, m.id, ratio: 1, side: 130) }
            }
        }
    }

    private func tile(_ id: String, _ month: String, ratio: CGFloat, side: CGFloat) -> some View {
        Button { zoom = id } label: {
            Color.clear.aspectRatio(ratio, contentMode: .fit)
                .overlay { AssetImage(id: id, side: side) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(AssetMeta.dateString(id))
        .contextMenu {
            if store.winner(ofMonth: month) != id {
                Button(L("final_make_winner"), systemImage: "crown") { store.setWinner(id, month: month) }
            }
            Button(L("album_remove"), systemImage: "minus.circle") { store.removeFromAlbum(id) }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
            Text(label).font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
