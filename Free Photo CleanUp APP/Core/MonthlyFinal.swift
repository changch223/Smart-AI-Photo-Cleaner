//
//  MonthlyFinal.swift
//  Free Photo CleanUp APP
//
//  「今月の 1 枚」を決めるトーナメント。負けた写真もアルバムに残り、整理候補にはならない
//

import Foundation

struct Tournament: Equatable {
    static let maxEntries = 8

    private struct Snapshot: Equatable { let queue: [String]; let played: Int }

    private(set) var queue: [String]
    private(set) var played = 0
    let matchCount: Int
    private var history: [Snapshot] = []

    init?(ids: [String]) {
        guard !ids.isEmpty, Set(ids).count == ids.count else { return nil }
        queue = ids
        matchCount = ids.count - 1
    }

    var pair: (String, String)? { queue.count >= 2 ? (queue[0], queue[1]) : nil }
    var winner: String? { queue.count == 1 ? queue[0] : nil }
    var isFinal: Bool { queue.count == 2 }
    var canUndo: Bool { !history.isEmpty }

    /// いま見せている 2 枚のどちらかだけを受け付ける（連打の 2 回目は弾く）
    mutating func choose(_ id: String, from shown: (String, String)) {
        guard let pair, pair == shown, id == pair.0 || id == pair.1 else { return }
        history.append(Snapshot(queue: queue, played: played))
        queue.removeFirst(2)
        queue.append(id)
        played += 1
    }

    mutating func undo() {
        guard let s = history.popLast() else { return }
        queue = s.queue
        played = s.played
    }
}

extension GameData {
    func albumIDs(inMonth key: String) -> [String] {
        album.filter { DayKey.month($0.chosenAt) == key }.sorted { $0.chosenAt > $1.chosenAt }.map(\.id)
    }

    /// ホームで決勝戦を知らせる月。先月分が残っていれば先に、今月分は最後の 3 日だけ
    func dueFinal(now: Date, missing: Set<String> = [], calendar: Calendar = .current) -> String? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        func isOpen(_ key: String) -> Bool {
            let live = albumIDs(inMonth: key).filter { !missing.contains($0) }
            return live.count >= 2 && winners[key].map { !live.contains($0) && missing.contains($0) } ?? true
        }
        guard let month = gregorian.dateInterval(of: .month, for: now),
              let previous = gregorian.date(byAdding: .day, value: -1, to: month.start),
              let lastDays = gregorian.date(byAdding: .day, value: -3, to: month.end) else { return nil }
        let last = DayKey.month(previous, calendar: calendar)
        if isOpen(last) { return last }
        let current = DayKey.month(now, calendar: calendar)
        return now >= lastDays && isOpen(current) ? current : nil
    }
}
