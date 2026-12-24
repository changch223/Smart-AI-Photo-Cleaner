//
//  CoreLogicTests.swift
//  Free Photo CleanUp APPTests
//

import Testing
import Foundation
@testable import Free_Photo_CleanUp_APP

struct CoreLogicTests {

    // MARK: groupsFromPairs
    private func norm(_ g: [[String]]) -> Set<[String]> { Set(g.map { $0.sorted() }) }

    @Test func groupsEmpty() {
        #expect(groupsFromPairs([]).isEmpty)
    }

    @Test func groupsChainsMerge() {
        let g = groupsFromPairs([("a", "b"), ("b", "c"), ("c", "d")])
        #expect(norm(g) == [["a", "b", "c", "d"]])
    }

    @Test func groupsDisjoint() {
        let g = groupsFromPairs([("a", "b"), ("x", "y"), ("y", "z")])
        #expect(norm(g) == [["a", "b"], ["x", "y", "z"]])
    }

    @Test func groupsDuplicatesAndReversed() {
        let g = groupsFromPairs([("a", "b"), ("b", "a"), ("a", "b")])
        #expect(norm(g) == [["a", "b"]])
    }

    // MARK: mergedWorkRanges
    @Test func rangesEmpty() {
        #expect(mergedWorkRanges(unscannedPositions: [], count: 10, window: 3).isEmpty)
        #expect(mergedWorkRanges(unscannedPositions: [1], count: 0, window: 3).isEmpty)
    }

    @Test func rangesSingleAndClamping() {
        #expect(mergedWorkRanges(unscannedPositions: [50], count: 200, window: 10) == [40...60])
        #expect(mergedWorkRanges(unscannedPositions: [2], count: 100, window: 10) == [0...12])
        #expect(mergedWorkRanges(unscannedPositions: [98], count: 100, window: 10) == [88...99])
    }

    @Test func rangesMergeOverlappingAndAdjacent() {
        #expect(mergedWorkRanges(unscannedPositions: [10, 15], count: 100, window: 5) == [5...20])
        // 5...15 與 16...26 相鄰 → 合併
        #expect(mergedWorkRanges(unscannedPositions: [10, 21], count: 100, window: 5) == [5...26])
        // 5...15 與 17...27 不相鄰
        #expect(mergedWorkRanges(unscannedPositions: [10, 22], count: 100, window: 5) == [5...15, 17...27])
    }

    @Test func rangesUnsortedInput() {
        #expect(mergedWorkRanges(unscannedPositions: [80, 10], count: 100, window: 2) == [8...12, 78...82])
    }

    // MARK: vectors
    @Test func identicalVectorsDotIsOne() {
        let v = normalizedVector([1, 2, 3, 4])
        #expect(abs(dotProduct(v, v) - 1) < 1e-5)
    }

    @Test func orthogonalVectorsDotIsZero() {
        let a = normalizedVector([1, 0, 0])
        let b = normalizedVector([0, 5, 0])
        #expect(abs(dotProduct(a, b)) < 1e-6)
    }

    @Test func zeroAndEmptyVectors() {
        #expect(normalizedVector([0, 0, 0]).isEmpty)
        #expect(normalizedVector([]).isEmpty)
        #expect(dotProduct([1, 2], [1]) == 0)
        #expect(dotProduct([], []) == 0)
    }

    // MARK: LibraryIndexData
    private func sample() -> LibraryIndexData {
        var d = LibraryIndexData()
        for id in ["a", "b", "c", "d"] {
            d.assets[id] = IndexedAsset(size: 10, sharpness: 1, isBlurry: false, isScreenshot: false, created: nil)
        }
        d.pairs = [["a", "b"], ["b", "c"], ["c", "d"]]
        d.videoSizes = ["v1": 100, "v2": 200]
        return d
    }

    @Test func pruneDropsMissingAssetsAndPairs() {
        var d = sample()
        d.prune(keeping: ["a", "b", "d", "v1"])
        #expect(Set(d.assets.keys) == ["a", "b", "d"])
        #expect(d.pairs == [["a", "b"]])
        #expect(Set(d.videoSizes.keys) == ["v1"])
    }

    @Test func removeDropsPairsWithRemovedEndpoint() {
        var d = sample()
        d.remove(ids: ["b"])
        #expect(d.assets["b"] == nil)
        #expect(d.pairs == [["c", "d"]])
        d.remove(ids: ["v2"])
        #expect(d.videoSizes["v2"] == nil)
    }
}
