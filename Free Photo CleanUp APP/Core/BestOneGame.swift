//
//  BestOneGame.swift
//  Free Photo CleanUp APP
//
//  「どっちを選ぶ？」ゲームのルール（Photos / UI に依存しない純粋なロジック。テスト対象）
//

import Foundation

struct PackRound: Identifiable, Equatable {
    enum Kind: Equatable {
        case similar                 // 似た写真。選ばれなかった写真は整理候補になる
        case memory(yearsAgo: Int)   // 過去の同じ時期。整理候補は作らない
        case recent                  // 最近の写真。整理候補は作らない
    }
    let id: String
    let kind: Kind
    let contenders: [String]         // 2〜4 枚
}

/// 1 組の勝ち抜き戦
struct Duel: Equatable {
    enum Choice { case champion, challenger, both }

    let contenders: [String]
    private(set) var championIndex = 0
    private(set) var nextIndex = 1
    private var alsoKept: Set<String> = []

    init(contenders: [String]) { self.contenders = contenders }

    var isFinished: Bool { nextIndex >= contenders.count }
    var champion: String { contenders[championIndex] }
    var challenger: String? { contenders[safe: nextIndex] }
    var matchNumber: Int { nextIndex }
    /// 画面に出していた 2 枚が、いまの対戦と同じか（連打や同時タップの 2 回目を弾く）
    func isShowing(_ a: String, _ b: String) -> Bool { champion == a && challenger == b }
    var matchCount: Int { contenders.count - 1 }
    /// 勝者と「どっちも」で残した写真。必ず 1 枚以上
    var kept: Set<String> { alsoKept.union([champion]) }

    /// keepLoser: 読み込めず見られなかった相手は、負けても残す
    mutating func choose(_ choice: Choice, keepLoser: Bool = false) {
        guard let challenger else { return }
        if keepLoser { alsoKept.formUnion([champion, challenger]) }
        switch choice {
        case .champion: break
        case .challenger: championIndex = nextIndex
        case .both: alsoKept.formUnion([champion, challenger])
        }
        nextIndex += 1
    }
}

struct RoundResult: Equatable {
    let round: PackRound
    let winner: String
    var kept: Set<String>
    let aiPick: String?
    let reason: BestShotReason?
    /// 読み込めず、ユーザーが見ていない写真
    var unseen: Set<String> = []

    var matchesAI: Bool { aiPick == winner }
    /// 整理候補。似た写真の組だけが対象
    var candidates: [String] {
        round.kind == .similar ? round.contenders.filter { !kept.contains($0) && !unseen.contains($0) } : []
    }
}

enum TasteType: String, CaseIterable {
    case collector, buddy, original, balanced
}

enum PackLogic {
    static let roundsPerPack = 3
    static let maxContenders = 4
    static let pointsPerRound = 10

    /// まだ見ていない写真を優先し、最大 4 枚。並びは元の順（古い順）を保つ。
    /// グループは隣同士の似かたでつながるため、離れた写真ではなく続きの写真を選ぶ
    static func contenders(from ids: [String], judged: Set<String>) -> [String]? {
        let unseen = ids.filter { !judged.contains($0) }
        guard ids.count >= 2, let first = unseen.first, let anchor = ids.firstIndex(of: first) else { return nil }
        var picked = Set(unseen.prefix(maxContenders))
        for i in ids.indices.sorted(by: { (abs($0 - anchor), $0) < (abs($1 - anchor), $1) })
        where picked.count < min(maxContenders, ids.count) { picked.insert(ids[i]) }
        return ids.filter { picked.contains($0) }
    }

    static func similarRounds(groups: [SimilarGroup], judged: Set<String>, limit: Int = roundsPerPack) -> [PackRound] {
        var out: [PackRound] = []
        for g in groups {
            if out.count >= limit { break }
            if let c = contenders(from: g.assetIDs, judged: judged) {
                out.append(PackRound(id: g.id, kind: .similar, contenders: c))
            }
        }
        return out
    }

    /// 等間隔に最大 limit 件
    static func spread(_ ids: [String], limit: Int) -> [String] {
        guard ids.count > limit, limit > 1 else { return Array(ids.prefix(limit)) }
        return (0..<limit).map { ids[$0 * (ids.count - 1) / (limit - 1)] }
    }

    /// お気に入りの写真は、負けても必ず残す
    static func result(round: PackRound, duel: Duel, best: BestShot?, favorites: Set<String>,
                       unseen: Set<String> = []) -> RoundResult {
        let unseen = unseen.intersection(round.contenders)
        let best = best.flatMap { $0.isMeasured ? $0 : nil }   // 根拠のない AI の選択は見せない
        return RoundResult(round: round, winner: duel.champion,
                           kept: duel.kept.union(favorites.intersection(round.contenders)).union(unseen),
                           aiPick: best?.id, reason: best?.reason, unseen: unseen)
    }

    static func tasteType(_ results: [RoundResult]) -> TasteType {
        guard !results.isEmpty else { return .balanced }
        let shown = results.reduce(0) { $0 + $1.round.contenders.count }
        let kept = results.reduce(0) { $0 + $1.kept.count }
        if kept * 3 >= shown * 2, kept > results.count { return .collector }
        let judgedByAI = results.filter { $0.aiPick != nil }
        guard !judgedByAI.isEmpty else { return .balanced }
        let matches = judgedByAI.filter(\.matchesAI).count
        if matches == judgedByAI.count { return .buddy }
        if matches == 0 { return .original }
        return .balanced
    }

    /// 削除直前の再検証。残す写真が 1 枚も現存しない組は、組ごと削除から外す
    static func validatedDeletion(results: [RoundResult], restored: Set<String>, liveIDs: Set<String>) -> [String] {
        let similar = results.filter { $0.round.kind == .similar }
        let groups = similar.map { SimilarGroup(id: $0.round.id, assetIDs: $0.round.contenders, totalBytes: 0, deletableBytes: 0) }
        let keep = Dictionary(similar.map { ($0.round.id, $0.kept.union(restored)) }, uniquingKeysWith: { $0.union($1) })
        return ReviewLogic.validatedDeletion(groups: groups, keep: keep,
                                             confirmed: Set(groups.map(\.id)), liveIDs: liveIDs).ids
    }
}

/// 1 パックの進行。「1 つ戻す」は直前の状態をそのまま復元する
struct PackSession: Equatable {
    enum Stage: Equatable { case duel, reveal, result }

    private struct Snapshot: Equatable {
        let index: Int, duel: Duel, results: [RoundResult], stage: Stage
    }

    let rounds: [PackRound]
    private(set) var index = 0
    private(set) var duel: Duel
    private(set) var results: [RoundResult] = []
    private(set) var stage: Stage = .duel
    private var history: [Snapshot] = []

    init?(rounds: [PackRound]) {
        guard let first = rounds.first, rounds.allSatisfy({ $0.contenders.count >= 2 }) else { return nil }
        self.rounds = rounds
        duel = Duel(contenders: first.contenders)
    }

    var round: PackRound { rounds[index] }
    var isLastRound: Bool { index == rounds.count - 1 }
    /// 結果画面では記録済みなので戻せない
    var canUndo: Bool { !history.isEmpty && stage != .result }

    mutating func choose(_ choice: Duel.Choice, keepLoser: Bool = false) {
        guard stage == .duel, !duel.isFinished else { return }
        push()
        duel.choose(choice, keepLoser: keepLoser)
    }

    mutating func reveal(best: BestShot?, favorites: Set<String>, unseen: Set<String> = []) {
        guard stage == .duel, duel.isFinished else { return }
        results.append(PackLogic.result(round: round, duel: duel, best: best, favorites: favorites, unseen: unseen))
        stage = .reveal
    }

    mutating func advance() {
        guard stage == .reveal else { return }
        if isLastRound { stage = .result; return }
        push()
        index += 1
        duel = Duel(contenders: round.contenders)
        stage = .duel
    }

    mutating func undo() {
        guard canUndo, let s = history.popLast() else { return }
        index = s.index; duel = s.duel; results = s.results; stage = s.stage
    }

    private mutating func push() {
        history.append(Snapshot(index: index, duel: duel, results: results, stage: stage))
    }
}
