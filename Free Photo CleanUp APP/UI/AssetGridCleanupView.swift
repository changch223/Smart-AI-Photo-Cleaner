//
//  AssetGridCleanupView.swift
//  Free Photo CleanUp APP
//

import SwiftUI

struct AssetGridCleanupView: View {
    let kind: CleanupKind
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var router: Router
    @ObservedObject private var meta = AssetMeta.shared   // 日付/長さが取得できたら再描画

    @State private var selected = Set<String>()
    /// お気に入りとベストアルバムの写真。「すべて選択」では選ばない（1 枚ずつなら選べる）
    @State private var protected = Set<String>()
    @State private var preview: PreviewStart?
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private struct PreviewStart: Identifiable {
        let id: String
    }

    private let spacing: CGFloat = 4
    private var items: [SizedAsset] { engine.items(for: kind) }
    // いずれも呼び出し 1 回あたり O(n)。集合の作り直しを要素ごとに行わないこと（数千件で固まる）
    private var validSelection: Set<String> {
        selected.isEmpty ? [] : selected.intersection(Set(items.map(\.id)))
    }
    private var selectedBytes: Int64 {
        let sel = validSelection
        guard !sel.isEmpty else { return 0 }
        return items.reduce(0) { sel.contains($1.id) ? $0 + $1.bytes : $0 }
    }
    private var allSelected: Bool {
        let sel = validSelection
        return !sel.isEmpty && items.allSatisfy { sel.contains($0.id) || protected.contains($0.id) }
    }

    private func toggleAll() async {
        if allSelected { selected = []; return }
        let ids = items.map(\.id)
        protected = await BestShotPicker.currentFavorites(in: ids).union(GameStore.shared.albumIDs.intersection(ids))
        selected.formUnion(Set(ids).subtracting(protected))
    }
    private var isVideo: Bool { kind == .videos }

    var body: some View {
        Group {
            if items.isEmpty {
                EmptyStateView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(hint)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                            .padding(.horizontal, 12)
                        if !protected.isEmpty {
                            Label(L("grid_protected", protected.count), systemImage: "heart")
                                .font(.footnote)
                                .foregroundStyle(Color.brand)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 12)
                        }
                        grid
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .background(Color.appBackground)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !items.isEmpty {
                    Button(allSelected ? L("grid_deselect_all") : L("grid_select_all")) {
                        Haptics.selection()
                        Task { await toggleAll() }
                    }
                    .frame(minHeight: 44)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !items.isEmpty { deleteBar }
        }
        .alert(L("delete_failed_title"), isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L("ok"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .fullScreenCover(item: $preview) { start in
            PreviewPager(ids: items.map(\.id), startID: start.id, isVideo: isVideo, selected: $selected) {
                preview = nil
            }
        }
        .onAppear { Analytics.log("review_opened", ["kind": kind.rawValue]) }
    }

    private var hint: String {
        switch kind {
        case .blurry: return L("grid_hint_blurry")
        case .screenshots: return L("grid_hint_screenshots")
        case .videos: return L("grid_hint_videos")
        case .similar: return ""
        }
    }

    // MARK: Grid

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 3)
        let side = UIScreen.main.bounds.width / 3
        return LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(items) { item in
                cell(item, side: side)
            }
        }
        .padding(.horizontal, spacing)
    }

    private func cell(_ item: SizedAsset, side: CGFloat) -> some View {
        let isSelected = selected.contains(item.id)
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(id: item.id, side: side) }
            .overlay(alignment: .bottom) {
                if isVideo {
                    HStack {
                        Text(AssetMeta.durationString(item.id))
                        Spacer()
                        Text(ByteFormat.string(item.bytes))
                    }
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                    .padding(.top, 18)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.danger, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    CornerBadge(systemName: "checkmark", color: .danger, size: 22).padding(5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { toggle(item.id) }
            .onLongPressGesture(minimumDuration: 0.4) {
                Haptics.impact()
                preview = PreviewStart(id: item.id)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cellLabel(item, selected: isSelected))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: L("grid_a11y_preview")) { preview = PreviewStart(id: item.id) }
    }

    private func cellLabel(_ item: SizedAsset, selected: Bool) -> String {
        var parts = [AssetMeta.dateString(item.id)]
        if isVideo { parts.append(AssetMeta.durationString(item.id)) }
        parts.append(selected ? L("a11y_selected") : L("a11y_not_selected"))
        return parts.joined(separator: ", ")
    }

    private func toggle(_ id: String) {
        Haptics.selection()
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    // MARK: Delete

    private var deleteBar: some View {
        let n = validSelection.count
        let title = isVideo ? L("grid_delete_videos", n, ByteFormat.string(selectedBytes))
                            : L("grid_delete_photos", n, ByteFormat.string(selectedBytes))
        return Button(title) { Task { await performDelete() } }
            .buttonStyle(DestructiveButtonStyle())
            .disabled(n == 0 || isDeleting)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
    }

    private func performDelete() async {
        let sel = validSelection
        let ids = items.map(\.id).filter { sel.contains($0) }
        guard !ids.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        switch await DeletionService.delete(ids: ids, kind: kind.rawValue) {
        case .deleted(let count, let bytes):
            selected = []
            Haptics.success()
            router.push(.completion(count: count, bytes: bytes, kind: kind))
        case .cancelled:
            break
        case .failed(let message):
            errorMessage = message
        }
    }
}
