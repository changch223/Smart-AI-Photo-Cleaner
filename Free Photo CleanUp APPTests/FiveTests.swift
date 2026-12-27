import Testing
import Foundation
@testable import Free_Photo_CleanUp_APP

/// 5.0 で増えた機能のテスト
struct FiveTests {
    private func tempURL() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json") }
    private func day(_ s: String) -> Date {
        let p = s.split(separator: "-").map { Int($0)! }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))!
    }
    private func data(_ entries: [(String, String)]) -> GameData {
        var d = GameData()
        d.album = entries.map { AlbumEntry(id: $0.0, chosenAt: day($0.1)) }
        return d
    }

    // MARK: 保存データ

    @MainActor @Test func opensVersion4Data() throws {
        let url = tempURL()
        try Data(#"{"album":[{"id":"A/L0/001","chosenAt":788000000}],"judged":["A/L0/001","B"],"memoryUsed":["C"],"playedDays":["2026-12-24"],"points":30}"#.utf8).write(to: url)
        let store = GameStore(url: url)
        #expect(store.data.album.map(\.id) == ["A/L0/001"] && store.data.points == 30)
        #expect(store.data.judged.count == 2 && store.data.memoryUsed == ["C"] && store.data.playedDays == ["2026-12-24"])
        #expect(store.data.winners.isEmpty && store.data.taste == TasteModel())
        store.setWinner("A/L0/001", month: DayKey.month(store.data.album[0].chosenAt))
        #expect(GameStore(url: url).data == store.data && store.data.winners.count == 1)
    }

    @MainActor @Test func unreadableDataIsKeptAside() throws {
        let url = tempURL()
        try Data("broken".utf8).write(to: url)
        let store = GameStore(url: url)
        store.resetTaste()
        let copy = url.deletingPathExtension().appendingPathExtension("unreadable.json")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "broken")
    }

    @MainActor @Test func unreadableFileIsNotOverwritten() throws {
        let url = tempURL()
        try Data(#"{"points":30}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        let store = GameStore(url: url)
        store.resetTaste()
        #expect(store.data.points == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(GameStore(url: url).data.points == 30)
    }

    // MARK: 決勝戦

    @Test(arguments: 1...8) func tournamentPlaysEveryMatch(_ n: Int) {
        var t = Tournament(ids: (0..<n).map { "p\($0)" })!
        var rounds = 0
        while let p = t.pair { t.choose(p.1, from: p); rounds += 1 }
        #expect(rounds == n - 1 && t.winner != nil && t.played == t.matchCount)
    }

    @Test func tournamentIgnoresDoubleTapAndUndoes() {
        var t = Tournament(ids: ["a", "b", "c", "d"])!
        let first = t.pair!
        t.choose("a", from: first)
        t.choose("b", from: first)
        #expect(t.played == 1 && t.pair! == ("c", "d"))
        t.undo()
        #expect(t.pair! == ("a", "b") && !t.canUndo)
        #expect(Tournament(ids: []) == nil && Tournament(ids: ["a", "a"]) == nil)
    }

    @Test func finalIsOfferedAtMonthEndAndForLastMonth() {
        var d = data([("a", "2026-12-02"), ("b", "2026-12-03")])
        #expect(d.dueFinal(now: day("2026-12-28")) == nil)
        #expect(d.dueFinal(now: day("2026-12-29")) == "2026-12")
        #expect(d.dueFinal(now: day("2027-01-10")) == "2026-12")
        #expect(d.dueFinal(now: day("2027-02-10")) == nil)
        #expect(d.dueFinal(now: day("2026-12-29"), missing: ["a"]) == nil)
        d.setWinner("a", month: "2026-12")
        #expect(d.dueFinal(now: day("2026-12-29")) == nil)
    }

    @Test func winnerFollowsTheAlbum() {
        var d = data([("a", "2026-12-02"), ("b", "2026-12-03")])
        d.setWinner("zzz", month: "2026-12")
        d.setWinner("a", month: "2026-11")
        #expect(d.winners.isEmpty)
        d.setWinner("a", month: "2026-12")
        d.removeFromAlbum("a")
        #expect(d.winners.isEmpty && d.album.map(\.id) == ["b"])
    }

    // MARK: 好みの学習

    private let faceShot = ShotMeasure(id: "face", sharp: 0, face: 0.6)
    private let sharpShot = ShotMeasure(id: "sharp", sharp: 1, face: 0.1)

    @Test func learnsFromDisagreementWithinLimits() {
        var t = TasteModel()
        #expect(ShotMeasure.best([faceShot, sharpShot], faceWeight: t.effectiveWeight)?.id == "sharp")
        for _ in 0..<40 { t.learn([faceShot, sharpShot], pick: "face") }
        #expect(ShotMeasure.best([faceShot, sharpShot], faceWeight: t.effectiveWeight)?.id == "face")
        #expect(t.faceWeight > 0.6 && t.faceWeight <= 0.8 && !t.isPaused)
        var u = TasteModel()
        u.learn([faceShot, sharpShot], pick: "sharp")
        #expect(u.faceWeight == 0.5 && u.log.count == 1)
    }

    @Test func doesNotLearnWithoutFaces() {
        var t = TasteModel()
        t.learn([ShotMeasure(id: "a", sharp: 1, face: 0), ShotMeasure(id: "b", sharp: 0, face: 0)], pick: "b")
        t.learn([faceShot, sharpShot], pick: "unknown")
        #expect(t == TasteModel())
    }

    @Test func pausesWhenLearningDoesNotHelp() throws {
        let entries = (0..<20).map { "{\"standardHit\":\($0 < 12),\"learnedHit\":\($0 < 8)}" }.joined(separator: ",")
        let t = try JSONDecoder().decode(TasteModel.self, from: Data("{\"faceWeight\":0.75,\"log\":[\(entries)]}".utf8))
        #expect(t.isPaused && t.effectiveWeight == 0.5)
        let same = entries.replacingOccurrences(of: "\"learnedHit\":false", with: "\"learnedHit\":true")
        let better = try JSONDecoder().decode(TasteModel.self, from: Data("{\"faceWeight\":0.75,\"log\":[\(same)]}".utf8))
        #expect(!better.isPaused)
        let equal = (0..<20).map { "{\"standardHit\":\($0 < 12),\"learnedHit\":\($0 >= 8)}" }.joined(separator: ",")
        #expect(try JSONDecoder().decode(TasteModel.self, from: Data("{\"faceWeight\":0.7,\"log\":[\(equal)]}".utf8)).isPaused)
        #expect(try !JSONDecoder().decode(TasteModel.self, from: Data("{\"faceWeight\":0.5,\"log\":[\(equal)]}".utf8)).isPaused)
        let wild = try JSONDecoder().decode(TasteModel.self, from: Data("{\"faceWeight\":9}".utf8))
        #expect(wild.faceWeight == 0.8)
    }

    @Test func recordingAPackTeachesOnlyClearChoices() {
        let round = PackRound(id: "g", kind: .similar, contenders: ["face", "sharp"])
        let best = BestShot(id: "sharp", reason: .sharpest, measures: [faceShot, sharpShot])
        var pick = Duel(contenders: round.contenders); pick.choose(.champion)
        var both = Duel(contenders: round.contenders); both.choose(.both)
        var d = GameData()
        d.record([PackLogic.result(round: round, duel: both, best: best, favorites: [])], at: Date())
        d.record([PackLogic.result(round: round, duel: pick, best: best, favorites: [], unseen: ["sharp"])], at: Date())
        #expect(d.taste.log.isEmpty)
        d.record([PackLogic.result(round: round, duel: pick, best: best, favorites: [])], at: Date())
        #expect(d.taste.log.count == 1 && d.taste.faceWeight > 0.5)
    }

    @Test func aiChoiceKeepsItsReasons() {
        let a = BestShotPicker.Analysis(measures: [faceShot, sharpShot], favorite: nil, isMeasured: true)
        #expect(BestShotPicker.decide(a, faceWeight: 0.5)?.reason == .sharpest)
        #expect(BestShotPicker.decide(a, faceWeight: 0.8)?.reason == .bestFace)
        let favorite = BestShotPicker.Analysis(measures: [], favorite: "x", isMeasured: true)
        #expect(BestShotPicker.decide(favorite, faceWeight: 0.8) == BestShot(id: "x", reason: .favorite))
    }

    // MARK: パック・通知・ウィジェット・着せ替え

    @Test func packPrefersPhotosOnTheDevice() async {
        let rounds = (0..<6).map { PackRound(id: "\($0)", kind: .similar, contenders: ["\($0)a", "\($0)b"]) }
        let some = await PackBuilder.preferLocal(rounds, limit: 3) { !["0b", "2a"].contains($0) }
        #expect(some.map(\.id) == ["1", "3", "4"])
        let none = await PackBuilder.preferLocal(rounds, limit: 3) { _ in false }
        #expect(none.map(\.id) == ["0", "1", "2"])
    }

    @Test func remindersKeepMonthlyUntilDaysAreChosen() {
        #expect(ReminderScheduler.plan(stored: nil, wasEnabled: true) == .monthly)
        #expect(ReminderScheduler.plan(stored: nil, wasEnabled: false) == .weekend)
        #expect(ReminderPlan.monthly.triggers.map(\.id) == ["monthly_cleanup_reminder"])
        let t = ReminderPlan(days: [7, 1, 9], hour: 20, minute: 5).triggers
        #expect(t.map(\.id) == ["pack_reminder_1", "pack_reminder_7"] && t[1].date.weekday == 7 && t[1].date.minute == 5)
        #expect(Set(t.map(\.id)).isSubset(of: ReminderPlan.allIDs))
    }

    @Test func widgetCountsByDateAndRemovesPhoto() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = WidgetFiles(directory: dir)
        #expect(files.load() == WidgetSnapshot())
        let s = WidgetSnapshot(playedDays: ["2026-12-30", "2026-12-31"], albumCount: 2, photoMonth: "2026-12", photoID: "a")
        try files.save(s, photo: Data([1]))
        #expect(files.load() == s && FileManager.default.fileExists(atPath: files.photoURL.path))
        #expect(s.daysPlayed(inMonthOf: day("2026-12-31")) == 2 && s.hasPlayed(on: day("2026-12-31")))
        #expect(s.daysPlayed(inMonthOf: day("2027-01-01")) == 0 && !s.hasPlayed(on: day("2027-01-01")))
        try files.save(WidgetSnapshot(), photo: nil)
        #expect(!FileManager.default.fileExists(atPath: files.photoURL.path))
    }

    @MainActor @Test func widgetPhotoPrefersLatestWinner() {
        var d = data([("a", "2026-11-02"), ("b", "2026-12-03"), ("c", "2026-12-04")])
        #expect(WidgetSync.photo(in: d, missing: [], now: day("2026-12-20"))?.id == "c")
        d.setWinner("a", month: "2026-11"); d.setWinner("b", month: "2026-12")
        #expect(WidgetSync.photo(in: d, missing: [], now: day("2026-12-20"))! == ("b", "2026-12"))
        #expect(WidgetSync.photo(in: d, missing: ["b"], now: day("2026-12-20"))! == ("a", "2026-11"))
    }

    @Test func themesNeedPurchase() {
        #expect(CardTheme.current(stored: "sea", owned: false) == .standard)
        #expect(CardTheme.current(stored: "sea", owned: true) == .sea)
        #expect(CardTheme.current(stored: "?", owned: true) == .standard)
    }

    @MainActor @Test func linksNeverInterruptAGame() {
        #expect(DeepLink.canLeave([], gameInProgress: false) && DeepLink.canLeave([.album, .calendar], gameInProgress: false))
        #expect(!DeepLink.canLeave([.pack], gameInProgress: true) && !DeepLink.canLeave([.similar], gameInProgress: false))
        // 終わったパックと、削除が終わった画面からは移動できる
        #expect(DeepLink.canLeave([.pack], gameInProgress: false))
        #expect(DeepLink.canLeave([.grid(.blurry), .completion(count: 1, bytes: 1, kind: .blurry)], gameInProgress: false))
        let router = Router()
        router.path = [.pack]; router.isGameInProgress = true
        router.push(.album)
        #expect(router.isGameInProgress)
        router.popToRoot()
        #expect(!router.isGameInProgress)
    }

    @Test func themesDoNotDiscardRemoveAdsResult() {
        let ads = PurchaseManager.removeAdsProductID, themes = PurchaseManager.themesProductID
        #expect(PurchaseManager.isCurrent(ads, [:], [themes: 1]))
        #expect(!PurchaseManager.isCurrent(themes, [:], [themes: 1]))
    }

    // MARK: 利用状況

    @Test func usageStaysOffUntilConfiguredAndAllowed() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var sent: [URLRequest] = []
        let none = UsageReporter(config: nil, defaults: defaults) { sent.append($0) }
        none.isOn = true
        none.record("pack_started", ["rounds": 3])
        #expect(!none.isOn && sent.isEmpty)
        #expect(UsageReporter.Config(appID: "", namespace: "x") == nil && UsageReporter.Config(appID: "A", namespace: "a/b") == nil)

        let r = UsageReporter(config: .init(appID: "A", namespace: "test"), defaults: UserDefaults(suiteName: UUID().uuidString)!) { sent.append($0) }
        r.record("pack_started", ["rounds": 3])
        #expect(sent.isEmpty)
        r.isOn = true
        r.record("delete_failed", ["error": "secret"])
        #expect(sent.isEmpty)
        r.record("pack_started", ["rounds": 3, "similar": 2, "bytes": 99])
        let item = try #require((try JSONSerialization.jsonObject(with: sent[0].httpBody!) as? [[String: Any]])?.first)
        #expect(sent[0].url?.absoluteString == "https://nom.telemetrydeck.com/v3/test/")
        #expect(Set(item.keys) == ["appID", "clientUser", "sessionID", "type", "receivedAt", "isTestMode", "Game.rounds"])
        r.isOn = false
        r.isOn = true
        r.record("final_finished", ["photos": 4])
        let next = try #require((try JSONSerialization.jsonObject(with: sent[1].httpBody!) as? [[String: Any]])?.first)
        #expect(next["clientUser"] as? String != item["clientUser"] as? String && next["sessionID"] as? String != item["sessionID"] as? String)
        #expect(next["Game.photos"] == nil)
        r.isOn = false
        r.record("pack_started", ["rounds": 3])
        #expect(sent.count == 2)
    }

    // MARK: 翻訳

    @Test(arguments: ["Localizable", "Widget"]) func translationsMatch(_ table: String) throws {
        func load(_ l: String) throws -> [String: String] {
            let url = try #require(Bundle.main.url(forResource: table, withExtension: "strings", subdirectory: nil, localization: l))
            return try #require(NSDictionary(contentsOf: url) as? [String: String])
        }
        func formats(_ s: String) -> [String] {
            let r = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?[@d%]")
            // 番号のない指定は、出てくる順に番号を付けて比べる
            var next = 0
            return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.map { f in
                guard f != "%%", !f.contains("$") else { return f }
                next += 1
                return "%\(next)$" + f.dropFirst()
            }.sorted()
        }
        let en = try load("en")
        for l in ["ja", "zh-Hans", "zh-Hant", "zh-HK"] {
            let other = try load(l)
            #expect(Set(other.keys) == Set(en.keys), "\(l)")
            for (k, v) in en { #expect(formats(other[k] ?? "") == formats(v), "\(l) \(k)") }
            if l == "zh-Hans" { #expect(!other.values.contains { $0.contains("游戏") }) }
        }
    }
}
