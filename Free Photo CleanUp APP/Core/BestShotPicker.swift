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
    var measures: [ShotMeasure] = []
}

enum BestShotPicker {
    struct Analysis: Equatable {
        let measures: [ShotMeasure]
        let favorite: String?
        let isMeasured: Bool
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [String: Analysis] = [:]
        func get(_ k: String) -> Analysis? { lock.lock(); defer { lock.unlock() }; return store[k] }
        func set(_ k: String, _ v: Analysis) { lock.lock(); store[k] = v; lock.unlock() }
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
        let weight = await MainActor.run { GameStore.shared.data.taste.effectiveWeight }
        if let hit = cache.get(key) { return decide(hit, faceWeight: weight) }

        // 銳利度來自主執行緒上的 ScanEngine
        let sharp: [String: Float] = await MainActor.run {
            var d: [String: Float] = [:]
            for id in ids { if let s = ScanEngine.shared.sharpness(of: id) { d[id] = s } }
            return d
        }
        let unmeasured = ids.filter { sharp[$0] == nil }

        let result: Analysis? = await Task.detached(priority: .userInitiated) {
            // 未スキャンの写真は、ここで鮮明さを測る
            var sharp = sharp
            for id in unmeasured {
                if let cg = await PhotoImageLoader.shared.image(for: id, targetSize: CGSize(width: 224, height: 224),
                                                                allowNetwork: false)?.cgImage,
                   let m = BlurDetector.measure(cg) { sharp[id] = m.variance }
            }
            guard let a = await analyze(ids: ids, sharp: sharp) else { return nil }
            let complete = ids.allSatisfy { sharp[$0] != nil }
            return a.favorite != nil || complete ? a : Analysis(measures: a.measures, favorite: nil, isMeasured: false)
        }.value
        if let result, result.isMeasured, unmeasured.isEmpty || result.favorite == nil { cache.set(key, result) }
        return result.flatMap { decide($0, faceWeight: weight) }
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

    private static func analyze(ids: [String], sharp: [String: Float]) async -> Analysis? {
        var members: [Member] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in
            members.append(Member(id: a.localIdentifier, isFavorite: a.isFavorite,
                                  area: a.pixelWidth * a.pixelHeight,
                                  created: a.creationDate ?? .distantPast))
        }
        guard !members.isEmpty else { return nil }

        let favorites = members.filter { $0.isFavorite }
        if !favorites.isEmpty {
            let winner = ShotMeasure.best(favorites.map {
                ShotMeasure(id: $0.id, sharp: Double(sharp[$0.id] ?? 0), face: 0, area: $0.area, created: $0.created)
            }, faceWeight: 0)
            return Analysis(measures: [], favorite: winner?.id, isMeasured: true)
        }

        let values = members.map { sharp[$0.id] ?? 0 }
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        var faces: [String: Float] = [:]
        for m in members {
            if Task.isCancelled { break }
            faces[m.id] = await faceQuality(id: m.id)
        }
        return Analysis(measures: members.map { m in
            ShotMeasure(id: m.id, sharp: hi > lo ? Double(((sharp[m.id] ?? 0) - lo) / (hi - lo)) : 0,
                        face: Double(faces[m.id] ?? 0), area: m.area, created: m.created)
        }, favorite: nil, isMeasured: faces.count == members.count)   // 画像を読めなかった写真があれば、比較の根拠にしない
    }

    /// 測った値に、いまの好みの割合を当てはめて 1 枚を選ぶ
    static func decide(_ a: Analysis, faceWeight: Double) -> BestShot? {
        if let id = a.favorite { return BestShot(id: id, reason: .favorite) }
        guard let winner = ShotMeasure.best(a.measures, faceWeight: faceWeight) else { return nil }
        let topFace = a.measures.map(\.face).max() ?? 0
        let topSharp = a.measures.map(\.sharp).max() ?? 0
        let reason: BestShotReason = topFace <= 0 ? .sharpest
            : winner.face >= topFace ? .bestFace
            : winner.sharp >= topSharp ? .sharpest : .overall
        let detail = a.measures.map { "\(Log.short($0.id)):sharp=\(fmt($0.sharp)),face=\(fmt($0.face))" }.joined(separator: " ")
        Log.review("bestshot members=\(a.measures.count) faceWeight=\(fmt(faceWeight)) chosen=\(Log.short(winner.id)) reason=\(reason.rawValue) [\(detail)]")
        return BestShot(id: winner.id, reason: reason, isMeasured: a.isMeasured, measures: a.isMeasured ? a.measures : [])
    }

    private static func fmt(_ v: Double) -> String { String(format: "%.2f", v) }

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
