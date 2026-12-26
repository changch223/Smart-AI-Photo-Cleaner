//
//  MonthlyFinalView.swift
//  Free Photo CleanUp APP
//
//  月の決勝戦：アルバムの写真から「今月の 1 枚」を決める。ここでは何も削除しない
//

import SwiftUI

struct MonthlyFinalView: View {
    let month: String
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var router: Router

    @State private var ids: [String]?
    @State private var selected: [String] = []
    @State private var game: Tournament?
    @State private var settled = Set<String>()
    @State private var zoom: String?
    @State private var shareImage: Image?
    @State private var shareFailed = false
    @AppStorage(CardTheme.storageKey) private var storedTheme = ""   // 柄を変えたら描き直す

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if let game {
                if let winner = game.winner { winnerPage(winner) } else if let pair = game.pair { duelPage(game, pair) }
            } else if let ids {
                if ids.isEmpty { emptyPage } else { entryPage(ids) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(L("final_title"))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: Binding(get: { zoom != nil }, set: { if !$0 { zoom = nil } })) {
            if let zoom { PhotoViewer(id: zoom) }
        }
        .onChange(of: game.map { $0.canUndo && $0.winner == nil } ?? false, initial: true) { _, on in router.isGameInProgress = on }
        .task {
            guard ids == nil else { return }
            await store.refreshMissing()
            let live = store.liveIDs(inMonth: month)
            ids = live
            selected = Array(live.prefix(Tournament.maxEntries))
            if live.count <= Tournament.maxEntries, live.count >= 2 { start() }
        }
    }

    private func start() {
        game = Tournament(ids: selected)
        finishIfNeeded()
    }

    private func finishIfNeeded() {
        guard let game, let winner = game.winner else { return }
        store.setWinner(winner, month: month)
        Haptics.success()
        Analytics.log("final_finished", ["photos": game.matchCount + 1])
    }

    // MARK: 出場する写真を選ぶ（9 枚以上あるとき。1 枚だけの月は、そのまま決める）

    private func entryPage(_ ids: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(DayKey.monthTitle(month)).font(.system(.title, design: .rounded).weight(.bold))
                Text(ids.count == 1 ? L("final_single") : L("final_entries_hint", Tournament.maxEntries))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(ids, id: \.self) { entry($0) }
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(ids.count == 1 ? L("final_decide_single") : L("final_start", selected.count), action: start)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selected.isEmpty || (ids.count > 1 && selected.count < 2))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
        }
    }

    private func entry(_ id: String) -> some View {
        let on = selected.contains(id)
        return Button {
            Haptics.selection()
            if on { selected.removeAll { $0 == id } } else if selected.count < Tournament.maxEntries { selected.append(id) }
        } label: {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { AssetImage(id: id, side: 130) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    if on { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.brand, lineWidth: 4) }
                }
                .overlay(alignment: .topTrailing) {
                    if on { CornerBadge(systemName: "checkmark", color: .brand, size: 24).padding(6) }
                }
                .opacity(on ? 1 : 0.55)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(AssetMeta.dateString(id))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 対戦

    private func duelPage(_ g: Tournament, _ pair: (String, String)) -> some View {
        let ready = settled.contains(pair.0) && settled.contains(pair.1)
        return VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(L("final_question"))
                    .font(.system(.title, design: .rounded).weight(.bold))
                Text(g.isFinal ? L("final_last") : L("final_match", g.played + 1, g.matchCount))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .multilineTextAlignment(.center)
            GeometryReader { geo in
                let layout = geo.size.width > geo.size.height
                    ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
                layout {
                    card(pair.0, pair, ready)
                    card(pair.1, pair, ready)
                }
            }
            Button(L("pack_undo")) {
                Haptics.selection()
                withAnimation(.snappy(duration: 0.2)) { game?.undo() }
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(!g.canUndo)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func card(_ id: String, _ pair: (String, String), _ ready: Bool) -> some View {
        Button {
            Haptics.impact()
            withAnimation(.snappy(duration: 0.25)) { game?.choose(id, from: pair) }
            finishIfNeeded()
        } label: {
            DuelPhoto(id: id) { ok in
                settled.insert(id)
                if !ok { ReviewPrompt.noteTrouble() }
            }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!ready)
        .accessibilityLabel(L("pack_choose_a11y", AssetMeta.dateString(id)))
        .overlay(alignment: .topTrailing) { ZoomButton { zoom = id } }
        .id(id)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }

    // MARK: 結果

    private func winnerPage(_ id: String) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(L("final_winner", DayKey.monthTitle(month)))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                Color.clear.aspectRatio(0.9, contentMode: .fit)
                    .overlay { AssetImage(id: id, side: 400) }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        CornerBadge(systemName: "crown.fill", color: .brand, size: 48).padding(14)
                    }
                    .frame(maxWidth: 460)
                Text(L("final_kept"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                if let shareImage {
                    ShareLink(item: shareImage,
                              message: Text(verbatim: AppLink.message(L("final_winner", DayKey.monthTitle(month)), .winner)),
                              preview: SharePreview(L("final_winner", DayKey.monthTitle(month)), image: shareImage)) {
                        Label(L("calendar_share"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text(L("calendar_share_note")).font(.footnote).foregroundStyle(Color.secondary)
                } else if shareFailed {
                    Text(L("pack_photo_failed")).font(.footnote).foregroundStyle(Color.secondary)
                } else {
                    ProgressView().frame(minHeight: 50)
                    Text(L("calendar_share_note")).font(.footnote).hidden()   // 出たときに下のボタンがずれないように
                }
                Button(L("calendar_open")) { router.path = [.album, .calendar] }
                    .buttonStyle(GhostButtonStyle())
                Button(L("final_again")) {
                    settled = []
                    game = nil
                    if (ids?.count ?? 0) <= Tournament.maxEntries, selected.count >= 2 { start() }
                }
                .buttonStyle(GhostButtonStyle())
                Button(L("done_home")) { router.popToRoot() }
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .padding(16)
        }
        .task(id: id + storedTheme) {
            shareImage = nil
            shareFailed = false
            let photo = await SharePhotos.load([id], side: 1000)[id]
            guard !Task.isCancelled else { return }
            guard let photo else {
                shareFailed = true
                ReviewPrompt.noteTrouble()
                return
            }
            shareImage = SharePhotos.render(WinnerCard(month: month, photo: photo, theme: .current), scale: 3)
            shareFailed = shareImage == nil
        }
        .asksForReview(shareImage == nil ? nil : .final)   // 写真を読み込めたことを確かめてから
    }

    private var emptyPage: some View {
        VStack(spacing: 16) {
            CatIllustration(awake: false)
                .frame(width: 160, height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            Text(L("final_empty")).font(.headline)
            Button(L("done_home")) { router.popToRoot() }.buttonStyle(PrimaryButtonStyle())
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

/// 写真の右上に置く拡大ボタン
struct ZoomButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 32, height: 32)
                .background(Color.black.opacity(0.5), in: Circle())
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("grid_a11y_preview"))
    }
}
