//
//  BestShotPicker.swift
//  Free Photo CleanUp APP
//

import Foundation
import Photos
import UIKit
import Vision

enum BestShotReason: String { case favorite, sharpest, bestFace, overall }

struct BestShot: Equatable {
    let id: String
    let reason: BestShotReason
    /// 全員の鮮明さを測れたか。false なら比較の根拠がない
    var isMeasured = true
}

enum BestShotPicker {
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [String: BestShot] = [:]
        func get(_ k: String) -> BestShot? { lock.lock(); defer { lock.unlock() }; return store[k] }
        func set(_ k: String, _ v: BestShot) { lock.lock(); store[k] = v; lock.unlock() }
    }
    private static let cache = Cache()

    private struct Member: @unchecked Sendable {
        let id: String
        let isFavorite: Bool
        let area: Int
        let created: Date
    }

    static func pick(from ids: [String]) async -> BestShot? {
        guard !ids.isEmpty else { return nil }
        let key = ids.sorted().joined(separator: "|")
        if let hit = cache.get(key) { return hit }

        // 銳利度來自主執行緒上的 ScanEngine
        let sharp: [String: Float] = await MainActor.run {
            var d: [String: Float] = [:]
            for id in ids { if let s = ScanEngine.shared.sharpness(of: id) { d[id] = s } }
            return d
        }
        let unmeasured = ids.filter { sharp[$0] == nil }

        let (result, complete): (BestShot?, Bool) = await Task.detached(priority: .userInitiated) {
            // 未スキャンの写真は、ここで鮮明さを測る
            var sharp = sharp
            for id in unmeasured {
                if let cg = await PhotoImageLoader.shared.image(for: id, targetSize: CGSize(width: 224, height: 224),
                                                                allowNetwork: false)?.cgImage,
                   let m = BlurDetector.measure(cg) { sharp[id] = m.variance }
            }
            var best = await compute(ids: ids, sharp: sharp)
            let complete = ids.allSatisfy { sharp[$0] != nil }
            if !complete, best?.reason != .favorite { best?.isMeasured = false }
            return (best, complete)
        }.value
        if let result, result.isMeasured, complete { cache.set(key, result) }
        return result
    }

    static func suggestedKeep(for ids: [String]) async -> (best: BestShot?, keep: Set<String>) {
        let best = await pick(from: ids)
        // お気に入りと、自分で選んだベストアルバムの写真は最初から「残す」にする
        let album = await MainActor.run { GameStore.shared.albumIDs }
        var keep = favoriteIDs(in: ids).union(album.intersection(ids))
        if let best { keep.insert(best.id) }
        return (best, keep)
    }

    /// いま「お気に入り」になっている写真（キャッシュしない）
    static func currentFavorites(in ids: [String]) async -> Set<String> {
        guard !ids.isEmpty else { return [] }
        return await Task.detached(priority: .userInitiated) { favoriteIDs(in: ids) }.value
    }

    // MARK: - Private

    private static func favoriteIDs(in ids: [String]) -> Set<String> {
        var s = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in
            if a.isFavorite { s.insert(a.localIdentifier) }
        }
        return s
    }

    private static func compute(ids: [String], sharp: [String: Float]) async -> BestShot? {
        var members: [Member] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in
            members.append(Member(id: a.localIdentifier, isFavorite: a.isFavorite,
                                  area: a.pixelWidth * a.pixelHeight,
                                  created: a.creationDate ?? .distantPast))
        }
        guard !members.isEmpty else { return nil }

        // 同分時：像素面積大者優先，再來較新者
        func better(_ a: Member, _ b: Member, _ sa: Float, _ sb: Float) -> Bool {
            if sa != sb { return sa > sb }
            if a.area != b.area { return a.area > b.area }
            if a.created != b.created { return a.created > b.created }
            return a.id < b.id
        }

        let favorites = members.filter { $0.isFavorite }
        if !favorites.isEmpty {
            let winner = favorites.min { better($0, $1, sharp[$0.id] ?? 0, sharp[$1.id] ?? 0) }!
            Log.review("bestshot members=\(members.count) chosen=\(Log.short(winner.id)) reason=favorite favorites=\(favorites.count) sharp=\(fmt(sharp[winner.id] ?? 0))")
            return BestShot(id: winner.id, reason: .favorite)
        }

        let sharpValues = members.map { sharp[$0.id] ?? 0 }
        let lo = sharpValues.min() ?? 0, hi = sharpValues.max() ?? 0
        func normSharp(_ id: String) -> Float {
            hi > lo ? ((sharp[id] ?? 0) - lo) / (hi - lo) : 0
        }

        var faces: [String: Float] = [:]
        for m in members {
            if Task.isCancelled { break }
            faces[m.id] = await faceQuality(id: m.id)
        }
        let facesMeasured = faces.count == members.count   // 画像を読めなかった写真があれば、比較の根拠にしない
        let anyFace = faces.values.contains { $0 > 0 }
        let topFace = faces.values.max() ?? 0

        if !anyFace {
            let winner = members.min { better($0, $1, normSharp($0.id), normSharp($1.id)) }!
            Log.review("bestshot members=\(members.count) chosen=\(Log.short(winner.id)) reason=sharpest noFace scores=[\(scoreList(members, sharp))]")
            return BestShot(id: winner.id, reason: .sharpest, isMeasured: facesMeasured)
        }
        func score(_ m: Member) -> Float { 0.5 * normSharp(m.id) + 0.5 * (faces[m.id] ?? 0) }
        let winner = members.min { better($0, $1, score($0), score($1)) }!
        let reason: BestShotReason = (faces[winner.id] ?? 0) >= topFace ? .bestFace
            : (sharp[winner.id] ?? 0) >= hi ? .sharpest : .overall
        let detail = members.map { "\(Log.short($0.id)):sharp=\(fmt(sharp[$0.id] ?? 0)),face=\(fmt(faces[$0.id] ?? 0)),score=\(fmt(score($0)))" }.joined(separator: " ")
        Log.review("bestshot members=\(members.count) chosen=\(Log.short(winner.id)) reason=\(reason.rawValue) scores=[\(detail)]")
        return BestShot(id: winner.id, reason: reason, isMeasured: facesMeasured)
    }

    private static func fmt(_ v: Float) -> String { String(format: "%.2f", v) }

    private static func scoreList(_ members: [Member], _ sharp: [String: Float]) -> String {
        members.map { "\(Log.short($0.id)):\(fmt(sharp[$0.id] ?? 0))" }.joined(separator: " ")
    }

    /// 該照片中最高的人臉品質；無人臉 = 0，圖片讀取失敗 = nil
    private static func faceQuality(id: String) async -> Float? {
        guard let img = await PhotoImageLoader.shared.image(for: id, targetSize: CGSize(width: 512, height: 512),
                                                            contentMode: .aspectFit, allowNetwork: false),
              let cg = img.cgImage else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<Float, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectFaceCaptureQualityRequest()
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                var best: Float = 0
                if (try? handler.perform([request])) != nil {
                    for obs in request.results ?? [] {
                        if let q = obs.faceCaptureQuality { best = max(best, q) }
                    }
                }
                cont.resume(returning: best)
            }
        }
    }
}
