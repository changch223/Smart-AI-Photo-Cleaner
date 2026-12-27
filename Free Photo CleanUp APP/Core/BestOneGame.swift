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
    enum Choice { case champion, challenger, both, neither }

    let contenders: [String]
    /// 「どっちもいらない」で全員がいなくなると nil
    private(set) var champion: String?
    private(set) var nextIndex = 1
    /// いまの champion が一度でも選ばれたか（「どっちもいらない」の次に出てきた写真は false）
    private(set) var isChampionJudged = false
    private var alsoKept: Set<String> = []
    private(set) var rejected: Set<String> = []

    init(contenders: [String]) {
        self.contenders = contenders
        champion = contenders.first
    }

    var challenger: String? { champion == nil ? nil : contenders[safe: nextIndex] }
    /// 相手がいない最後の 1 枚。残すかどうかだけを聞く
    var isLastOne: Bool { champion != nil && challenger == nil && !isChampionJudged }
    var isFinished: Bool { challenger == nil && !isLastOne }
    /// 画面に出していた写真が、いまの対戦と同じか（連打や同時タップの 2 回目を弾く）
    func isShowing(_ a: String?, _ b: String?) -> Bool { !isFinished && champion == a && challenger == b }
    var matchNumber: Int { nextIndex }
    var matchCount: Int { contenders.count - 1 }
    /// 勝者と「どっちも残す」で残した写真
    var kept: Set<String> { alsoKept.union([champion].compactMap { $0 }) }

    /// keepLoser: 読み込めず見られなかった写真がある。負けや「いらない」でも必ず残す
    mutating func choose(_ choice: Choice, keepLoser: Bool = false) {
        guard !isFinished, let champion else { return }
        guard let challenger else {
            if choice == .neither, !keepLoser {
                rejected.insert(champion)
                self.champion = nil
            }
            isChampionJudged = true
            return
        }
        if choice == .neither, !keepLoser {
            alsoKept.subtract([champion, challenger])
            rejected.formUnion([champion, challenger])
            self.champion = contenders[safe: nextIndex + 1]
            nextIndex += 2
            isChampionJudged = false
            return
        }
        if keepLoser || choice == .both { alsoKept.formUnion([champion, challenger]) }
        if choice == .challenger { self.champion = challenger }
        nextIndex += 1
        isChampionJudged = true
    }
}

struct RoundResult: Equatable {
    let round: PackRound
    /// ユーザーが見て残した写真（0 枚のことも、「どっちも残す」で 2 枚以上のこともある）
    let picks: [String]
    var kept: Set<String>
    let aiPick: String?
    let reason: BestShotReason?
    /// 読み込めず、ユーザーが見ていない写真
    var unseen: Set<String> = []
    /// 「いらない」と明示された写真
    var rejected: Set<String> = []
    /// AI が比べた値。好みの学習に使う（お気に入りで決まった組では空）
    var measures: [ShotMeasure] = []

    /// 1 枚に絞ったときだけ、AI の選択と比べる
    var isCompared: Bool { aiPick != nil && picks.count == 1 }
    var matchesAI: Bool { isCompared && aiPick == picks.first }
    /// 整理候補。似た写真の組で選ばれなかった写真と、「いらない」と明示された写真
    var candidates: [String] {
        round.contenders.filter {
            !kept.contains($0) && !unseen.contains($0) && (round.kind == .similar || rejected.contains($0))
        }
    }
}

enum TasteType: String, CaseIterable {
    case collector, buddy, original, balanced
}

enum PackLogic {
    static let roundsPerPack = 3
    static let maxContenders = 4
    static let pointsPerRound = 10

    /// 最初の未見の写真から、続きの最大 4 枚（末尾なら手前にずらす）。
    /// グループは隣同士の似かたでつながるため、離れた写真は組ませない
    static func contenders(from ids: [String], judged: Set<String>) -> [String]? {
        guard ids.count >= 2, let anchor = ids.firstIndex(where: { !judged.contains($0) }) else { return nil }
        let start = max(0, min(anchor, ids.count - maxContenders))
        return Array(ids[start..<min(start + maxContenders, ids.count)])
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
        let kept = duel.kept.union(favorites.intersection(round.contenders)).union(unseen)
        // 似た写真で 1 枚も残さなかったら、途中で負けた写真も「いらない」とみなす
        let rejected = duel.kept.isEmpty && round.kind == .similar ? Set(round.contenders) : duel.rejected
        return RoundResult(round: round,
                           picks: round.contenders.filter { duel.kept.contains($0) && !unseen.contains($0) },
                           kept: kept, aiPick: best?.id, reason: best?.reason,
                           unseen: unseen, rejected: rejected.subtracting(kept),
                           measures: best?.measures ?? [])
    }

    static func tasteType(_ results: [RoundResult]) -> TasteType {
        guard !results.isEmpty else { return .balanced }
        let shown = results.reduce(0) { $0 + $1.round.contenders.count }
        let kept = results.reduce(0) { $0 + $1.kept.count }
        if kept * 3 >= shown * 2, kept > results.count { return .collector }
        let judgedByAI = results.filter(\.isCompared)
        guard !judgedByAI.isEmpty else { return .balanced }
        let matches = judgedByAI.filter(\.matchesAI).count
        if matches == judgedByAI.count { return .buddy }
        if matches == 0 { return .original }
        return .balanced
    }

    /// 削除直前の再検証。「いらない」と明示した写真以外は、同じ組に残す写真が現存するときだけ削除する
    static func validatedDeletion(results: [RoundResult], restored: Set<String>, liveIDs: Set<String>) -> [String] {
        let keep = results.reduce(into: restored) { $0.formUnion($1.kept) }
        return results.flatMap { r -> [String] in
            let hasKeeper = r.round.contenders.contains { keep.contains($0) && liveIDs.contains($0) }
            return r.candidates.filter {
                !keep.contains($0) && liveIDs.contains($0) && (hasKeeper || r.rejected.contains($0))
            }
        }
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
