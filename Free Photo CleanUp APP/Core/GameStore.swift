//
//  GameStore.swift
//  Free Photo CleanUp APP
//
//  遊んだ記録とベストアルバム。写真そのものは複製せず、端末内に識別子だけを保存する
//

import Foundation
import Photos

struct AlbumEntry: Codable, Equatable, Identifiable {
    let id: String
    let chosenAt: Date
}

struct GameData: Codable, Equatable {
    var album: [AlbumEntry] = []
    var judged: Set<String> = []
    var memoryUsed: Set<String> = []
    var playedDays: Set<String> = []     // yyyy-MM-dd（端末の暦日）
    var points = 0

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func daysPlayed(inMonthOf date: Date) -> Int {
        let month = GameData.dayKey(date).prefix(7)
        return playedDays.filter { $0.hasPrefix(month) }.count
    }

    mutating func record(_ results: [RoundResult], at date: Date) {
        guard !results.isEmpty else { return }
        for r in results {
            if r.round.kind == .similar {
                judged.formUnion(Set(r.round.contenders).subtracting(r.unseen))
            } else {
                memoryUsed.formUnion(r.round.contenders)
            }
            for id in r.picks where !album.contains(where: { $0.id == id }) {
                album.append(AlbumEntry(id: id, chosenAt: date))
            }
        }
        points += results.count * PackLogic.pointsPerRound
        playedDays.insert(GameData.dayKey(date))
    }
}

@MainActor
final class GameStore: ObservableObject {
    static let shared = GameStore()

    @Published private(set) var data: GameData
    /// 読み込めなかった写真。同じ組が続けて出ないよう、この起動中だけ後回しにする
    private(set) var skipped = Set<String>()
    var albumIDs: Set<String> { Set(data.album.map(\.id)) }
    private let url: URL

    init(url: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.url = url ?? base.appendingPathComponent("best-one-game.json")
        data = (try? Data(contentsOf: self.url)).flatMap { try? JSONDecoder().decode(GameData.self, from: $0) } ?? GameData()
    }

    func record(_ results: [RoundResult], at date: Date = Date()) {
        data.record(results, at: date)
        for r in results { skipped.formUnion(r.unseen) }
        save()
    }

    func removeFromAlbum(_ id: String) {
        data.album.removeAll { $0.id == id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: url, options: .atomic)
        } catch {
            Log.ui("game save failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - パックの用意

enum PackBuilder {
    /// 似た写真を優先し、足りない分を過去の同じ時期、最近の写真の順に補う
    @MainActor
    static func make() async -> [PackRound] {
        await ScanEngine.shared.waitForGroups()
        let hadNoGroups = ScanEngine.shared.similarGroups.isEmpty
        let store = GameStore.shared.data
        // 索引には、もう存在しない（または許可範囲外の）写真が残っていることがある
        var similar: [PackRound] = []
        var gone = Set<String>()
        for _ in 0..<5 {
            let groups = gone.isEmpty ? ScanEngine.shared.similarGroups : ScanEngine.shared.similarGroups.map { g in
                SimilarGroup(id: g.id, assetIDs: g.assetIDs.filter { !gone.contains($0) }, totalBytes: 0, deletableBytes: 0)
            }
            similar = PackLogic.similarRounds(groups: groups, judged: store.judged.union(GameStore.shared.skipped))
            let ids = Set(similar.flatMap(\.contenders))
            let missing = ids.subtracting(await DeletionService.existingIDs(among: Array(ids)))
            if missing.isEmpty { break }
            gone.formUnion(missing)
            similar = similar.filter { missing.isDisjoint(with: $0.contenders) }
        }
        let missing = PackLogic.roundsPerPack - similar.count
        guard missing > 0 else { return similar }
        let used = store.memoryUsed.union(similar.flatMap(\.contenders))
        let extra = await Task.detached(priority: .userInitiated) {
            memoryRounds(limit: missing, used: used, now: Date())
        }.value
        // 作っている間に似た写真が見つかったら、空のパックにせず作り直す
        if extra.isEmpty, hadNoGroups, !ScanEngine.shared.similarGroups.isEmpty { return await make() }
        return similar + extra
    }

    nonisolated private static func memoryRounds(limit: Int, used: Set<String>, now: Date) -> [PackRound] {
        let cal = Calendar.current
        var used = used
        var out: [PackRound] = []

        for years in 1...15 where out.count < limit {
            guard let day = cal.date(byAdding: .year, value: -years, to: now),
                  let from = cal.date(byAdding: .day, value: -3, to: cal.startOfDay(for: day)),
                  let to = cal.date(byAdding: .day, value: 7, to: from) else { continue }
            let ids = photoIDs(from: from, to: to).filter { !used.contains($0) }
            guard ids.count >= 2 else { continue }
            let pick = PackLogic.spread(ids, limit: 3)
            used.formUnion(pick)
            out.append(PackRound(id: "memory-\(years)", kind: .memory(yearsAgo: years), contenders: pick))
        }

        if out.count < limit, let from = cal.date(byAdding: .day, value: -60, to: now) {
            let ids = photoIDs(from: from, to: now).filter { !used.contains($0) }
            var start = 0
            while out.count < limit, ids.count - start >= 2 {
                let pick = Array(ids[start..<min(start + 3, ids.count)])
                out.append(PackRound(id: "recent-\(start)", kind: .recent, contenders: pick))
                start += 3
            }
        }
        return out
    }

    nonisolated private static func photoIDs(from: Date, to: Date) -> [String] {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@ AND NOT ((mediaSubtypes & %d) != 0)",
                                  from as NSDate, to as NSDate, PHAssetMediaSubtype.photoScreenshot.rawValue)
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.fetchLimit = 300
        var ids: [String] = []
        PHAsset.fetchAssets(with: .image, options: o).enumerateObjects { a, _, _ in ids.append(a.localIdentifier) }
        return ids
    }
}
