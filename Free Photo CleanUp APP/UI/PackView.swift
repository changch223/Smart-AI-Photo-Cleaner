//
//  PackView.swift
//  Free Photo CleanUp APP
//
//  今日のパック：どっちを選ぶ？ → 答え合わせ → 結果 → （任意で）整理候補の確認と削除
//

import SwiftUI

struct PackView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var store: GameStore

    @State private var session: PackSession?
    @State private var isLoading = true
    @State private var isRevealing = false
    @State private var loaded = Set<String>()
    @State private var failed = Set<String>()
    @State private var loadedToken: Int?
    @ObservedObject private var meta = AssetMeta.shared   // 日付が取得できたら再描画
    @State private var zoom: ZoomTarget?
    @State private var showDiscard = false
    @State private var asking: AskTarget?
    @AppStorage(CardTheme.storageKey) private var storedTheme = ""   // 柄を変えたら描き直す
    @State private var showCandidates = false
    @State private var shareImage: Image?
    @State private var packToken = 0
    @State private var restored = Set<String>()   // 整理候補から「残す」に戻した写真

    private struct ZoomTarget: Identifiable { let id: String }
    private struct AskTarget: Identifiable { let ids: [String]; var id: String { ids.joined() } }

    /// いま見せている 2 枚。両方が表示できているときだけ、友だちに聞ける
    private var askable: AskTarget? {
        guard let s = session, s.stage == .duel, !isRevealing, let a = s.duel.champion, let b = s.duel.challenger,
              loaded.isSuperset(of: [a, b]) else { return nil }
        return AskTarget(ids: [a, b])
    }

    private var hasProgress: Bool {
        guard let session else { return false }
        return session.stage != .result && session.canUndo
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let session {
                switch session.stage {
                case .duel: duelPage(session)
                case .reveal: revealPage(session)
                case .result: resultPage(session).asksForReview(.pack)
                }
            } else {
                emptyPage
            }
        }
        .navigationTitle(L("pack_title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L("close")) { close() }
                    .frame(minHeight: 44)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let session, session.stage == .duel, !isLoading {
                    Button { asking = askable } label: {
                        Image(systemName: "person.2.wave.2").frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(askable == nil)
                    .accessibilityLabel(L("ask_title"))
                }
                if let session, session.stage != .result {
                    Text(L("review_position", session.index + 1, session.rounds.count))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .confirmationDialog(L("pack_leave_title"), isPresented: $showDiscard, titleVisibility: .visible) {
            Button(L("pack_leave"), role: .destructive) {
                if let session {
                    Analytics.log("pack_left", ["stage": session.stage == .reveal ? "reveal" : "duel", "round": session.index + 1])
                }
                router.popToRoot()
            }
            Button(L("review_continue"), role: .cancel) {}
        }
        .fullScreenCover(item: $zoom) { PhotoViewer(id: $0.id) }
        .sheet(item: $asking) { AskFriendView(ids: $0.ids) }
        .navigationDestination(isPresented: $showCandidates) {
            if let session { PackCandidatesView(results: session.results, restored: $restored) }
        }
        .onChange(of: hasProgress || showCandidates, initial: true) { _, on in router.isGameInProgress = on }
        .task(id: packToken) { await load() }
        // 「まだ写真がありません」の間に似た写真が見つかったら、そのままパックを始める
        .onChange(of: engine.similarGroups.isEmpty) { _, isEmpty in
            if !isEmpty, !isLoading, session == nil { packToken += 1 }
        }
    }

    private func close() {
        if hasProgress { showDiscard = true; return }
        if let session, session.stage != .result { Analytics.log("pack_left", ["stage": "start", "round": 1]) }
        router.popToRoot()
    }

    // MARK: 読み込みと進行

    private func load() async {
        // アルバムや整理候補から戻ったときは、今のパックをそのまま見せる
        guard loadedToken != packToken else { return }
        let token = packToken
        isLoading = true
        shareImage = nil
        loaded = []
        failed = []
        restored = []
        let rounds = await PackBuilder.make()
        guard !Task.isCancelled else { return }
        session = PackSession(rounds: rounds)
        loadedToken = token
        isLoading = false
        Analytics.log("pack_started", ["rounds": rounds.count, "similar": rounds.filter { $0.kind == .similar }.count])
        // 答え合わせを待たせないよう、先に計算しておく（結果は BestShotPicker がキャッシュする）
        for r in rounds { _ = await BestShotPicker.pick(from: r.contenders) }
        #if DEBUG
        await autoplay()
        #endif
    }

    /// a, b: ボタンを描いたときに見せていた 2 枚
    private func choose(_ choice: Duel.Choice, _ a: String?, _ b: String?) {
        guard !isRevealing, let current = session, current.stage == .duel, current.duel.isShowing(a, b),
              loaded.union(failed).isSuperset(of: [a, b].compactMap { $0 }) else { return }
        Haptics.impact()
        var choice = choice
        // 読み込めなかった写真は勝たせず、必ず残す
        let keepLoser = [a, b].contains { $0.map(failed.contains) ?? false }
        if choice == .both, let a, let b, failed.contains(a), !failed.contains(b) { choice = .challenger }
        withAnimation(.snappy(duration: 0.25)) { session?.choose(choice, keepLoser: keepLoser) }
        guard let s = session, s.duel.isFinished else { return }
        isRevealing = true
        Task {
            let best = await BestShotPicker.pick(from: s.round.contenders)
            // お気に入りとベストアルバムの写真は、負けても残す
            let protected = await BestShotPicker.currentFavorites(in: s.round.contenders).union(store.albumIDs)
            let unseen = failed.union(Set(s.round.contenders).subtracting(loaded))
            Haptics.success()
            withAnimation(.snappy(duration: 0.3)) { session?.reveal(best: best, favorites: protected, unseen: unseen) }
            isRevealing = false
        }
    }

    private func advance() {
        guard session?.stage == .reveal else { return }
        withAnimation(.snappy(duration: 0.25)) { session?.advance() }
        guard let s = session, s.stage == .result else { return }
        store.record(s.results)
        shareImage = ShareCard.render(type: PackLogic.tasteType(s.results), results: s.results, theme: .current)
        Analytics.log("pack_finished", ["rounds": s.results.count, "matches": s.results.filter(\.matchesAI).count])
    }

    private func undo() {
        guard !isRevealing else { return }
        Haptics.selection()
        withAnimation(.snappy(duration: 0.2)) { session?.undo() }
    }

    private func kindText(_ round: PackRound) -> String {
        switch round.kind {
        case .similar: return L("pack_kind_similar")
        case .memory(let years): return years == 1 ? L("pack_kind_memory_one") : L("pack_kind_memory", years)
        case .recent: return L("pack_kind_recent")
        }
    }

    // MARK: 対戦

    private func duelPage(_ s: PackSession) -> some View {
        let duel = s.duel
        // 両方の読み込みが終わってから選べる。失敗した写真自体は選べない
        let settled = loaded.union(failed)
        let shown = [duel.champion, duel.challenger].compactMap { $0 }
        let ready = !duel.isFinished && settled.isSuperset(of: shown)
        let canReject = ready && failed.isDisjoint(with: shown) && !isRevealing
        return VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(duel.isLastOne ? L("pack_question_one") : L("pack_question"))
                    .font(.system(.title, design: .rounded).weight(.bold))
                Text(L("pack_round_info", kindText(s.round), min(duel.matchNumber, duel.matchCount), duel.matchCount))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .multilineTextAlignment(.center)

            GeometryReader { geo in
                let layout = geo.size.width > geo.size.height
                    ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
                layout {
                    if let champion = duel.champion {
                        contender(champion, label: duel.isChampionJudged ? L("pack_champion") : nil, ready: ready) {
                            choose(.champion, champion, duel.challenger)
                        }
                    }
                    if let challenger = duel.challenger {
                        contender(challenger, label: duel.isChampionJudged ? L("pack_challenger") : nil, ready: ready) {
                            choose(.challenger, duel.champion, challenger)
                        }
                    }
                }
            }
            .overlay { if isRevealing { ProgressView().controlSize(.large) } }

            HStack(spacing: 10) {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward").font(.headline).frame(width: 48, height: 48)
                }
                .foregroundStyle(Color.brand)
                .opacity(s.canUndo && !isRevealing ? 1 : 0.35)
                .disabled(!s.canUndo || isRevealing)
                .accessibilityLabel(L("pack_undo"))
                Button(duel.isLastOne ? L("pack_keep_one") : L("pack_both")) { choose(.both, duel.champion, duel.challenger) }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!ready || isRevealing)
                Button(duel.isLastOne ? L("pack_reject_one") : L("pack_neither")) { choose(.neither, duel.champion, duel.challenger) }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!canReject)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func contender(_ id: String, label: String?, ready: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DuelPhoto(id: id) { ok in
                if ok { loaded.insert(id); failed.remove(id) } else { failed.insert(id); ReviewPrompt.noteTrouble() }
            }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1)
                }
                .overlay(alignment: .bottomLeading) {
                    if let label {
                        CapsuleLabel(text: label, fill: .brand, foreground: .onBrand).padding(10)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!ready || isRevealing || failed.contains(id))
        .accessibilityLabel(L("pack_choose_a11y", AssetMeta.dateString(id)))
        .overlay(alignment: .topTrailing) {
            ZoomButton { zoom = ZoomTarget(id: id) }
        }
        .id(id)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }

    private func undoButton(_ s: PackSession) -> some View {
        Button(L("pack_undo"), action: undo)
            .buttonStyle(GhostButtonStyle())
            .disabled(!s.canUndo || isRevealing)
    }

    // MARK: 答え合わせ

    @ViewBuilder
    private func revealPage(_ s: PackSession) -> some View {
        if let r = s.results.last {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        Text(revealTitle(r))
                            .font(.system(.title, design: .rounded).weight(.bold))
                            .multilineTextAlignment(.center)
                        if r.picks.count == 1 {
                            HStack(alignment: .top, spacing: 12) {
                                revealPhoto(r.picks[0], L("reveal_you"))
                                if let ai = r.aiPick { revealPhoto(ai, L("reveal_ai")) }
                            }
                        } else {
                            // 複数残した・1 枚も残さなかった：勝者を決めつけず、そのまま並べる
                            let photos = r.picks.isEmpty ? (r.candidates.isEmpty ? r.round.contenders : r.candidates) : r.picks
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                                ForEach(photos, id: \.self) { id in
                                    revealPhoto(id, id == r.aiPick && !r.picks.isEmpty ? L("reveal_ai") : nil)
                                        .opacity(r.candidates.contains(id) ? 0.5 : 1)
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            if let reason = r.reason, let ai = r.aiPick, r.picks.count == 1 || r.picks.contains(ai) {
                                Text(L("reveal_reason", reason.text)).font(.headline)
                            }
                            if !r.picks.isEmpty {
                                Text(r.picks.count > 1 ? L("reveal_multi_body") : r.matchesAI ? L("reveal_same_body") : L("reveal_yours_body"))
                                    .font(.subheadline)
                            }
                            Text(r.candidates.isEmpty ? L("reveal_kept_all")
                                 : r.kept.isEmpty ? L("reveal_none_body", r.candidates.count)
                                 : L("reveal_candidates", r.kept.count, r.candidates.count))
                                .font(.subheadline)
                                .foregroundStyle(Color.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface(padding: 16)
                    }
                    .padding(16)
                }
                VStack(spacing: 10) {
                    Button(s.isLastRound ? L("reveal_result") : L("reveal_next"), action: advance)
                        .buttonStyle(PrimaryButtonStyle())
                    undoButton(s)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    private func revealTitle(_ r: RoundResult) -> String {
        if r.picks.count == 1 { return r.matchesAI ? L("reveal_same") : L("reveal_yours") }
        if r.picks.isEmpty, !r.candidates.isEmpty { return L("reveal_none") }
        return L("reveal_multi", max(r.picks.count, r.kept.count))
    }

    private func revealPhoto(_ id: String, _ caption: String?) -> some View {
        VStack(spacing: 8) {
            Color.clear.aspectRatio(0.8, contentMode: .fit)
                .overlay { AssetImage(id: id, side: 240) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let caption { Text(caption).font(.subheadline.weight(.semibold)) }
        }
        .frame(maxWidth: 240)
        .accessibilityElement(children: .combine)
    }

    // MARK: 結果

    private func resultPage(_ s: PackSession) -> some View {
        let type = PackLogic.tasteType(s.results)
        let candidates = s.results.flatMap(\.candidates).count
        // 各組から 1 枚ずつ先に並べる
        let albumPicks = s.results.compactMap(\.picks.first) + s.results.flatMap { $0.picks.dropFirst() }
        return ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("result_label")).font(.subheadline)
                        Text(type.title).font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .minimumScaleFactor(0.7)
                        Text(type.detail).font(.subheadline)
                    }
                    HStack(spacing: 8) {
                        ForEach(albumPicks.prefix(3), id: \.self) { id in
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { AssetImage(id: id, side: 120) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .frame(maxWidth: 120)
                        }
                    }
                    .accessibilityHidden(true)
                    ResultNumbers(results: s.results)
                }
                .fixedSize(horizontal: false, vertical: true)
                .modifier(ThemedCard(theme: .current(stored: storedTheme, owned: PurchaseManager.shared.ownsThemes)))

                if let shareImage {
                    ShareLink(item: shareImage, message: Text(verbatim: AppLink.message(L("share_title", type.title), .result)),
                              preview: SharePreview(L("share_title", type.title), image: shareImage)) {
                        Label(L("result_share"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text(L("result_share_note"))
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }

                if !albumPicks.isEmpty {
                    ResultCard(icon: "book.closed", tint: .brand, title: L("album_title"),
                               subtitle: L("result_album_added")) { router.push(.album) }
                }

                if !store.data.taste.log.isEmpty {
                    ResultCard(icon: "heart.text.square", tint: .brand, title: L("learn_title"),
                               subtitle: store.data.taste.title) { router.push(.taste) }
                }

                if candidates > 0 {
                    ResultCard(icon: "tray", tint: .caution, title: L("result_candidates", candidates),
                               subtitle: L("result_candidates_sub")) { showCandidates = true }
                }

                if !failed.isEmpty {
                    Link(L("settings_help"), destination: AppLink.support).font(.subheadline).frame(minHeight: 44)
                }

                Button(L("result_again")) { packToken += 1 }
                    .buttonStyle(GhostButtonStyle())
                Button(L("done_home")) { router.popToRoot() }
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .padding(16)
        }
    }

    private var emptyPage: some View {
        VStack(spacing: 16) {
            CatIllustration(awake: false)
                .frame(width: 160, height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            Text(L("pack_empty_title")).font(.title3.weight(.bold))
            Text(engine.phase == .scanning ? L("pack_empty_scanning") : L("pack_empty_body"))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            Button(L("done_home")) { router.popToRoot() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }

    #if DEBUG
    /// 撮影・確認用: `-packAuto <n>` で n 回だけ自動で進める（末尾が最新）
    private func autoplay() async {
        let steps = UserDefaults.standard.integer(forKey: "packAuto")
        for i in 0..<max(0, steps) {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let s = session else { return }
            switch s.stage {
            case .duel: choose(i % 2 == 0 ? .challenger : .champion, s.duel.champion, s.duel.challenger)
            case .reveal: advance()
            case .result: return
            }
        }
    }
    #endif
}

struct ResultNumbers: View {
    let results: [RoundResult]

    var body: some View {
        let compared = results.filter(\.isCompared)
        HStack(alignment: .top) {
            number("\(results.count * PackLogic.pointsPerRound)", L("result_points"))
            number(compared.isEmpty ? "–" : "\(compared.filter(\.matchesAI).count)/\(compared.count)", L("result_matches"))
            number("\(results.reduce(0) { $0 + $1.kept.count })", L("result_kept"))
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
            Text(label).font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension TasteType {
    var title: String { L("taste_\(rawValue)") }
    var detail: String { L("taste_\(rawValue)_body") }
}

extension BestShotReason {
    var text: String {
        switch self {
        case .favorite: return L("review_reason_favorite")
        case .sharpest: return L("review_reason_sharpest")
        case .bestFace: return L("review_reason_face")
        case .overall: return L("review_reason_overall")
        }
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 全体が見えるように収め、余白は同じ写真をぼかして埋める。表示できるまでは選べない
struct DuelPhoto: View {
    let id: String
    let onSettled: (Bool) -> Void
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var didFail = false

    var body: some View {
        Color.surfaceAlt
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: 24).opacity(0.5)
                }
            }
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if didFail {
                    Label(L("pack_photo_failed"), systemImage: "icloud.slash")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .task(id: id) {
                let px = UIScreen.main.bounds.width * displayScale
                let result = await PhotoImageLoader.shared.image(for: id, targetSize: CGSize(width: px, height: px), contentMode: .aspectFit)
                guard !Task.isCancelled else { return }
                image = result
                didFail = result == nil
                onSettled(result != nil)
            }
    }
}

// MARK: - 整理候補の確認

struct PackCandidatesView: View {
    let results: [RoundResult]
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var router: Router
    @Binding var restored: Set<String>
    @ObservedObject private var meta = AssetMeta.shared
    @State private var isDeleting = false
    @State private var notice: String?
    @State private var zoom: String?

    private var all: [String] { results.flatMap(\.candidates) }
    private var toDelete: [String] { all.filter { !restored.contains($0) } }
    private var bytes: Int64 { toDelete.reduce(Int64(0)) { $0 + engine.size(of: $1) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("candidates_hint"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(all, id: \.self) { cell($0) }
                }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("candidates_title"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(L("review_delete_n", toDelete.count, ByteFormat.string(bytes))) { Task { await performDelete() } }
                .buttonStyle(DestructiveButtonStyle())
                .disabled(toDelete.isEmpty || isDeleting)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
        }
        .alert(L("delete_failed_title"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(L("ok"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .fullScreenCover(isPresented: Binding(get: { zoom != nil }, set: { if !$0 { zoom = nil } })) {
            if let zoom { PhotoViewer(id: zoom) }
        }
    }

    private func cell(_ id: String) -> some View {
        let kept = restored.contains(id)
        return Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(id: id, side: 130) }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(kept ? Color.brand : Color.danger, lineWidth: 3)
            }
            .overlay(alignment: .topTrailing) {
                CornerBadge(systemName: kept ? "checkmark" : "trash", color: kept ? .brand : .danger, size: 24).padding(6)
            }
            .contentShape(Rectangle())
            .onTapGesture { toggle(id) }
            .onLongPressGesture(minimumDuration: 0.4) { zoom = id }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(AssetMeta.dateString(id)), \(kept ? L("a11y_kept") : L("a11y_will_delete"))")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle(id) }
            .accessibilityAction(named: L("grid_a11y_preview")) { zoom = id }
    }

    private func toggle(_ id: String) {
        guard !isDeleting else { return }
        Haptics.selection()
        if restored.contains(id) { restored.remove(id) } else { restored.insert(id) }
    }

    private func performDelete() async {
        guard !toDelete.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        let live = await DeletionService.existingIDs(among: results.flatMap(\.round.contenders))
        // 選んだあとで「お気に入り」にした写真も守る
        restored.formUnion(await BestShotPicker.currentFavorites(in: toDelete))
        let ids = PackLogic.validatedDeletion(results: results, restored: restored, liveIDs: live)
        guard !ids.isEmpty else { notice = L("review_nothing_staged"); return }
        switch await DeletionService.delete(ids: ids, kind: "pack") {
        case .deleted(let count, let bytes):
            router.push(.completion(count: count, bytes: bytes, kind: .similar))
        case .cancelled: break
        case .failed(let message): notice = message
        }
    }
}

// MARK: - 1 枚を大きく見る

struct PhotoViewer: View {
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZoomablePhoto(id: id).ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            Button(L("close")) { dismiss() }
                .font(.headline)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color.black.opacity(0.5), in: Capsule())
                .padding(12)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 共有カード（ユーザーの写真は入れない）

struct ShareCard: View {
    let type: TasteType
    let results: [RoundResult]
    var theme = CardTheme.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CatIllustration()
                .frame(width: 312, height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 20))
            Text(L("result_label")).font(.system(size: 16, weight: .medium))
            Text(type.title).font(.system(size: 34, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(type.detail).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            ResultNumbers(results: results)
            ShareFooter(source: .result)
        }
        .padding(6)
        .modifier(ThemedCard(theme: theme, radius: 0))
        .frame(width: 360)
        .environment(\.dynamicTypeSize, .large)
    }

    static var appName: String {
        Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? ""
    }

    @MainActor
    static func render(type: TasteType, results: [RoundResult], theme: CardTheme) -> Image? {
        let r = ImageRenderer(content: ShareCard(type: type, results: results, theme: theme))
        r.scale = 3
        return r.uiImage.map { Image(uiImage: $0) }
    }
}
