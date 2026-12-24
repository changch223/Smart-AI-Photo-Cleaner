//
//  ReviewSession.swift
//  Free Photo CleanUp APP
//

import Foundation

private struct Suggestion: Sendable {
    let id: String
    let best: BestShot?
    let keep: Set<String>
}

/// レビューの判断ロジック（Photos に依存しない純粋関数。テスト対象）
enum ReviewLogic {
    /// 「残りをおすすめのまま確定」が触るグループ。
    /// 確定済み・スキップ済み・すでに通過した（index < currentIndex）グループは含めない。
    static func bulkConfirmTargets(groups: [SimilarGroup], currentIndex: Int,
                                   confirmed: Set<String>, skipped: Set<String>) -> [SimilarGroup] {
        groups.enumerated().compactMap { i, g in
            i >= currentIndex && !confirmed.contains(g.id) && !skipped.contains(g.id) ? g : nil
        }
    }

    /// 確定済みグループの「残さない」メンバー。未確定・スキップは何も寄与しない
    static func stagedIDs(groups: [SimilarGroup], keep: [String: Set<String>], confirmed: Set<String>) -> [String] {
        groups.filter { confirmed.contains($0.id) }.flatMap { g in
            let k = keep[g.id] ?? Set(g.assetIDs)
            return g.assetIDs.filter { !k.contains($0) }
        }
    }

    struct ValidatedDeletion: Equatable {
        var ids: [String] = []
        /// 「残す」写真がすべて消えていたため削除から外したグループ
        var droppedGroupIDs: [String] = []
        /// すでに存在しない削除候補の数
        var missingCount = 0
    }

    /// 削除直前の再検証。確定グループごとに、残す写真が 1 枚でも現存しなければグループ全体を除外し、
    /// 現存しない削除候補は落とす。
    static func validatedDeletion(groups: [SimilarGroup], keep: [String: Set<String>],
                                  confirmed: Set<String>, liveIDs: Set<String>) -> ValidatedDeletion {
        var out = ValidatedDeletion()
        for g in groups where confirmed.contains(g.id) {
            let k = keep[g.id] ?? Set(g.assetIDs)
            let candidates = g.assetIDs.filter { !k.contains($0) }
            guard !candidates.isEmpty else { continue }
            let keptSurvivors = g.assetIDs.filter { k.contains($0) && liveIDs.contains($0) }
            if keptSurvivors.isEmpty {
                out.droppedGroupIDs.append(g.id)
                continue
            }
            for id in candidates {
                if liveIDs.contains(id) { out.ids.append(id) } else { out.missingCount += 1 }
            }
        }
        return out
    }
}

/// 似ている写真レビューの状態。決定はステージングのみで、最後に一括削除する。
@MainActor
final class ReviewSession: ObservableObject {
    @Published private(set) var groups: [SimilarGroup] = []
    @Published var index = 0
    @Published var keep: [String: Set<String>] = [:]
    @Published var confirmed: Set<String> = []
    @Published private(set) var skipped: Set<String> = []
    @Published private(set) var notice: String?
    @Published var best: [String: BestShot] = [:]
    @Published private(set) var isBulkWorking = false
    @Published private(set) var bulkProgress: Double = 0

    private var started = false
    private var noticeToken = 0

    func begin(groups snapshot: [SimilarGroup]) {
        guard !started else { return }
        started = true
        groups = snapshot
        Log.review("session begin groups=\(snapshot.count)")
    }

    /// 画面上部の一時メッセージ（4 秒で消える）
    func showNotice(_ text: String) {
        noticeToken += 1
        let token = noticeToken
        notice = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if let self, self.noticeToken == token { self.notice = nil }
        }
    }

    /// 削除直前の再検証で外れたグループを確定から戻す
    func unconfirm(groupIDs: [String]) {
        confirmed.subtract(groupIDs)
    }

    var current: SimilarGroup? { groups[safe: index] }
    var isFinished: Bool { index >= groups.count }

    /// まだ決定のないグループにおすすめを入れる
    func ensureSuggestion(for group: SimilarGroup) async {
        guard keep[group.id] == nil else { return }
        let s = await BestShotPicker.suggestedKeep(for: group.assetIDs)
        guard keep[group.id] == nil else { return }
        apply(Suggestion(id: group.id, best: s.best, keep: s.keep), group: group)
    }

    private func apply(_ s: Suggestion, group: SimilarGroup) {
        var k = s.keep.intersection(group.assetIDs)
        if k.isEmpty, let fallback = s.best?.id ?? group.assetIDs.last { k = [fallback] }
        keep[group.id] = k
        if let b = s.best { best[group.id] = b }
    }

    /// 最後の 1 枚は削除に切り替えられない。切り替えできたら true
    func toggleKeep(group: SimilarGroup, id: String) -> Bool {
        var k = keep[group.id] ?? []
        if k.contains(id) {
            if k.count <= 1 { return false }
            k.remove(id)
        } else {
            k.insert(id)
        }
        keep[group.id] = k
        return true
    }

    func isKept(group: SimilarGroup, id: String) -> Bool {
        keep[group.id]?.contains(id) ?? true
    }

    func confirmCurrentAndAdvance() {
        if let g = current {
            confirmed.insert(g.id)
            skipped.remove(g.id)
            let k = keep[g.id] ?? Set(g.assetIDs)
            Log.review("confirm group=\(Log.short(g.id)) members=\(g.assetIDs.count) delete=\(g.assetIDs.count - k.count)")
        }
        index += 1
    }

    func skipCurrent() {
        if let g = current {
            skipped.insert(g.id)
            Log.review("skip group=\(Log.short(g.id))")
        }
        index += 1
    }

    /// 確定済みグループの「残さない」メンバー
    var stagedIDs: [String] {
        ReviewLogic.stagedIDs(groups: groups, keep: keep, confirmed: confirmed)
    }

    /// 未確定グループをすべておすすめのまま確定し、サマリーへ
    func confirmRemainingWithSuggestions() async {
        guard !isBulkWorking else { return }
        isBulkWorking = true
        bulkProgress = 0
        defer { isBulkWorking = false }

        // スキップ済み・通過済みのグループには触れない
        let todo = ReviewLogic.bulkConfirmTargets(groups: groups, currentIndex: index,
                                                  confirmed: confirmed, skipped: skipped)
        let needing = todo.filter { keep[$0.id] == nil }
        let total = max(needing.count, 1)
        var done = 0

        await withTaskGroup(of: Suggestion.self) { taskGroup in
            var iterator = needing.makeIterator()
            func addNext() {
                guard let g = iterator.next() else { return }
                taskGroup.addTask {
                    let s = await BestShotPicker.suggestedKeep(for: g.assetIDs)
                    return Suggestion(id: g.id, best: s.best, keep: s.keep)
                }
            }
            for _ in 0..<3 { addNext() }
            while let s = await taskGroup.next() {
                if let g = needing.first(where: { $0.id == s.id }), keep[g.id] == nil {
                    apply(s, group: g)
                }
                done += 1
                bulkProgress = Double(done) / Double(total)
                addNext()
            }
        }

        for g in todo { confirmed.insert(g.id) }
        index = groups.count
        Log.review("bulk-confirm groups=\(todo.count) skippedUntouched=\(skipped.count) staged=\(stagedIDs.count)")
    }
}
