import Testing
import Foundation
@testable import Free_Photo_CleanUp_APP

struct BestOneGameTests {
    private func round(_ ids: [String], _ kind: PackRound.Kind = .similar, id: String = "g") -> PackRound {
        PackRound(id: id, kind: kind, contenders: ids)
    }
    private func group(_ id: String, _ ids: [String]) -> SimilarGroup {
        SimilarGroup(id: id, assetIDs: ids, totalBytes: 0, deletableBytes: 0)
    }

    @Test func challengerTakesOver() {
        var d = Duel(contenders: ["a", "b", "c"])
        d.choose(.challenger); d.choose(.champion)
        #expect(d.isFinished && d.champion == "b" && d.kept == ["b"])
    }

    @Test func bothSurvivesLaterLoss() {
        var d = Duel(contenders: ["a", "b", "c"])
        d.choose(.both); d.choose(.challenger)
        #expect(d.champion == "c" && d.kept == ["a", "b", "c"])
    }

    @Test func favoritesNeverBecomeCandidates() {
        var d = Duel(contenders: ["a", "b", "c"])
        d.choose(.challenger); d.choose(.champion)
        let r = PackLogic.result(round: round(["a", "b", "c"]), duel: d, best: BestShot(id: "a", reason: .favorite), favorites: ["a"])
        #expect(r.candidates == ["c"])
    }

    @Test func memoryRoundsNeverProduceCandidates() {
        var d = Duel(contenders: ["a", "b"])
        d.choose(.champion)
        let r = PackLogic.result(round: round(["a", "b"], .memory(yearsAgo: 2)), duel: d, best: nil, favorites: [])
        #expect(r.candidates.isEmpty)
        #expect(PackLogic.validatedDeletion(results: [r], restored: [], liveIDs: ["a", "b"]).isEmpty)
    }

    @Test func largeGroupsShowFourAndReturnForTheRest() {
        let ids = (0..<10).map { "p\($0)" }
        let first = PackLogic.contenders(from: ids, judged: [])!
        #expect(first.count == 4)
        let second = PackLogic.contenders(from: ids, judged: Set(first))!
        #expect(second.count == 4 && Set(second).isDisjoint(with: first))
        #expect(PackLogic.contenders(from: ids, judged: Set(ids)) == nil)
    }

    @Test func oneNewPhotoMeetsJudgedOnes() {
        let c = PackLogic.contenders(from: ["a", "b", "c"], judged: ["a", "b"])!
        #expect(c == ["a", "b", "c"])
    }

    @Test func packTakesThreeUnjudgedGroups() {
        let gs = (0..<5).map { group("g\($0)", ["\($0)a", "\($0)b"]) }
        #expect(PackLogic.similarRounds(groups: gs, judged: ["0a", "0b"]).map(\.id) == ["g1", "g2", "g3"])
    }

    @Test func deletionSkipsRoundWhoseKeeperVanished() {
        var d = Duel(contenders: ["a", "b"]); d.choose(.champion)
        let r = PackLogic.result(round: round(["a", "b"]), duel: d, best: nil, favorites: [])
        #expect(PackLogic.validatedDeletion(results: [r], restored: [], liveIDs: ["b"]).isEmpty)
        #expect(PackLogic.validatedDeletion(results: [r], restored: [], liveIDs: ["a", "b"]) == ["b"])
        #expect(PackLogic.validatedDeletion(results: [r], restored: ["b"], liveIDs: ["a", "b"]).isEmpty)
    }

    @Test func undoRestoresAcrossReveal() {
        var s = PackSession(rounds: [round(["a", "b"], id: "1"), round(["c", "d"], id: "2")])!
        s.choose(.challenger); s.reveal(best: nil, favorites: [])
        #expect(s.stage == .reveal && s.results.count == 1)
        s.undo()
        #expect(s.stage == .duel && s.results.isEmpty && !s.duel.isFinished && !s.canUndo)
        s.choose(.champion); s.reveal(best: nil, favorites: []); s.advance()
        s.undo()
        #expect(s.index == 0 && s.stage == .reveal && s.results.count == 1)
        s.advance(); s.choose(.both); s.reveal(best: nil, favorites: []); s.advance()
        #expect(s.stage == .result && s.results.count == 2 && !s.canUndo)
    }

    @Test func pointsDoNotDependOnKeeping() {
        var one = Duel(contenders: ["a", "b"]); one.choose(.champion)
        var all = Duel(contenders: ["a", "b"]); all.choose(.both)
        var x = GameData(), y = GameData()
        x.record([PackLogic.result(round: round(["a", "b"]), duel: one, best: nil, favorites: [])], at: .now)
        y.record([PackLogic.result(round: round(["a", "b"]), duel: all, best: nil, favorites: [])], at: .now)
        #expect(x.points == y.points && x.points == 10 && x.album.map(\.id) == ["a"])
    }

    @MainActor @Test func storeSurvivesReload() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        var d = Duel(contenders: ["a", "b"]); d.choose(.champion)
        GameStore(url: url).record([PackLogic.result(round: round(["a", "b"]), duel: d, best: nil, favorites: [])])
        let again = GameStore(url: url)
        #expect(again.data.judged == ["a", "b"] && again.data.daysPlayed(inMonthOf: .now) == 1)
    }

    @Test func tasteTypes() {
        func r(_ kept: Set<String>, ai: String) -> RoundResult {
            RoundResult(round: round(["a", "b", "c"]), picks: ["a"], kept: kept, aiPick: ai, reason: .sharpest)
        }
        #expect(PackLogic.tasteType([r(["a", "b", "c"], ai: "a")]) == .collector)
        #expect(PackLogic.tasteType([r(["a"], ai: "a")]) == .buddy)
        #expect(PackLogic.tasteType([r(["a"], ai: "b")]) == .original)
        #expect(PackLogic.tasteType([r(["a"], ai: "a"), r(["a"], ai: "b")]) == .balanced)
    }

    @Test func unseenPhotosAreKeptAndNeverRecorded() {
        // a は読み込めず、b を選んだ。その後 c に負けても a は残る
        var d = Duel(contenders: ["a", "b", "c"])
        d.choose(.challenger, keepLoser: true); d.choose(.challenger)
        let r = PackLogic.result(round: round(["a", "b", "c"]), duel: d, best: nil, favorites: [], unseen: ["a"])
        #expect(r.picks.contains("c") && !r.candidates.contains("a"))
        var both = Duel(contenders: ["x", "y"]); both.choose(.both)
        let u = PackLogic.result(round: round(["x", "y"]), duel: both, best: nil, favorites: [], unseen: ["x", "y"])
        var g = GameData(); g.record([u], at: .now)
        #expect(g.album.isEmpty && g.judged.isEmpty)
    }

    @Test func contendersAreNeighbours() {
        let ids = (0..<100).map { "p\($0)" }
        #expect(PackLogic.contenders(from: ids, judged: []) == ["p0", "p1", "p2", "p3"])
        #expect(PackLogic.contenders(from: ids, judged: Set(ids).subtracting(["p2", "p50"])) == ["p2", "p3", "p4", "p5"])
        #expect(PackLogic.contenders(from: ids, judged: Set(ids).subtracting(["p99"])) == ["p96", "p97", "p98", "p99"])
    }

    @Test func secondTapFromTheSameScreenIsIgnored() {
        var d = Duel(contenders: ["a", "b", "c"])
        #expect(d.isShowing("a", "b"))
        d.choose(.challenger)
        #expect(!d.isShowing("a", "b") && d.isShowing("b", "c"))
    }

    @Test func ungroundedAIPickIsHidden() {
        var d = Duel(contenders: ["a", "b"]); d.choose(.champion)
        let r = PackLogic.result(round: round(["a", "b"]), duel: d,
                                 best: BestShot(id: "b", reason: .sharpest, isMeasured: false), favorites: [])
        #expect(r.aiPick == nil && r.reason == nil && r.candidates == ["b"])
    }

    @MainActor @Test func unloadableRoundIsPostponed() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        var d = Duel(contenders: ["a", "b"]); d.choose(.both)
        let store = GameStore(url: url)
        store.record([PackLogic.result(round: round(["a", "b"]), duel: d, best: nil, favorites: [], unseen: ["a", "b"])])
        #expect(store.skipped == ["a", "b"] && store.data.judged.isEmpty)
        #expect(PackLogic.similarRounds(groups: [group("g", ["a", "b"])], judged: store.skipped).isEmpty)
    }

    @Test func keepBothIsNotASinglePick() {
        var d = Duel(contenders: ["a", "b"]); d.choose(.both)
        let r = PackLogic.result(round: round(["a", "b"]), duel: d, best: BestShot(id: "a", reason: .sharpest), favorites: [])
        #expect(r.picks == ["a", "b"] && !r.isCompared && !r.matchesAI && r.candidates.isEmpty)
        var g = GameData(); g.record([r], at: .now)
        #expect(g.album.map(\.id) == ["a", "b"])
    }

    @Test func neitherRejectsBothButNeverFavorites() {
        var d = Duel(contenders: ["a", "b"]); d.choose(.neither)
        #expect(d.isFinished && d.kept.isEmpty)
        let r = PackLogic.result(round: round(["a", "b"]), duel: d, best: nil, favorites: [])
        #expect(r.picks.isEmpty && r.candidates == ["a", "b"])
        #expect(PackLogic.validatedDeletion(results: [r], restored: [], liveIDs: ["a", "b"]) == ["a", "b"])
        #expect(PackLogic.validatedDeletion(results: [r], restored: ["a"], liveIDs: ["a", "b"]) == ["b"])
        let f = PackLogic.result(round: round(["a", "b"]), duel: d, best: nil, favorites: ["a"])
        #expect(f.candidates == ["b"])
        var g = GameData(); g.record([r], at: .now)
        #expect(g.album.isEmpty && g.judged == ["a", "b"] && g.points == 10)
    }

    @Test func neitherAsksAboutTheLastOne() {
        var d = Duel(contenders: ["a", "b", "c"]); d.choose(.neither)
        #expect(d.isLastOne && !d.isFinished && d.isShowing("c", nil))
        var keep = d; keep.choose(.both)
        #expect(keep.isFinished && keep.kept == ["c"])
        var drop = d; drop.choose(.neither)
        #expect(drop.isFinished && drop.kept.isEmpty && drop.rejected == ["a", "b", "c"])
    }

    @Test func neitherContinuesWithTheRemainingPair() {
        var d = Duel(contenders: ["a", "b", "c", "d"]); d.choose(.neither)
        #expect(d.isShowing("c", "d") && !d.isChampionJudged)
        d.choose(.champion)
        #expect(d.isFinished && d.kept == ["c"])
    }

    @Test func unloadedPhotoSurvivesNeither() {
        var d = Duel(contenders: ["a", "b"]); d.choose(.neither, keepLoser: true)
        #expect(d.isFinished && d.kept == ["a", "b"] && d.rejected.isEmpty)
    }

    @Test func memoryPhotosNeedAnExplicitNo() {
        var d = Duel(contenders: ["a", "b", "c"]); d.choose(.champion); d.choose(.neither)
        let r = PackLogic.result(round: round(["a", "b", "c"], .recent), duel: d, best: nil, favorites: [])
        #expect(r.candidates == ["a", "c"])
    }
}
