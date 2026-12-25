//
//  ScanEngine.swift
//  Free Photo CleanUp APP
//

import Foundation
import Photos
import UIKit

struct SimilarGroup: Identifiable, Equatable {
    let id: String                 // 群組中最小的 asset id（穩定）
    let assetIDs: [String]         // 依建立時間由舊到新
    let totalBytes: Int64
    let deletableBytes: Int64      // total − 最大的成員
}

struct SizedAsset: Identifiable, Equatable {
    let id: String
    let bytes: Int64
}

/// 直近のスキャン 1 回の要約（診断画面用）
struct ScanRunSummary: Equatable {
    var duration: TimeInterval
    var processed: Int
    var photosPerSecond: Double
    var thumbnailFailures: Int
    var cancelled: Bool
}

@MainActor
final class ScanEngine: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    static let shared = ScanEngine()

    enum Phase: Equatable { case idle, scanning, finished }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var libraryCount: Int = 0
    @Published private(set) var scannedCount: Int = 0
    @Published private(set) var runTotal: Int = 0
    @Published private(set) var runProcessed: Int = 0
    @Published private(set) var newSinceLastScan: Int = 0
    @Published private(set) var similarGroups: [SimilarGroup] = []
    /// 起動後の確認が一度終わり、グループ分けの結果が確定したか
    private(set) var groupsReady = false
    @Published private(set) var blurry: [SizedAsset] = []
    @Published private(set) var screenshots: [SizedAsset] = []
    @Published private(set) var largeVideos: [SizedAsset] = []
    @Published private(set) var lastRun: ScanRunSummary?
    /// 起動後に累積したサムネイル取得失敗数
    @Published private(set) var thumbnailFailures: Int = 0

    /// 相似群組可刪容量 + 模糊照片容量（已在群組內的模糊照片不重複計算）
    var reclaimableBytes: Int64 {
        var total = similarGroups.reduce(Int64(0)) { $0 + $1.deletableBytes }
        let grouped = Set(similarGroups.flatMap { $0.assetIDs })
        for b in blurry where !grouped.contains(b.id) { total += b.bytes }
        return total
    }

    // MARK: - 常數
    nonisolated private static let similarityThreshold: Float = 0.90
    nonisolated private static let windowSize = 50
    nonisolated private static let batchSize = 100
    nonisolated private static let thumbConcurrency = 6
    nonisolated private static let embedConcurrency = 2
    /// 新規スキャンがこの数に達したら保存（または saveInterval 経過）
    nonisolated private static let saveEvery = 2_000
    nonisolated private static let saveInterval: TimeInterval = 30
    /// グルーピング結果の発行間隔（最終は必ず発行）
    nonisolated private static let publishInterval: TimeInterval = 1.5
    nonisolated private static let largeVideoThreshold: Int64 = 50 * 1_000_000

    // MARK: - 状態
    private var index = LibraryIndexData()
    private var pairKeys = Set<String>()
    private var indexLoaded = false
    private var runTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var generation = 0
    private var pendingRerun = false
    private var observerRegistered = false
    private var deletedDuringRun = Set<String>()
    private var sinceLastSave = 0
    private var lastSaveAt = Date()
    private var liveScreenshotIDs: [String]?   // 最新到最舊；nil = 尚未 fetch

    // 発行（グルーピング等はメイン外で計算）
    private var dirty: PublishFlags = []
    private var publishEpoch = 0
    private var publishInFlight = false
    private var publishTimer: Task<Void, Never>?
    private var lastPublishStart = Date.distantPast

    nonisolated private static let saveQueue = DispatchQueue(label: "ScanEngine.save", qos: .utility)

    // MARK: - Public API

    func start() {
        guard runTask == nil else { return }
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard s == .authorized || s == .limited else { return }

        if !observerRegistered {
            observerRegistered = true
            PHPhotoLibrary.shared().register(self)
        }

        generation += 1
        let gen = generation
        phase = .scanning
        runProcessed = 0
        deletedDuringRun = []
        pendingRerun = false
        Analytics.log("scan_started")

        let needsLoad = !indexLoaded
        runTask = Task.detached(priority: .utility) { [weak self] in
            await ScanEngine.run(engine: self, generation: gen, needsLoad: needsLoad)
        }
    }

    func rescanAll() {
        Log.scan("rescanAll: reset index")
        generation += 1
        publishEpoch += 1
        dirty = []
        publishTimer?.cancel()
        publishTimer = nil
        pendingRerun = false
        debounceTask?.cancel()
        let old = runTask
        old?.cancel()
        restartTask?.cancel()

        // 保存待ちの古い書き込みが新しい（空の）索引を上書き/復活させないよう、保存と同じキューで直列化する
        ScanEngine.saveQueue.async { LibraryIndexStore.reset() }
        index = LibraryIndexData()
        indexLoaded = true
        pairKeys = []
        liveScreenshotIDs = nil
        scannedCount = 0
        runTotal = 0
        runProcessed = 0
        newSinceLastScan = 0
        sinceLastSave = 0
        similarGroups = []
        groupsReady = false
        blurry = []
        screenshots = []
        largeVideos = []
        phase = .idle

        restartTask = Task { @MainActor [weak self] in
            await old?.value
            guard let self, !Task.isCancelled else { return }
            self.runTask = nil
            self.start()
        }
    }

    /// imageCount: ids のうち画像アセットの数（libraryCount は画像のみ）
    func applyDeletion(ids: Set<String>, imageCount: Int) {
        guard !ids.isEmpty else { return }
        deletedDuringRun.formUnion(ids)
        index.remove(ids: ids)
        rebuildPairKeys()
        if let live = liveScreenshotIDs { liveScreenshotIDs = live.filter { !ids.contains($0) } }
        scannedCount = index.assets.count
        libraryCount = max(0, libraryCount - imageCount)
        // 一覧は即座に整合させ、グルーピングはメイン外で再計算する
        blurry.removeAll { ids.contains($0.id) }
        screenshots.removeAll { ids.contains($0.id) }
        largeVideos.removeAll { ids.contains($0.id) }
        publishEpoch += 1
        requestPublish(.all, force: true)
        persist(reason: "deletion")
    }

    func size(of id: String) -> Int64 {
        if let s = index.assets[id]?.size, s > 0 { return s }
        return index.videoSizes[id] ?? index.screenshotSizes[id] ?? 0
    }

    func sharpness(of id: String) -> Float? {
        index.assets[id]?.sharpness
    }

    #if DEBUG
    /// 診断用: 銳利度の低い順
    func sharpnessRanking(limit: Int) -> [(id: String, variance: Float, isBlurry: Bool)] {
        var all: [(id: String, variance: Float, isBlurry: Bool)] = []
        all.reserveCapacity(index.assets.count)
        for (id, a) in index.assets {
            if let v = a.sharpness { all.append((id: id, variance: v, isBlurry: a.isBlurry)) }
        }
        all.sort { (l, r) -> Bool in
            l.variance != r.variance ? l.variance < r.variance : l.id < r.id
        }
        return Array(all.prefix(limit))
    }
    #endif

    // MARK: - 相簿變更

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Log.scan("library change notification")
        Task { @MainActor [weak self] in self?.libraryChanged() }
    }

    private func libraryChanged() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            WidgetSync.refresh()
            if self.runTask != nil {
                self.pendingRerun = true
                Log.scan("library change: scan running, rerun deferred")
            } else {
                Log.scan("library change: debounce elapsed, starting scan")
                self.start()
            }
        }
    }

    // MARK: - 主執行緒端：合併結果

    private func adoptLoadedIndex(_ loaded: LibraryIndexData, generation gen: Int) {
        guard gen == generation else { return }
        index = loaded
        indexLoaded = true
        rebuildPairKeys()
        scannedCount = index.assets.count
        publishEpoch += 1
        requestPublish(.all, force: true)
        Log.scan("index loaded assets=\(index.assets.count) pairs=\(index.pairs.count) videos=\(index.videoSizes.count)")
    }

    private func adoptFetch(generation gen: Int,
                            liveIDs: Set<String>,
                            imageCount: Int,
                            screenshotIDs: [String],
                            videoSizes: [String: Int64],
                            screenshotSizes: [String: Int64]) -> Set<String>? {
        guard gen == generation else { return nil }
        index.prune(keeping: liveIDs)
        for (k, v) in videoSizes where liveIDs.contains(k) { index.videoSizes[k] = v }
        for (k, v) in screenshotSizes where liveIDs.contains(k) { index.screenshotSizes[k] = v }
        rebuildPairKeys()
        libraryCount = imageCount
        liveScreenshotIDs = screenshotIDs.filter { !deletedDuringRun.contains($0) }
        scannedCount = index.assets.count
        publishEpoch += 1
        requestPublish(.all, force: true)
        return Set(index.assets.keys)
    }

    private func beginRun(generation gen: Int, unscanned: Int, ranges: Int, library: Int, incremental: Bool) {
        guard gen == generation else { return }
        runTotal = unscanned
        runProcessed = 0
        newSinceLastScan = index.lastScanCompletedAt != nil ? unscanned : 0
        Log.scan("run start library=\(library) unscanned=\(unscanned) ranges=\(ranges) mode=\(incremental ? "incremental" : "full")")
    }

    private func merge(generation gen: Int,
                       assets: [String: IndexedAsset],
                       pairs: [(String, String)],
                       processed: Int,
                       thumbnailFailures failed: Int) {
        guard gen == generation else { return }
        var flags: PublishFlags = []
        for (id, a) in assets where !deletedDuringRun.contains(id) {
            index.assets[id] = a
            if a.isBlurry { flags.insert(.blurry) }
            if a.isScreenshot { flags.insert(.screenshots) }
        }
        for (a, b) in pairs where !deletedDuringRun.contains(a) && !deletedDuringRun.contains(b) {
            let key = ScanEngine.pairKey(a, b)
            if pairKeys.insert(key).inserted {
                index.pairs.append([a, b])
                flags.insert(.groups)
            }
        }
        runProcessed += processed
        thumbnailFailures += failed
        scannedCount = index.assets.count
        requestPublish(flags)
        sinceLastSave += processed
        if sinceLastSave >= ScanEngine.saveEvery || Date().timeIntervalSince(lastSaveAt) >= ScanEngine.saveInterval {
            persist(reason: "periodic")
        }
    }

    private func finishRun(generation gen: Int, cancelled: Bool, summary: ScanRunSummary) {
        guard gen == generation else { return }
        runTask = nil
        lastRun = summary
        if cancelled {
            Log.scan("run cancelled after \(String(format: "%.1f", summary.duration))s processed=\(summary.processed)")
            return
        }
        index.lastScanCompletedAt = Date()
        persist(reason: "run end")
        phase = .finished
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.publishFinal()
            self.groupsReady = true
            let blurryCount = self.index.assets.values.filter { $0.isBlurry && !$0.isScreenshot }.count
            Log.scan("run end duration=\(String(format: "%.1f", summary.duration))s processed=\(summary.processed) rate=\(String(format: "%.1f", summary.photosPerSecond))/s groups=\(self.similarGroups.count) blurry=\(blurryCount) thumbFailures=\(summary.thumbnailFailures)")
            Analytics.log("scan_finished", ["scanned": self.scannedCount, "processed": summary.processed])
            if self.pendingRerun {
                self.pendingRerun = false
                Log.scan("pending rerun: starting scan")
                self.start()
            }
        }
    }

    private func persist(reason: String) {
        sinceLastSave = 0
        lastSaveAt = Date()
        let snapshot = index
        ScanEngine.saveQueue.async {
            let t0 = CFAbsoluteTimeGetCurrent()
            let bytes = LibraryIndexStore.save(snapshot)
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
            Log.scan("persist (\(reason)) \(String(format: "%.0f", ms))ms size=\(ByteFormat.string(Int64(bytes))) assets=\(snapshot.assets.count)")
        }
    }

    nonisolated private static func pairKey(_ a: String, _ b: String) -> String {
        a < b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    private func rebuildPairKeys() {
        pairKeys = Set(index.pairs.compactMap { $0.count == 2 ? ScanEngine.pairKey($0[0], $0[1]) : nil })
    }

    // MARK: - 発行（メイン外で計算し、最大でも約 1.5 秒に 1 回反映）

    private struct PublishFlags: OptionSet, Sendable {
        let rawValue: Int
        static let groups = PublishFlags(rawValue: 1)
        static let blurry = PublishFlags(rawValue: 2)
        static let screenshots = PublishFlags(rawValue: 4)
        static let videos = PublishFlags(rawValue: 8)
        static let all: PublishFlags = [.groups, .blurry, .screenshots, .videos]
    }

    private struct PublishSnapshot: Sendable {
        let index: LibraryIndexData
        let liveScreenshotIDs: [String]?
    }

    private struct PublishResult: Sendable {
        var groups: [SimilarGroup]?
        var blurry: [SizedAsset]?
        var screenshots: [SizedAsset]?
        var videos: [SizedAsset]?
        var groupMs: Double = 0
    }

    /// 起動直後に遊び始めても似た写真を出せるよう、見つかるか確認が終わるまで待つ（上限つき）
    func waitForGroups(timeout: TimeInterval = 15) async {
        let limit = Date().addingTimeInterval(timeout)
        while similarGroups.isEmpty, !groupsReady, Date() < limit, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func requestPublish(_ flags: PublishFlags, force: Bool = false) {
        dirty.formUnion(flags)
        if force {
            publishTimer?.cancel()
            publishTimer = nil
            Task { @MainActor [weak self] in await self?.runPublish() }
            return
        }
        guard !dirty.isEmpty, publishTimer == nil, !publishInFlight else { return }
        let wait = Self.publishInterval - Date().timeIntervalSince(lastPublishStart)
        publishTimer = Task { @MainActor [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard let self, !Task.isCancelled else { return }
            self.publishTimer = nil
            await self.runPublish()
        }
    }

    /// 発行中は多重実行しない。計算中に索引が非加算的に変わった（削除・prune・リセット）場合は破棄して再計算
    private func runPublish() async {
        guard !publishInFlight else { return }
        publishInFlight = true
        while !dirty.isEmpty {
            let flags = dirty
            dirty = []
            let epoch = publishEpoch
            lastPublishStart = Date()
            let snap = PublishSnapshot(index: index, liveScreenshotIDs: liveScreenshotIDs)
            // 最初の表示は待たせない（起動直後は広告などと重なり、低い優先度だと数秒遅れる）
            let result = await Task.detached(priority: similarGroups.isEmpty ? .userInitiated : .utility) { ScanEngine.compute(snap, flags: flags) }.value
            if epoch != publishEpoch {
                dirty.formUnion(flags)
                continue
            }
            if let g = result.groups {
                similarGroups = g
                Log.scan("regroup \(String(format: "%.0f", result.groupMs))ms groups=\(g.count) pairs=\(snap.index.pairs.count)")
            }
            if let b = result.blurry { blurry = b }
            if let s = result.screenshots { screenshots = s }
            if let v = result.videos { largeVideos = v }
            break
        }
        publishInFlight = false
        // 計算中に溜まった変更は、間隔制限つきで次回に発行する
        if !dirty.isEmpty { requestPublish([]) }
    }

    /// 最終発行: 保留中の変更をすべて反映してから戻る
    private func publishFinal() async {
        publishTimer?.cancel()
        publishTimer = nil
        dirty = .all
        while true {
            if publishInFlight {
                try? await Task.sleep(nanoseconds: 50_000_000)
                dirty = .all
                continue
            }
            await runPublish()
            if dirty.isEmpty { break }
        }
    }

    nonisolated private static func compute(_ snap: PublishSnapshot, flags: PublishFlags) -> PublishResult {
        var r = PublishResult()
        let index = snap.index
        if flags.contains(.groups) {
            let t0 = CFAbsoluteTimeGetCurrent()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "slowGroups") { Thread.sleep(forTimeInterval: 6) }
            #endif
            r.groups = buildGroups(index)
            r.groupMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        }
        if flags.contains(.blurry) {
            r.blurry = index.assets
                .filter { $0.value.isBlurry && !$0.value.isScreenshot }
                .sorted { newerFirst(($0.key, $0.value.created), ($1.key, $1.value.created)) }
                .map { SizedAsset(id: $0.key, bytes: $0.value.size) }
        }
        if flags.contains(.screenshots) {
            func shotSize(_ id: String) -> Int64 {
                if let s = index.assets[id]?.size, s > 0 { return s }
                return index.screenshotSizes[id] ?? 0
            }
            if let live = snap.liveScreenshotIDs {
                r.screenshots = live.map { SizedAsset(id: $0, bytes: shotSize($0)) }
            } else {
                r.screenshots = index.assets
                    .filter { $0.value.isScreenshot }
                    .sorted { newerFirst(($0.key, $0.value.created), ($1.key, $1.value.created)) }
                    .map { SizedAsset(id: $0.key, bytes: shotSize($0.key)) }
            }
        }
        if flags.contains(.videos) {
            r.videos = index.videoSizes
                .filter { $0.value >= largeVideoThreshold }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .map { SizedAsset(id: $0.key, bytes: $0.value) }
        }
        return r
    }

    nonisolated private static func newerFirst(_ a: (String, Date?), _ b: (String, Date?)) -> Bool {
        let da = a.1 ?? .distantPast, db = b.1 ?? .distantPast
        return da != db ? da > db : a.0 < b.0
    }

    nonisolated private static func buildGroups(_ index: LibraryIndexData) -> [SimilarGroup] {
        let pairs = index.pairs.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
        let comps = groupsFromPairs(pairs)
        var built: [(group: SimilarGroup, newest: Date)] = []
        built.reserveCapacity(comps.count)
        for comp in comps {
            let members = comp.filter { index.assets[$0] != nil }
            guard members.count >= 2 else { continue }
            let ordered = members.sorted {
                let da = index.assets[$0]?.created ?? .distantPast
                let db = index.assets[$1]?.created ?? .distantPast
                return da != db ? da < db : $0 < $1
            }
            let sizes = members.map { index.assets[$0]?.size ?? 0 }
            let total = sizes.reduce(0, +)
            let g = SimilarGroup(id: members.min() ?? comp[0],
                                 assetIDs: ordered,
                                 totalBytes: total,
                                 deletableBytes: total - (sizes.max() ?? 0))
            let newest = ordered.last.flatMap { index.assets[$0]?.created } ?? .distantPast
            built.append((g, newest))
        }
        return built
            .sorted { $0.newest != $1.newest ? $0.newest > $1.newest : $0.group.id < $1.group.id }
            .map { $0.group }
    }

    // MARK: - 背景掃描

    private struct EmbedItem: @unchecked Sendable {
        let asset: PHAsset
        let image: UIImage?
        let needsIndex: Bool
    }

    private struct EmbedOut: Sendable {
        var vector: [Float] = []
        var sharpness: Float?
        var isBlurry = false
        var scaleRatio: Float = 0
        var size: Int64 = 0
        var embedNs: UInt64 = 0
        var blurNs: UInt64 = 0
    }

    private struct BatchOutcome {
        var assets: [String: IndexedAsset] = [:]
        var pairs: [(String, String)] = []
        var thumbMs = 0.0
        var minThumbSide = 0
        var embedMsSum = 0.0
        var blurMsSum = 0.0
        var thumbFailures = 0
        var embedFailures = 0
    }

    private struct FetchBox: @unchecked Sendable { let result: PHFetchResult<PHAsset> }

    nonisolated private static func run(engine: ScanEngine?, generation gen: Int, needsLoad: Bool) async {
        guard let engine else { return }
        let runStart = Date()
        var thumbFailures = 0
        var processed = 0
        func summary(_ cancelled: Bool) -> ScanRunSummary {
            let d = Date().timeIntervalSince(runStart)
            return ScanRunSummary(duration: d, processed: processed,
                                  photosPerSecond: d > 0 ? Double(processed) / d : 0,
                                  thumbnailFailures: thumbFailures, cancelled: cancelled)
        }

        // 0) 載入快取索引
        if needsLoad {
            let loaded = LibraryIndexStore.load()
            await engine.adoptLoadedIndex(loaded, generation: gen)
        }
        if Task.isCancelled { await engine.finishRun(generation: gen, cancelled: true, summary: summary(true)); return }

        // 1) 取得所有圖片 id（舊到新）
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let fetch = PHAsset.fetchAssets(with: .image, options: opts)
        let box = FetchBox(result: fetch)
        var ids: [String] = []
        ids.reserveCapacity(fetch.count)
        fetch.enumerateObjects { a, _, _ in ids.append(a.localIdentifier) }

        // 2) 既知のサイズ（動画・スクリーンショット）
        let known = await MainActor.run { (video: engine.index.videoSizes, shot: engine.index.screenshotSizes) }

        // 螢幕截圖（サイズは軽い前処理でここで計算し、索引にキャッシュ）
        let shotOpts = PHFetchOptions()
        shotOpts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        shotOpts.predicate = NSPredicate(format: "mediaSubtypes & %d != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        var shotIDs: [String] = []
        var shotSizes: [String: Int64] = [:]
        PHAsset.fetchAssets(with: .image, options: shotOpts).enumerateObjects { a, _, stop in
            if Task.isCancelled { stop.pointee = true; return }
            shotIDs.append(a.localIdentifier)
            if known.shot[a.localIdentifier] == nil { shotSizes[a.localIdentifier] = AssetSize.bytes(of: a) }
        }

        // 影片大小（先算，成本低；快取在 videoSizes）
        var videoIDs = Set<String>()
        var videoSizes: [String: Int64] = [:]
        PHAsset.fetchAssets(with: .video, options: nil).enumerateObjects { a, _, stop in
            if Task.isCancelled { stop.pointee = true; return }
            videoIDs.insert(a.localIdentifier)
            if known.video[a.localIdentifier] == nil {
                videoSizes[a.localIdentifier] = AssetSize.bytes(of: a)
            }
        }
        if Task.isCancelled { await engine.finishRun(generation: gen, cancelled: true, summary: summary(true)); return }

        let liveIDs = Set(ids).union(videoIDs)
        let scannedIDs: Set<String>? = await engine.adoptFetch(
            generation: gen, liveIDs: liveIDs, imageCount: ids.count,
            screenshotIDs: shotIDs, videoSizes: videoSizes, screenshotSizes: shotSizes)
        guard let scannedIDs else { Log.scan("run superseded (generation changed)"); return }

        // 3) 未掃描位置 → 工作區間
        var unscannedPositions: [Int] = []
        var unscannedSet = Set<String>()
        for (i, id) in ids.enumerated() where !scannedIDs.contains(id) {
            unscannedPositions.append(i)
            unscannedSet.insert(id)
        }
        let ranges = mergedWorkRanges(unscannedPositions: unscannedPositions, count: ids.count, window: windowSize)
        await engine.beginRun(generation: gen, unscanned: unscannedPositions.count, ranges: ranges.count,
                              library: ids.count, incremental: !scannedIDs.isEmpty)

        // 4) 依序處理各區間
        let loopStart = CFAbsoluteTimeGetCurrent()
        for range in ranges {
            if Task.isCancelled { break }
            var window: [(id: String, vec: [Float])] = []
            var batchStart = range.lowerBound
            while batchStart <= range.upperBound {
                if Task.isCancelled { break }
                let batchEnd = min(batchStart + batchSize - 1, range.upperBound)
                let positions = Array(batchStart...batchEnd)
                batchStart = batchEnd + 1

                let outcome = await processBatch(fetch: box, ids: ids, positions: positions,
                                                 unscanned: unscannedSet, window: &window)
                processed += outcome.assets.count
                thumbFailures += outcome.thumbFailures
                let elapsed = CFAbsoluteTimeGetCurrent() - loopStart
                Log.scan("batch size=\(positions.count) new=\(outcome.assets.count) thumb=\(Int(outcome.thumbMs))ms minSide=\(outcome.minThumbSide)px embed(sum)=\(Int(outcome.embedMsSum))ms blur(sum)=\(Int(outcome.blurMsSum))ms newPairs=\(outcome.pairs.count) fail(thumb=\(outcome.thumbFailures) embed=\(outcome.embedFailures)) mem=\(Int(Log.memoryFootprintMB()))MB rate=\(String(format: "%.1f", elapsed > 0 ? Double(processed) / elapsed : 0))/s")
                await engine.merge(generation: gen, assets: outcome.assets, pairs: outcome.pairs,
                                   processed: outcome.assets.count, thumbnailFailures: outcome.thumbFailures)
            }
            window.removeAll()
        }

        let cancelled = Task.isCancelled
        await engine.finishRun(generation: gen, cancelled: cancelled, summary: summary(cancelled))
    }

    nonisolated private static func processBatch(
        fetch: FetchBox,
        ids: [String],
        positions: [Int],
        unscanned: Set<String>,
        window: inout [(id: String, vec: [Float])]
    ) async -> BatchOutcome {
        var outcome = BatchOutcome()
        let assets: [PHAsset] = positions.map { fetch.result.object(at: $0) }
        let t0 = CFAbsoluteTimeGetCurrent()
        let thumbs = await loadThumbnails(assets)
        outcome.thumbMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        outcome.thumbFailures = thumbs.filter { $0 == nil }.count
        outcome.minThumbSide = thumbs.compactMap { $0?.cgImage }.map { min($0.width, $0.height) }.min() ?? 0

        let items = zip(assets, thumbs).map { EmbedItem(asset: $0, image: $1, needsIndex: unscanned.contains($0.localIdentifier)) }
        let outs: [EmbedOut] = await boundedMap(items, limit: embedConcurrency) { item in
            var out = EmbedOut()
            if let img = item.image {
                let e0 = DispatchTime.now().uptimeNanoseconds
                if let v = await extractEmbedding(from: img) {
                    out.vector = normalizedVector(v)
                }
                out.embedNs = DispatchTime.now().uptimeNanoseconds - e0
            }
            if item.needsIndex {
                out.size = AssetSize.bytes(of: item.asset)
                if let cg = item.image?.cgImage {
                    let b0 = DispatchTime.now().uptimeNanoseconds
                    autoreleasepool {
                        if let m = BlurDetector.measure(cg) {
                            out.sharpness = m.variance
                            out.scaleRatio = m.scaleRatio
                            out.isBlurry = BlurDetector.isBlurry(m)
                        }
                    }
                    out.blurNs = DispatchTime.now().uptimeNanoseconds - b0
                }
            }
            return out
        }
        outcome.embedMsSum = Double(outs.reduce(UInt64(0)) { $0 + $1.embedNs }) / 1_000_000
        outcome.blurMsSum = Double(outs.reduce(UInt64(0)) { $0 + $1.blurNs }) / 1_000_000
        outcome.embedFailures = zip(thumbs, outs).filter { $0 != nil && $1.vector.isEmpty }.count

        var seen = Set<String>()
        for (asset, out) in zip(assets, outs) {
            let id = asset.localIdentifier
            let isNew = unscanned.contains(id)
            if !out.vector.isEmpty {
                for w in window {
                    guard isNew || unscanned.contains(w.id) else { continue }
                    let sim = dotProduct(out.vector, w.vec)
                    if sim >= similarityThreshold {
                        if seen.insert(pairKey(id, w.id)).inserted {
                            outcome.pairs.append((w.id, id))
                            Log.scan("pair \(Log.short(w.id)) \(Log.short(id)) sim=\(String(format: "%.3f", sim))", debug: true)
                        }
                    }
                }
                window.append((id, out.vector))
                if window.count > windowSize { window.removeFirst(window.count - windowSize) }
            }
            if isNew {
                let isShot = asset.mediaSubtypes.contains(.photoScreenshot)
                outcome.assets[id] = IndexedAsset(size: out.size,
                                                  sharpness: out.sharpness,
                                                  isBlurry: isShot ? false : out.isBlurry,
                                                  isScreenshot: isShot,
                                                  created: asset.creationDate)
                if Log.verbose, let v = out.sharpness {
                    Log.scan("blur \(Log.short(id)) var=\(String(format: "%.1f", v)) ratio=\(String(format: "%.2f", out.scaleRatio)) blurry=\(out.isBlurry)\(isShot ? " (screenshot)" : "")", debug: true)
                }
            }
        }
        return outcome
    }

    /// 224×224 縮圖：同步請求在背景 GCD thread，最多 6 並行，不走網路
    nonisolated private static func loadThumbnails(_ assets: [PHAsset]) async -> [UIImage?] {
        await boundedMap(assets, limit: thumbConcurrency) { asset in
            await withCheckedContinuation { (cont: CheckedContinuation<UIImage?, Never>) in
                DispatchQueue.global(qos: .utility).async {
                    autoreleasepool {
                        // fastFormat が失敗する環境（シミュレータ等）では highQualityFormat で再試行
                        var result: UIImage?
                        // また fastFormat が小さすぎる画像を返したときも再試行する（ぼやけ判定は 200px 以上が前提）
                        func tooSmall(_ img: UIImage?) -> Bool {
                            guard let cg = img?.cgImage else { return true }
                            return min(cg.width, cg.height) < BlurDetector.Thresholds.minInputSide
                        }
                        for mode in [PHImageRequestOptionsDeliveryMode.fastFormat, .highQualityFormat] where tooSmall(result) {
                            let o = PHImageRequestOptions()
                            o.isSynchronous = true
                            o.deliveryMode = mode
                            o.resizeMode = .fast
                            o.isNetworkAccessAllowed = false
                            PHImageManager.default().requestImage(
                                for: asset, targetSize: CGSize(width: 224, height: 224),
                                contentMode: .aspectFill, options: o) { img, _ in if let img { result = img } }
                        }
                        cont.resume(returning: result)
                    }
                }
            }
        }
    }

    /// 有並行上限的 map；結果依輸入順序回傳，由父任務單一收集（無共享可變狀態）
    nonisolated private static func boundedMap<T: Sendable, R: Sendable>(
        _ items: [T], limit: Int, _ work: @escaping @Sendable (T) async -> R
    ) async -> [R] {
        var results = [R?](repeating: nil, count: items.count)
        await withTaskGroup(of: (Int, R).self) { group in
            var next = 0
            func addNext() {
                guard next < items.count else { return }
                let i = next, item = items[i]
                next += 1
                group.addTask { (i, await work(item)) }
            }
            for _ in 0..<min(limit, items.count) { addNext() }
            while let (i, r) = await group.next() {
                results[i] = r
                addNext()
            }
        }
        return results.map { $0! }
    }
}
