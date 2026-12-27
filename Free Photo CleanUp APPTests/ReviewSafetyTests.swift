//
//  ReviewSafetyTests.swift
//  Free Photo CleanUp APPTests
//
//  削除の安全性（レビュー判断ロジック）・索引マイグレーション・ぼかし検出のテスト
//

import Testing
import Foundation
import CoreImage
import CoreGraphics
@testable import Free_Photo_CleanUp_APP

struct ReviewSafetyTests {

    private func group(_ id: String, _ members: [String]) -> SimilarGroup {
        SimilarGroup(id: id, assetIDs: members, totalBytes: 0, deletableBytes: 0)
    }

    // MARK: A1 bulk confirm / staged

    @Test func bulkConfirmExcludesSkippedAndPassedGroups() {
        let gs = [group("g0", ["a", "b"]), group("g1", ["c", "d"]), group("g2", ["e", "f"]),
                  group("g3", ["g", "h"]), group("g4", ["i", "j"])]
        // g0 は通過済み(確定)、g1 はスキップ済み、現在位置は index 2
        let t = ReviewLogic.bulkConfirmTargets(groups: gs, currentIndex: 2,
                                               confirmed: ["g0"], skipped: ["g1"])
        #expect(t.map(\.id) == ["g2", "g3", "g4"])
    }

    @Test func bulkConfirmNeverTouchesSkippedEvenAheadOfCursor() {
        let gs = [group("g0", ["a", "b"]), group("g1", ["c", "d"]), group("g2", ["e", "f"])]
        // スキップ済みでも、通過済みでも、確定済みでも対象外
        let t = ReviewLogic.bulkConfirmTargets(groups: gs, currentIndex: 0,
                                               confirmed: ["g2"], skipped: ["g1"])
        #expect(t.map(\.id) == ["g0"])
        // 通過済み（index < current）のスキップ・未確定グループも触らない
        let t2 = ReviewLogic.bulkConfirmTargets(groups: gs, currentIndex: 2, confirmed: [], skipped: ["g0"])
        #expect(t2.map(\.id) == ["g2"])
    }

    @Test func stagedIDsAreNonKeptMembersOfConfirmedGroupsOnly() {
        let gs = [group("g0", ["a", "b", "c"]), group("g1", ["d", "e"]), group("g2", ["f", "g"])]
        let keep: [String: Set<String>] = ["g0": ["b"], "g1": ["d"], "g2": ["f"]]
        // g0 のみ確定。g1 は未確定（スキップ含む）、g2 も未確定 → 何も寄与しない
        let staged = ReviewLogic.stagedIDs(groups: gs, keep: keep, confirmed: ["g0"])
        #expect(staged == ["a", "c"])
        #expect(ReviewLogic.stagedIDs(groups: gs, keep: keep, confirmed: []).isEmpty)
    }

    @Test func confirmedGroupWithoutKeepSetStagesNothing() {
        let gs = [group("g0", ["a", "b"])]
        #expect(ReviewLogic.stagedIDs(groups: gs, keep: [:], confirmed: ["g0"]).isEmpty)
    }

    // MARK: A2 validatedDeletion

    @Test func validatedDeletionUnchangedWhenEverythingExists() {
        let gs = [group("g0", ["a", "b", "c"])]
        let v = ReviewLogic.validatedDeletion(groups: gs, keep: ["g0": ["b"]], confirmed: ["g0"],
                                              liveIDs: ["a", "b", "c"])
        #expect(v.ids == ["a", "c"])
        #expect(v.droppedGroupIDs.isEmpty)
        #expect(v.missingCount == 0)
    }

    @Test func validatedDeletionDropsGroupWhenKeptPhotoVanished() {
        let gs = [group("g0", ["a", "b"]), group("g1", ["c", "d"])]
        let keep: [String: Set<String>] = ["g0": ["b"], "g1": ["d"]]
        // g0 の残す写真 b が消えた → g0 は丸ごと除外（a も消さない）。g1 は通常どおり
        let v = ReviewLogic.validatedDeletion(groups: gs, keep: keep, confirmed: ["g0", "g1"],
                                              liveIDs: ["a", "c", "d"])
        #expect(v.ids == ["c"])
        #expect(v.droppedGroupIDs == ["g0"])
    }

    @Test func validatedDeletionKeepsRemainingCandidatesWhenSomeVanished() {
        let gs = [group("g0", ["a", "b", "c", "d"])]
        let v = ReviewLogic.validatedDeletion(groups: gs, keep: ["g0": ["d"]], confirmed: ["g0"],
                                              liveIDs: ["a", "c", "d"])   // b が消えた
        #expect(v.ids == ["a", "c"])
        #expect(v.missingCount == 1)
        #expect(v.droppedGroupIDs.isEmpty)
    }

    @Test func validatedDeletionIgnoresUnconfirmedGroups() {
        let gs = [group("g0", ["a", "b"])]
        let v = ReviewLogic.validatedDeletion(groups: gs, keep: ["g0": ["a"]], confirmed: [], liveIDs: ["a", "b"])
        #expect(v.ids.isEmpty)
    }

    @Test func validatedDeletionAnyKeptSurvivorIsEnough() {
        let gs = [group("g0", ["a", "b", "c"])]
        // 残す a, b のうち a だけ消えても b が残っていれば c は削除してよい
        let v = ReviewLogic.validatedDeletion(groups: gs, keep: ["g0": ["a", "b"]], confirmed: ["g0"],
                                              liveIDs: ["b", "c"])
        #expect(v.ids == ["c"])
        #expect(v.droppedGroupIDs.isEmpty)
    }

    // MARK: B 索引マイグレーション

    @Test func oldIndexWithoutAnalysisVersionIsMigrated() throws {
        let json = """
        {"version":3,"assets":{"a":{"size":10,"sharpness":1,"isBlurry":true,"isScreenshot":false}},
         "pairs":[["a","b"]],"videoSizes":{"v":99}}
        """
        var d = try JSONDecoder().decode(LibraryIndexData.self, from: Data(json.utf8))
        #expect(d.analysisVersion == 1)
        let changed = d.migrateIfNeeded()
        #expect(changed)
        #expect(d.analysisVersion == LibraryIndexData.currentAnalysisVersion)
        #expect(d.assets.isEmpty)
        #expect(d.pairs.isEmpty)
        #expect(d.lastScanCompletedAt == nil)
        #expect(d.videoSizes == ["v": 99])   // 解析に依存しないものは残す
    }

    @Test func currentIndexIsNotMigrated() throws {
        var d = LibraryIndexData()
        d.assets["a"] = IndexedAsset(size: 1, sharpness: 5, isBlurry: false, isScreenshot: false, created: nil)
        let data = try JSONEncoder().encode(d)
        var back = try JSONDecoder().decode(LibraryIndexData.self, from: data)
        #expect(back.analysisVersion == 2)
        let changed = back.migrateIfNeeded()
        #expect(!changed)
        #expect(back.assets["a"] != nil)
    }

    // MARK: B ぼかし検出（合成画像）

    /// 2px セルのランダム白黒ノイズ（決定的）
    private func noiseImage(side: Int) -> CGImage {
        var state: UInt64 = 0x2545F4914F6CDD1D
        func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state }
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let cell = 2
        for cy in 0..<(side / cell) {
            for cx in 0..<(side / cell) {
                let v: UInt8 = next() % 2 == 0 ? 20 : 235
                for y in 0..<cell { for x in 0..<cell {
                    let i = ((cy * cell + y) * side + cx * cell + x) * 4
                    px[i] = v; px[i + 1] = v; px[i + 2] = v; px[i + 3] = 255
                } }
            }
        }
        let ctx = px.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        }
        return ctx.makeImage()!
    }

    private func gaussian(_ cg: CGImage, sigma: Double) -> CGImage {
        let ci = CIImage(cgImage: cg)
        let out = ci.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: sigma]).cropped(to: ci.extent)
        return CIContext().createCGImage(out, from: ci.extent)!
    }

    @Test func sharpTextureIsNotBlurryAndBlurredIs() throws {
        let sharp = noiseImage(side: 448)
        let soft = gaussian(sharp, sigma: 3)
        let heavy = gaussian(sharp, sigma: 6)

        let ms = try #require(BlurDetector.measure(sharp))
        let mo = try #require(BlurDetector.measure(soft))
        let mh = try #require(BlurDetector.measure(heavy))

        // 銳利度（分散）は鮮明さに対して単調
        #expect(ms.variance > mo.variance)
        #expect(mo.variance > mh.variance)
        // 判定: シャープは非ぼやけ、ぼかしはぼやけ
        #expect(!BlurDetector.isBlurry(ms))
        #expect(BlurDetector.isBlurry(mo))
        // 内部が計測されている（外周リングだけではない）: 全面ノイズなので分散は大きい
        #expect(ms.variance > 500)
    }

    @Test func flatImageIsNeverFlaggedBlurry() throws {
        let ctx = CGContext(data: nil, width: 224, height: 224, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.5, green: 0.6, blue: 0.7, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 224, height: 224))
        let m = try #require(BlurDetector.measure(ctx.makeImage()!))
        #expect(!BlurDetector.isBlurry(m))   // 迷ったら「ぼやけていない」
    }
}
