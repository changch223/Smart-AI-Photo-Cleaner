//
//  Support.swift
//  Free Photo CleanUp APP
//
//  UI 共通：ローカライズ、触覚、ルーティング、種別メタデータ、レビュー依頼
//

import SwiftUI
import UIKit
import Photos
import StoreKit

// MARK: - Localization

/// フォーマット文字列を Localizable.strings から引く（断片の連結はしない）
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}

// MARK: - Haptics

@MainActor
enum Haptics {
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func impact() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Routing

enum CleanupKind: String, Hashable, CaseIterable {
    case similar, blurry, screenshots, videos
}

enum Route: Hashable {
    case pack
    case album
    case final(month: String)
    case calendar
    case themes
    case taste
    case similar
    case grid(CleanupKind)
    case completion(count: Int, bytes: Int64, kind: CleanupKind)
    case settings
    case privacy
    #if DEBUG
    case diagnostics
    #endif

    var isGame: Bool {
        switch self {
        case .pack, .final: return true
        default: return false
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var path: [Route] = [] {
        didSet { if !path.contains(where: \.isGame) { isGameInProgress = false } }
    }
    /// 遊んでいる途中か。途中なら、ウィジェットや通知のリンクで画面を移さない
    var isGameInProgress = false

    func push(_ route: Route) { path.append(route) }
    func popToRoot() { path = [] }
    func replace(with route: Route) { path = [route] }
}

/// ウィジェットと通知から開く画面。写真の許可がまだなら、許可されるまで待つ
@MainActor
final class DeepLink: ObservableObject {
    static let shared = DeepLink()
    @Published var pending: Route?

    func open(url: URL) {
        guard url.scheme == WidgetFiles.packURL.scheme else { return }
        switch url.host {
        case WidgetFiles.packURL.host: open(.pack)
        case WidgetFiles.albumURL.host: open(.album)
        default: break
        }
    }

    func open(_ route: Route) {
        AppOpenAdManager.skipNext = UIApplication.shared.applicationState != .active
        pending = route
    }

    /// 途中のパック、決勝戦、整理の確認があれば、そのまま続けてもらう
    static func canLeave(_ path: [Route], gameInProgress: Bool) -> Bool {
        if case .completion = path.last { return true }
        guard !gameInProgress else { return false }
        return !path.contains {
            switch $0 {
            case .similar, .grid: return true
            default: return false
            }
        }
    }
}

// MARK: - 種別メタデータ

enum CardTint {
    case brand, caution, neutral

    var foreground: Color {
        switch self {
        case .brand: return .brand
        case .caution: return .caution
        case .neutral: return .secondary
        }
    }

    var background: Color {
        switch self {
        case .brand: return .brandSoft
        case .caution: return .cautionSoft
        case .neutral: return .surfaceAlt
        }
    }
}

extension CleanupKind {
    var title: String {
        switch self {
        case .similar: return L("kind_similar")
        case .blurry: return L("kind_blurry")
        case .screenshots: return L("kind_screenshots")
        case .videos: return L("kind_videos")
        }
    }

    var icon: String {
        switch self {
        case .similar: return "square.on.square"
        case .blurry: return "camera.metering.unknown"
        case .screenshots: return "iphone"
        case .videos: return "video"
        }
    }

    var tint: CardTint {
        switch self {
        case .similar: return .brand
        case .blurry: return .caution
        case .screenshots, .videos: return .neutral
        }
    }

    var route: Route {
        self == .similar ? .similar : .grid(self)
    }
}

extension ScanEngine {
    /// similar は count = グループ数、bytes = Σ deletableBytes
    func summary(for kind: CleanupKind) -> (count: Int, bytes: Int64) {
        switch kind {
        case .similar:
            return (similarGroups.count, similarGroups.reduce(Int64(0)) { $0 + $1.deletableBytes })
        case .blurry:
            return (blurry.count, blurry.reduce(Int64(0)) { $0 + $1.bytes })
        case .screenshots:
            return (screenshots.count, screenshots.reduce(Int64(0)) { $0 + $1.bytes })
        case .videos:
            return (largeVideos.count, largeVideos.reduce(Int64(0)) { $0 + $1.bytes })
        }
    }

    func items(for kind: CleanupKind) -> [SizedAsset] {
        switch kind {
        case .similar: return []
        case .blurry: return blurry
        case .screenshots: return screenshots
        case .videos: return largeVideos
        }
    }

    func subtitle(for kind: CleanupKind) -> String {
        let s = summary(for: kind)
        guard s.count > 0 else {
            return phase == .scanning ? L("home_scanning_short") : L("home_none_found")
        }
        let bytes = ByteFormat.string(s.bytes)
        switch kind {
        case .similar: return L("home_sub_groups", s.count, bytes)
        case .blurry, .screenshots: return L("home_sub_photos", s.count, bytes)
        case .videos: return L("home_sub_videos", s.count, bytes)
        }
    }
}

// MARK: - アセットのメタ情報（作成日・動画の長さ）

/// Photos への問い合わせはメインスレッド外（Task.detached）で行い、結果は NSCache に入れる。
/// 未取得の間は空の Info を返し、取得できたら `version` を更新して再描画させる。
@MainActor
final class AssetMeta: ObservableObject {
    static let shared = AssetMeta()

    struct Info {
        var date: Date?
        var duration: TimeInterval
    }

    private final class Box { let info: Info; init(_ i: Info) { info = i } }

    private let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 2_000
        return c
    }()
    private var inFlight = Set<String>()
    private var bumpScheduled = false

    /// キャッシュが埋まるたびに増える（これを参照する View は再描画される）
    @Published private(set) var version = 0

    /// キャッシュ済みなら Info、無ければ nil
    func cached(_ id: String) -> Info? { cache.object(forKey: id as NSString)?.info }

    /// 取得（キャッシュ優先、無ければ背景で fetch）
    func info(_ id: String) async -> Info {
        if let hit = cached(id) { return hit }
        let info = await Task.detached(priority: .userInitiated) { () -> Info in
            let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
            return Info(date: a?.creationDate, duration: a?.duration ?? 0)
        }.value
        cache.setObject(Box(info), forKey: id as NSString)
        return info
    }

    /// 同期的に参照できる形（ラベル用）。未取得なら背景で取得を開始し、空を返す
    func infoNow(_ id: String) -> Info {
        if let hit = cached(id) { return hit }
        if inFlight.insert(id).inserted {
            Task { [weak self] in
                guard let self else { return }
                _ = await self.info(id)
                self.inFlight.remove(id)
                self.scheduleBump()
            }
        }
        return Info(date: nil, duration: 0)
    }

    /// 取得完了ごとの再描画を 0.3 秒単位にまとめる
    private func scheduleBump() {
        guard !bumpScheduled else { return }
        bumpScheduled = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.bumpScheduled = false
            self?.version += 1
        }
    }

    static func dateString(_ id: String) -> String {
        guard let d = shared.infoNow(id).date else { return "" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    static func durationString(_ id: String) -> String {
        let total = Int(shared.infoNow(id).duration.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: - レビュー依頼

enum ReviewPrompt {
    private static let lastPromptKey = "LastReviewPromptDateKey"

    static func canAskAgain(minDays: Int = 180) -> Bool {
        guard let last = UserDefaults.standard.object(forKey: lastPromptKey) as? Date else { return true }
        let days = Calendar.current.dateComponents([.day], from: last, to: Date()).day ?? 0
        return days >= minDays
    }

    #if DEBUG
    /// 診断用: 依頼の記録を消す
    static func resetRecord() {
        UserDefaults.standard.removeObject(forKey: lastPromptKey)
        Log.ui("review prompt record reset")
    }
    #endif

    /// 記録は要求時点で行う（システムが表示しなくても頻繁な要求を避ける）
    @MainActor
    static func requestIfAppropriate() {
        guard canAskAgain(minDays: 180), !Log.storeShots else { return }
        if let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
            UserDefaults.standard.set(Date(), forKey: lastPromptKey)
        }
    }
}
