//
//  SimilarReviewView.swift
//  Free Photo CleanUp APP
//

import SwiftUI

struct SimilarReviewView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = ReviewSession()

    @State private var swipeGroup: SimilarGroup?
    @State private var showDiscard = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private var stagedIDs: [String] { session.stagedIDs }
    private var stagedBytes: Int64 { stagedIDs.reduce(Int64(0)) { $0 + engine.size(of: $1) } }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if session.isFinished {
                summary
            } else if let group = session.current {
                GroupReviewPage(group: group,
                                session: session,
                                onCompare: { swipeGroup = group })
                    .id(group.id)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !stagedIDs.isEmpty && !session.isFinished {
                stagedBar
            }
        }
        .overlay(alignment: .top) {
            if let notice = session.notice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: session.notice)
        .overlay {
            if session.isBulkWorking {
                BusyOverlay(text: L("review_computing"), progress: session.bulkProgress)
            }
        }
        .navigationTitle(L("kind_similar"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if stagedIDs.isEmpty { dismiss() } else { showDiscard = true }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                }
                .accessibilityLabel(L("back"))
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !session.groups.isEmpty && !session.isFinished {
                    Text(L("review_position", session.index + 1, session.groups.count))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                    Menu {
                        Button(L("review_confirm_rest")) {
                            Task { await session.confirmRemainingWithSuggestions() }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(L("review_menu"))
                }
            }
        }
        .confirmationDialog(L("review_discard_title", stagedIDs.count),
                            isPresented: $showDiscard, titleVisibility: .visible) {
            Button(L("review_discard"), role: .destructive) { dismiss() }
            Button(L("review_continue"), role: .cancel) {}
        }
        .alert(L("delete_failed_title"), isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L("ok"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .fullScreenCover(item: $swipeGroup) { group in
            SwipeCompareView(ids: group.assetIDs,
                             initialKeep: session.keep[group.id] ?? Set(group.assetIDs),
                             bestID: session.best[group.id]?.id,
                             onFinish: { newKeep, forcedKeep in
                                 session.keep[group.id] = newKeep
                                 swipeGroup = nil
                                 if forcedKeep { session.showNotice(L("review_keep_at_least_one")) }
                             },
                             onCancel: { swipeGroup = nil })
        }
        .task {
            session.begin(groups: engine.similarGroups)
            Analytics.log("review_opened", ["kind": "similar"])
        }
    }

    // MARK: - Staged bar

    private var stagedBar: some View {
        HStack(spacing: 12) {
            Text(L("review_staged", stagedIDs.count, ByteFormat.string(stagedBytes)))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Spacer(minLength: 8)
            Button(L("review_delete")) { Task { await performDelete() } }
                .buttonStyle(CompactDestructiveButtonStyle())
                .disabled(isDeleting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color.brand)
                .accessibilityHidden(true)
            Text(L("review_all_done"))
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            if stagedIDs.isEmpty {
                Text(L("review_nothing_staged"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            } else {
                Text(L("review_staged", stagedIDs.count, ByteFormat.string(stagedBytes)))
                    .font(.headline)
                    .monospacedDigit()
            }
            Spacer()
            if stagedIDs.isEmpty {
                Button(L("review_back_home")) { router.popToRoot() }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button(L("review_delete_n", stagedIDs.count, ByteFormat.string(stagedBytes))) {
                    Task { await performDelete() }
                }
                .buttonStyle(DestructiveButtonStyle())
                .disabled(isDeleting)
            }
        }
        .padding(20)
    }

    // MARK: - Delete

    private func performDelete() async {
        guard !stagedIDs.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }

        // 削除直前に実際のライブラリで再検証する（写真が変更されていないか）
        let confirmedGroups = session.groups.filter { session.confirmed.contains($0.id) }
        let involved = confirmedGroups.flatMap(\.assetIDs)
        let live = await DeletionService.existingIDs(among: involved)
        let validated = ReviewLogic.validatedDeletion(groups: session.groups, keep: session.keep,
                                                      confirmed: session.confirmed, liveIDs: live)
        Log.review("delete validation: staged=\(stagedIDs.count) delete=\(validated.ids.count) droppedGroups=\(validated.droppedGroupIDs.count) missing=\(validated.missingCount)")
        if !validated.droppedGroupIDs.isEmpty {
            session.unconfirm(groupIDs: validated.droppedGroupIDs)
            session.showNotice(L("review_groups_changed", validated.droppedGroupIDs.count))
        }
        guard !validated.ids.isEmpty else {
            // 削除候補がすべて既に無い場合も、無反応にせず知らせる
            if validated.droppedGroupIDs.isEmpty { session.showNotice(L("review_nothing_staged")) }
            return
        }

        switch await DeletionService.delete(ids: validated.ids, kind: "similar") {
        case .deleted(let count, let bytes):
            Haptics.success()
            router.push(.completion(count: count, bytes: bytes, kind: .similar))
        case .cancelled:
            break
        case .failed(let message):
            errorMessage = message
        }
    }
}

// MARK: - 1 グループ分のページ

private struct GroupReviewPage: View {
    let group: SimilarGroup
    @ObservedObject var session: ReviewSession
    @ObservedObject private var meta = AssetMeta.shared   // 日付が取得できたら再描画
    let onCompare: () -> Void

    @State private var focusedID: String
    @State private var message: String?
    @State private var userMoved = false

    init(group: SimilarGroup, session: ReviewSession, onCompare: @escaping () -> Void) {
        self.group = group
        self.session = session
        self.onCompare = onCompare
        _focusedID = State(initialValue: group.assetIDs.first ?? "")
    }

    private var keepSet: Set<String>? { session.keep[group.id] }
    private var bestID: String? { session.best[group.id]?.id }
    private var deleteCount: Int { group.assetIDs.count - (keepSet?.count ?? group.assetIDs.count) }

    var body: some View {
        VStack(spacing: 12) {
            preview
            infoLine
            thumbnails
            actions
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .task { await session.ensureSuggestion(for: group) }
        .onChange(of: bestID) { _, new in
            if let new, !userMoved { focusedID = new }
        }
    }

    // MARK: Preview

    private var preview: some View {
        TabView(selection: $focusedID) {
            ForEach(group.assetIDs, id: \.self) { id in
                AssetImage(id: id, side: UIScreen.main.bounds.width, fill: false)
                    .tag(id)
                    .accessibilityLabel(a11yLabel(for: id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 180)
        .background(Color.surfaceAlt)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topLeading) {
            if focusedID == bestID {
                CapsuleLabel(text: L("review_best_badge"), systemImage: "star.fill", fill: .brand, foreground: .onBrand)
                    .padding(12)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: 8) {
                if let message {
                    Text(message)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.opacity)
                }
                if keepSet != nil {
                    Button(action: toggleFocused) {
                        if isKept(focusedID) {
                            CapsuleLabel(text: L("review_keep"), systemImage: "checkmark", fill: .brand, foreground: .onBrand)
                        } else {
                            CapsuleLabel(text: L("review_delete_state"), systemImage: "trash", fill: .danger)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .accessibilityLabel(isKept(focusedID) ? L("review_keep") : L("review_delete_state"))
                    .accessibilityHint(L("review_toggle_hint"))
                } else {
                    ProgressView()
                        .padding(10)
                        .background(.regularMaterial, in: Circle())
                }
            }
            .padding(12)
        }
        .onChange(of: focusedID) { _, _ in userMoved = true }
    }

    // MARK: Info

    private var infoLine: some View {
        let date = AssetMeta.dateString(focusedID)
        let text: String
        if let best = session.best[group.id], best.isMeasured {
            let reason = best.reason
            text = L("review_info", date, group.assetIDs.count, reasonText(reason))
        } else {
            text = L("review_info_short", date, group.assetIDs.count)
        }
        return Text(text)
            .font(.footnote)
            .foregroundStyle(Color.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(2)
    }

    private func reasonText(_ r: BestShotReason) -> String {
        switch r {
        case .favorite: return L("review_reason_favorite")
        case .sharpest: return L("review_reason_sharpest")
        case .bestFace: return L("review_reason_face")
        case .overall: return L("review_reason_overall")
        }
    }

    // MARK: Thumbnails

    private var thumbnails: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(group.assetIDs, id: \.self) { id in
                        thumb(id).id(id)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .onChange(of: focusedID) { _, new in
                withAnimation { proxy.scrollTo(new, anchor: .center) }
            }
        }
        .frame(height: 72)
    }

    private func thumb(_ id: String) -> some View {
        let kept = isKept(id)
        let focused = id == focusedID
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { focusedID = id }
        } label: {
            AssetImage(id: id, side: 56)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(kept ? 1 : 0.45)
                .overlay {
                    if kept && keepSet != nil {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.brand, lineWidth: 2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if keepSet != nil {
                        CornerBadge(systemName: kept ? "checkmark" : "trash",
                                    color: kept ? .brand : .danger, size: 18)
                            .padding(2)
                    }
                }
                .scaleEffect(focused ? 1.08 : 1)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11yLabel(for: id))
        .accessibilityAddTraits(focused ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 10) {
            Button(deleteCount > 0 ? L("review_confirm_next", deleteCount) : L("review_confirm_next_none")) {
                Haptics.impact()
                withAnimation { session.confirmCurrentAndAdvance() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(keepSet == nil)

            HStack(spacing: 10) {
                Button(L("review_compare"), action: onCompare)
                    .buttonStyle(GhostButtonStyle())
                    .disabled(keepSet == nil)
                Button(L("review_skip")) {
                    withAnimation { session.skipCurrent() }
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
    }

    // MARK: Helpers

    private func isKept(_ id: String) -> Bool {
        keepSet?.contains(id) ?? true
    }

    private func toggleFocused() {
        if session.toggleKeep(group: group, id: focusedID) {
            Haptics.selection()
        } else {
            Haptics.warning()
            withAnimation { message = L("review_keep_at_least_one") }
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                withAnimation { message = nil }
            }
        }
    }

    private func a11yLabel(for id: String) -> String {
        var parts = [AssetMeta.dateString(id)]
        parts.append(isKept(id) ? L("a11y_kept") : L("a11y_will_delete"))
        if id == bestID { parts.append(L("review_best_badge")) }
        return parts.joined(separator: ", ")
    }
}
