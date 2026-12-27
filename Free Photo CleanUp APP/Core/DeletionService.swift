//
//  DeletionService.swift
//  Free Photo CleanUp APP
//

import Foundation
import Photos

enum DeletionOutcome: Equatable {
    case deleted(count: Int, bytes: Int64)
    case cancelled
    case failed(String)
}

enum DeletionService {
    private struct Fetched: @unchecked Sendable {
        let assets: [PHAsset]
        let ids: Set<String>
        let imageCount: Int
        let bytes: Int64
    }

    /// 現存する id（メインスレッド外で 1 回の fetch）
    static func existingIDs(among ids: [String]) async -> Set<String> {
        guard !ids.isEmpty else { return [] }
        return await Task.detached(priority: .userInitiated) {
            var live = Set<String>()
            PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in
                live.insert(a.localIdentifier)
            }
            return live
        }.value
    }

    @MainActor
    static func delete(ids: [String], kind: String) async -> DeletionOutcome {
        guard !ids.isEmpty else { return .deleted(count: 0, bytes: 0) }

        // インデックスにサイズがあるものはそれを使い、無いものだけ背景で計算する
        let known: [String: Int64] = Dictionary(uniqueKeysWithValues: ids.map { ($0, ScanEngine.shared.size(of: $0)) })
        let fetched: Fetched = await Task.detached(priority: .userInitiated) {
            var assets: [PHAsset] = []
            var live = Set<String>()
            var images = 0
            var bytes: Int64 = 0
            PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in
                assets.append(a)
                live.insert(a.localIdentifier)
                if a.mediaType == .image { images += 1 }
                let cached = known[a.localIdentifier] ?? 0
                bytes += cached > 0 ? cached : AssetSize.bytes(of: a)
            }
            return Fetched(assets: assets, ids: live, imageCount: images, bytes: bytes)
        }.value

        Log.delete("requested=\(ids.count) existing=\(fetched.assets.count) bytes=\(fetched.bytes) kind=\(kind)")

        guard !fetched.assets.isEmpty else {
            // 已不存在：視為已刪除，更新索引
            ScanEngine.shared.applyDeletion(ids: Set(ids), imageCount: 0)
            Log.delete("outcome=none-existed")
            return .deleted(count: 0, bytes: 0)
        }
        let count = fetched.assets.count

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(fetched.assets as NSArray)
            }
        } catch {
            let ns = error as NSError
            if ns.domain == PHPhotosErrorDomain, ns.code == PHPhotosError.userCancelled.rawValue {
                Log.delete("outcome=cancelled")
                return .cancelled
            }
            Log.delete("outcome=failed code=\(ns.code) \(ns.localizedDescription)")
            ReviewPrompt.noteTrouble()
            Analytics.log("delete_failed", ["kind": kind, "error": ns.localizedDescription])
            return .failed(ns.localizedDescription)
        }

        ScanEngine.shared.applyDeletion(ids: Set(ids), imageCount: fetched.imageCount)
        CleanupStats.record(count: count, bytes: fetched.bytes)
        Log.delete("outcome=deleted count=\(count) bytes=\(fetched.bytes)")
        WidgetSync.refresh()   // 消した写真をウィジェットに残さない
        Analytics.log("delete_executed", ["kind": kind, "count": count, "bytes": fetched.bytes])
        return .deleted(count: count, bytes: fetched.bytes)
    }
}
