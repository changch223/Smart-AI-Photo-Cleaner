//
//  SimilarityMath.swift
//  Free Photo CleanUp APP
//

import Foundation
import Accelerate

/// L2 正規化；空或零向量回傳 []
func normalizedVector(_ v: [Float]) -> [Float] {
    guard !v.isEmpty else { return [] }
    var sumSq: Float = 0
    vDSP_svesq(v, 1, &sumSq, vDSP_Length(v.count))
    let norm = sumSq.squareRoot()
    guard norm > 0, norm.isFinite else { return [] }
    var divisor = norm
    var out = [Float](repeating: 0, count: v.count)
    vDSP_vsdiv(v, 1, &divisor, &out, 1, vDSP_Length(v.count))
    return out
}

func dotProduct(_ a: [Float], _ b: [Float]) -> Float {
    guard !a.isEmpty, a.count == b.count else { return 0 }
    var r: Float = 0
    vDSP_dotpr(a, 1, b, 1, &r, vDSP_Length(a.count))
    return r
}

/// Union-find 連通元件，只回傳 ≥ 2 members 的群組
func groupsFromPairs(_ pairs: [(String, String)]) -> [[String]] {
    var parent: [String: String] = [:]
    func find(_ x: String) -> String {
        var root = x
        while let p = parent[root], p != root { root = p }
        var cur = x
        while let p = parent[cur], p != root { parent[cur] = root; cur = p }
        return root
    }
    for (a, b) in pairs {
        if parent[a] == nil { parent[a] = a }
        if parent[b] == nil { parent[b] = b }
        let ra = find(a), rb = find(b)
        if ra != rb { parent[ra] = rb }
    }
    var comps: [String: Set<String>] = [:]
    for k in parent.keys { comps[find(k), default: []].insert(k) }
    return comps.values.filter { $0.count >= 2 }.map { $0.sorted() }
}

/// 每個位置 p 展開成 [p-window, p+window]（夾在 0...count-1），合併重疊/相鄰區間
func mergedWorkRanges(unscannedPositions: [Int], count: Int, window: Int) -> [ClosedRange<Int>] {
    guard count > 0, !unscannedPositions.isEmpty else { return [] }
    var result: [ClosedRange<Int>] = []
    for p in unscannedPositions.sorted() {
        let lo = max(0, p - window)
        let hi = min(count - 1, p + window)
        guard lo <= hi else { continue }
        if let last = result.last, lo <= last.upperBound + 1 {
            result[result.count - 1] = last.lowerBound...max(last.upperBound, hi)
        } else {
            result.append(lo...hi)
        }
    }
    return result
}
