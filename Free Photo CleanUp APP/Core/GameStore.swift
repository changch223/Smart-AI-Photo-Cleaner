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
    var winners: [String: String] = [:]  // yyyy-MM → 今月の 1 枚
    var taste = TasteModel()

    init() {}

    /// 項目が増えても、前のバージョンで保存したファイルを必ず読めるようにする（読めないとアルバムが消える）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        album = try c.decodeIfPresent([AlbumEntry].self, forKey: .album) ?? []
        judged = try c.decodeIfPresent(Set<String>.self, forKey: .judged) ?? []
        memoryUsed = try c.decodeIfPresent(Set<String>.self, forKey: .memoryUsed) ?? []
        playedDays = try c.decodeIfPresent(Set<String>.self, forKey: .playedDays) ?? []
        points = try c.decodeIfPresent(Int.self, forKey: .points) ?? 0
        winners = try c.decodeIfPresent([String: String].self, forKey: .winners) ?? [:]
        taste = try c.decodeIfPresent(TasteModel.self, forKey: .taste) ?? TasteModel()
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        DayKey.day(date, calendar: calendar)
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
                if r.picks.count == 1, r.unseen.isEmpty, r.measures.count == r.round.contenders.count {
                    taste.learn(r.measures, pick: r.picks[0])
                }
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

    mutating func setWinner(_ id: String, month: String) {
        guard albumIDs(inMonth: month).contains(id) else { return }
        winners[month] = id
    }

    mutating func removeFromAlbum(_ id: String) {
        album.removeAll { $0.id == id }
        winners = winners.filter { $0.value != id }
    }
}

@MainActor
final class GameStore: ObservableObject {
    static let shared = GameStore()

    @Published private(set) var data: GameData
    /// 読み込めなかった写真。同じ組が続けて出ないよう、この起動中だけ後回しにする
    private(set) var skipped = Set<String>()
    /// アルバムにあるのに、いまは見つからない写真（削除された、または許可の範囲外）。記録は消さない
    @Published private(set) var missing = Set<String>()
    var albumIDs: Set<String> { Set(data.album.map(\.id)) }
    private let url: URL
    /// 保存ファイルを読み取れなかった起動では、空のデータで上書きしない
    private let canSave: Bool

    init(url: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.url = url ?? base.appendingPathComponent("best-one-game.json")
        let loaded = Self.load(self.url)
        data = loaded ?? GameData()
        canSave = loaded != nil
    }

    /// ファイルがあるのに読み取れなければ nil（中身が壊れているのとは別。次の起動で読める可能性がある）
    private static func load(_ url: URL) -> GameData? {
        guard FileManager.default.fileExists(atPath: url.path) else { return GameData() }
        guard let raw = try? Data(contentsOf: url) else {
            Log.ui("game file exists but can't be read; saving is off until next launch")
            return nil
        }
        do {
            return try JSONDecoder().decode(GameData.self, from: raw)
        } catch {
            // 読めないファイルを上書きして失わないよう、別名で残す
            keepCopy(of: url)
            Log.ui("game load failed, kept a copy: \(error.localizedDescription)")
            return GameData()
        }
    }

    /// 移動なので、中身を読めないファイルでも残せる。前の控えも消さない
    private static func keepCopy(of url: URL) {
        var backup = url.deletingPathExtension().appendingPathExtension("unreadable.json")
        if FileManager.default.fileExists(atPath: backup.path) {
            backup = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        }
        try? FileManager.default.moveItem(at: url, to: backup)
    }

    func winner(ofMonth key: String) -> String? {
        data.winners[key].flatMap { missing.contains($0) ? nil : $0 }
    }

    func liveIDs(inMonth key: String) -> [String] {
        data.albumIDs(inMonth: key).filter { !missing.contains($0) }
    }

    func refreshMissing() async {
        let all = data.album.map(\.id)
        let live = await DeletionService.existingIDs(among: all)
        let gone = Set(all).subtracting(live)
        if gone != missing { missing = gone }
    }

    func setWinner(_ id: String, month: String) {
        data.setWinner(id, month: month)
        save()
    }

    func resetTaste() {
        data.taste = TasteModel()
        save()
    }

    func record(_ results: [RoundResult], at date: Date = Date()) {
        data.record(results, at: date)
        for r in results { skipped.formUnion(r.unseen) }
        save()
    }

    func removeFromAlbum(_ id: String) {
        data.removeFromAlbum(id)
        save()
    }

    #if DEBUG
    /// 確認・撮影用: `-seedAlbum YES` で、今月 10 枚・先月 3 枚のアルバムを入れる
    func seedIfRequested() async {
        guard UserDefaults.standard.bool(forKey: "seedAlbum") else { return }
        let o = PHFetchOptions()
        o.fetchLimit = 13
        var ids: [String] = []
        PHAsset.fetchAssets(with: .image, options: o).enumerateObjects { a, _, _ in ids.append(a.localIdentifier) }
        let now = Date()
        let start = Calendar.current.dateInterval(of: .month, for: now)!.start
        var seeded = GameData()
        seeded.album = ids.enumerated().map { i, id in
            AlbumEntry(id: id, chosenAt: i < 10 ? now.addingTimeInterval(Double(-i)) : start.addingTimeInterval(Double(-3600 * i)))
        }
        data = seeded
        save()
    }
    #endif

    private func save() {
        guard canSave else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: url, options: .atomic)
        } catch {
            Log.ui("game save failed: \(error.localizedDescription)")
        }
        if self === GameStore.shared { WidgetSync.refresh() }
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
            similar = PackLogic.similarRounds(groups: groups, judged: store.judged.union(GameStore.shared.skipped),
                                              limit: PackLogic.roundsPerPack * 4)
            let ids = Set(similar.flatMap(\.contenders))
            let missing = ids.subtracting(await DeletionService.existingIDs(among: Array(ids)))
            if missing.isEmpty { break }
            gone.formUnion(missing)
            similar = similar.filter { missing.isDisjoint(with: $0.contenders) }
        }
        similar = await preferLocal(similar, limit: PackLogic.roundsPerPack)
        let missing = PackLogic.roundsPerPack - similar.count
        guard missing > 0 else { return similar }
        let used = store.memoryUsed.union(similar.flatMap(\.contenders))
        let extra = await Task.detached(priority: .userInitiated) {
            await preferLocal(memoryRounds(limit: missing + 4, used: used, now: Date()), limit: missing)
        }.value
        // 作っている間に似た写真が見つかったら、空のパックにせず作り直す
        if extra.isEmpty, hadNoGroups, !ScanEngine.shared.similarGroups.isEmpty { return await make() }
        return similar + extra
    }

    /// すぐ表示できる（本体が端末にある）組を先に選ぶ。足りなければ iCloud だけにある組も使う
    nonisolated static func preferLocal(_ rounds: [PackRound], limit: Int, timeout: TimeInterval = 3,
                                        isLocal: @escaping (String) async -> Bool = PhotoImageLoader.shared.isLocal) async -> [PackRound] {
        guard rounds.count > limit else { return rounds }
        let deadline = Date().addingTimeInterval(timeout)
        var local: [PackRound] = [], later: [PackRound] = []
        for r in rounds {
            guard local.count < limit else { break }
            guard Date() < deadline else { later.append(r); continue }
            var ready = true
            for id in r.contenders where ready { ready = await isLocal(id) }
            if ready { local.append(r) } else { later.append(r) }
        }
        return Array((local + later).prefix(limit))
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
