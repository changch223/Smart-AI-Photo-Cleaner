//
//  LibraryIndex.swift
//  Free Photo CleanUp APP
//

import Foundation

struct IndexedAsset: Codable, Equatable {
    var size: Int64
    var sharpness: Float?
    var isBlurry: Bool
    var isScreenshot: Bool
    var created: Date?
}

struct LibraryIndexData: Codable {
    /// 解析ロジック（ぼやけ判定 / 銳利度）の版。保存済みの値の意味が変わったら上げる。
    /// 1 = 旧 BlurDetector（外周リングしか測れていなかった）、2 = 修正版（スケール比判定）
    static let currentAnalysisVersion = 2

    var version = 3
    var analysisVersion = LibraryIndexData.currentAnalysisVersion
    var assets: [String: IndexedAsset] = [:]
    var pairs: [[String]] = []          // 每個元素剛好 2 個 id
    var videoSizes: [String: Int64] = [:]
    var screenshotSizes: [String: Int64] = [:]
    var lastScanCompletedAt: Date?

    init() {}

    // analysisVersion / screenshotSizes を持たない旧ファイルも読めるようにする（欠落 = 版 1）
    private enum CodingKeys: String, CodingKey {
        case version, analysisVersion, assets, pairs, videoSizes, screenshotSizes, lastScanCompletedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 3
        analysisVersion = try c.decodeIfPresent(Int.self, forKey: .analysisVersion) ?? 1
        assets = try c.decodeIfPresent([String: IndexedAsset].self, forKey: .assets) ?? [:]
        pairs = try c.decodeIfPresent([[String]].self, forKey: .pairs) ?? []
        videoSizes = try c.decodeIfPresent([String: Int64].self, forKey: .videoSizes) ?? [:]
        screenshotSizes = try c.decodeIfPresent([String: Int64].self, forKey: .screenshotSizes) ?? [:]
        lastScanCompletedAt = try c.decodeIfPresent(Date.self, forKey: .lastScanCompletedAt)
    }

    /// 旧版の解析値は意味が変わっているので捨てて再解析させる。
    /// assets に依存する pairs / lastScanCompletedAt も捨てる（動画サイズ等は解析に依存しないので残す）。
    /// 変更したら true
    @discardableResult
    mutating func migrateIfNeeded() -> Bool {
        guard analysisVersion < Self.currentAnalysisVersion else { return false }
        assets = [:]
        pairs = []
        screenshotSizes = [:]
        lastScanCompletedAt = nil
        analysisVersion = Self.currentAnalysisVersion
        return true
    }

    /// 移除不在 liveIDs 的資產，以及任一端點不存在的 pair
    mutating func prune(keeping liveIDs: Set<String>) {
        assets = assets.filter { liveIDs.contains($0.key) }
        videoSizes = videoSizes.filter { liveIDs.contains($0.key) }
        screenshotSizes = screenshotSizes.filter { liveIDs.contains($0.key) }
        pairs = pairs.filter { $0.count == 2 && liveIDs.contains($0[0]) && liveIDs.contains($0[1]) }
    }

    mutating func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            assets[id] = nil
            videoSizes[id] = nil
            screenshotSizes[id] = nil
        }
        pairs = pairs.filter { $0.count == 2 && !ids.contains($0[0]) && !ids.contains($0[1]) }
    }
}

enum LibraryIndexStore {
    private static var url: URL {
        DiskPaths.appSupportURL().appendingPathComponent("library_index_v3.json")
    }

    static func load() -> LibraryIndexData {
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(LibraryIndexData.self, from: data),
              decoded.version == 3 else { return LibraryIndexData() }
        if decoded.migrateIfNeeded() { Log.scan("index migrated to analysisVersion \(decoded.analysisVersion): assets re-analysed") }
        return decoded
    }

    /// 保存して、書き込んだバイト数を返す（失敗は 0）
    @discardableResult
    static func save(_ data: LibraryIndexData) -> Int {
        guard let encoded = try? JSONEncoder().encode(data) else { return 0 }
        do { try encoded.write(to: url, options: .atomic) } catch { return 0 }
        return encoded.count
    }

    /// 現在のインデックスファイルのサイズ（無ければ 0）
    static func fileSize() -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func reset() {
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        removeLegacyFiles()
    }

    /// 舊版（v2）掃描結果檔。僅在升級後首次啟動清除一次，不動 v3 索引。
    static func removeLegacyFilesOnce() {
        // legacyRemoved2: imgcache_* の削除を追加した版（旧フラグだけ立っている端末でも 1 回実行する）
        let flag = "LibraryIndexStore.legacyRemoved2"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        UserDefaults.standard.set(true, forKey: flag)
        // 大きいキャッシュの削除でメインスレッドを止めない
        DispatchQueue.global(qos: .utility).async { removeLegacyFiles() }
    }

    static func removeLegacyFiles() {
        let fm = FileManager.default
        let support = DiskPaths.appSupportURL()
        try? fm.removeItem(at: support.appendingPathComponent("scan_summary_v2.json"))
        if let files = try? fm.contentsOfDirectory(at: support, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent.hasPrefix("scan_detail_") && f.lastPathComponent.hasSuffix("_v2.json") {
                try? fm.removeItem(at: f)
            }
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? fm.removeItem(at: docs.appendingPathComponent("scan_results_v2.json"))
            // 旧ビルドのサムネイルキャッシュ（imgcache_*）
            if let files = try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil) {
                for f in files where f.lastPathComponent.hasPrefix("imgcache_") {
                    try? fm.removeItem(at: f)
                }
            }
        }
        UserDefaults.standard.removeObject(forKey: "ScanResults")
    }
}
