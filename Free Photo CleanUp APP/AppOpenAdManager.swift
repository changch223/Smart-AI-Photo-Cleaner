//
//  AppOpenAdManager.swift
//  Free Photo CleanUp APP
//
//  Created by chang chiawei on 2025-08-10.
//

import GoogleMobileAds
import SwiftUI

class AppOpenAdManager: NSObject, ObservableObject, FullScreenContentDelegate {
    static let shared = AppOpenAdManager()

    private var appOpenAd: AppOpenAd? // 廣告實體
    private var loadedAt: Date?      // 読み込み完了時刻（4 時間を超えたら古いので使わない）
    private var isLoadingAd = false  // 是否正在載入中
    /// 待ち受け画面を出しているか。ほかの広告（バナー）に重ねないよう、その間はバナーも外す
    @Published private(set) var isCovering = false
    private var isAdBeingShown = false // 廣告是否正在顯示中

    #if DEBUG
    /// テスト用（Google 公式のアプリ起動広告テスト ID）
    private let adUnitID = "ca-app-pub-3940256099942544/5575463023"
    #else
    /// AdMob の「App open」ユニット（2026-12-26 作成）
    private let adUnitID = "ca-app-pub-9275380963550837/2896514545"
    #endif

    /// 読み込むだけ。ここから自動表示はしない（表示は handleDidBecomeActive のみ）
    func loadAd() {
        guard !isLoadingAd else { return }
        isLoadingAd = true
        Log.ads("app-open load started")

        AppOpenAd.load(
            with: adUnitID,
            request: Request(),
            completionHandler: { [weak self] (ad: AppOpenAd?, error: Error?) in
                self?.isLoadingAd = false
                if let error = error {
                    Log.ads("app-open load failed: \(error.localizedDescription)")
                    return
                }
                self?.appOpenAd = ad
                self?.loadedAt = Date()
                self?.appOpenAd?.fullScreenContentDelegate = self // ★ 這裡就設好，不要在 show 的時候設
                Log.ads("app-open loaded (not presented; waits for next foreground)")
            }
        )
    }

    /// 非去廣告で、読み込み済み/読み込み中でなければ読み込む
    @MainActor
    func preloadIfEligible() {
        guard !PurchaseManager.shared.isAdFree else { return }
        if appOpenAd != nil, let loadedAt, Date().timeIntervalSince(loadedAt) < Self.maxAdAge { return }
        if appOpenAd != nil {
            Log.ads("app-open stale (>4h), discarding and reloading")
            appOpenAd = nil
            self.loadedAt = nil
        }
        loadAd()
    }

    @MainActor
    private func present(_ ad: AppOpenAd) {
        guard let vc = UIApplication.shared.topMostVisibleViewController() else {
            Log.ads("app-open skipped: no presentable view controller")
            return
        }
        Log.ads("app-open shown")
        isAdBeingShown = true
        appOpenAd = nil // ★ 顯示完就清掉，避免重複使用
        loadedAt = nil
        ad.present(from: vc)
    }
}

// MARK: - GADFullScreenContentDelegate
extension AppOpenAdManager {
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        isAdBeingShown = false
        isCovering = false
        Log.ads("app-open dismissed")
        Task { @MainActor in preloadIfEligible() }
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        isAdBeingShown = false
        isCovering = false
        Log.ads("app-open failed to present: \(error.localizedDescription)")
    }
}

// MARK: - 前景回歸時的展示規則

/// アプリ起動広告を出してよいかの判断（保存や画面に触れない）
struct AppOpenRule {
    static let minAway: TimeInterval = 30
    static let minInterval: TimeInterval = 4 * 60 * 60
    /// 整理後の全画面広告と、続けて出さない間隔
    static let minGapToOtherAd: TimeInterval = 10 * 60

    var now = Date()
    var isAdFree = false
    var launchCount = 0
    var openedByLink = false       // ウィジェットや通知から
    var isOnHome = false           // ホームが出ていて、上に何も重なっていない
    var askedReviewJustNow = false
    var backgroundedAt: Date?      // nil は初回の起動、または離れていない
    var lastShown: Date?
    var lastOtherAd: Date?

    /// 出さない理由。nil なら出してよい
    var skipReason: String? {
        if isAdFree { return "ad-free" }
        if launchCount < 2 { return "launchCount < 2 (\(launchCount))" }
        if openedByLink { return "opened from widget or notification" }
        guard let backgroundedAt else { return "cold launch" }
        let away = now.timeIntervalSince(backgroundedAt)
        if away < Self.minAway { return "background only \(Int(away))s" }
        // 選んでいる途中、整理の確認中、共有して戻った直後には出さない
        if !isOnHome { return "not on home" }
        if askedReviewJustNow { return "review requested just now" }
        if let lastShown, (0..<Self.minInterval).contains(now.timeIntervalSince(lastShown)) { return "shown less than 4h ago" }
        if let lastOtherAd, (0..<Self.minGapToOtherAd).contains(now.timeIntervalSince(lastOtherAd)) { return "another ad less than 10 min ago" }
        return nil
    }
}

extension AppOpenAdManager {
    private static let lastShownKey = "AppOpenAdManager.lastShownAt"
    private static var backgroundedAt: Date?
    private static var returning: Task<Void, Never>?
    private static var linkOpenedAt: Date?
    /// ホームが一番上の画面か（RootView が知らせる）
    static var isHomeOnTop = false
    private static let maxAdAge: TimeInterval = 4 * 60 * 60

    static var lastShown: Date? { UserDefaults.standard.object(forKey: lastShownKey) as? Date }

    private var freshAd: AppOpenAd? {
        guard let loadedAt, Date().timeIntervalSince(loadedAt) < Self.maxAdAge else { return nil }
        return appOpenAd
    }

    @MainActor
    private func skipReason() -> String? {
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        let left = Self.backgroundedAt
        let rule = AppOpenRule(isAdFree: PurchaseManager.shared.isAdFree,
                               launchCount: CleanupStats.launchCount,
                               openedByLink: Self.linkOpenedAt.map { $0 >= left ?? .distantFuture } ?? false,
                               isOnHome: Self.isHomeOnTop && root != nil && root?.presentedViewController == nil,
                               askedReviewJustNow: ReviewPrompt.askedJustNow,
                               backgroundedAt: left,
                               lastShown: Self.lastShown,
                               lastOtherAd: InterstitialAdManager.lastShownDate)
        return rule.skipReason ?? (freshAd == nil ? "no fresh ad loaded yet" : nil)
    }

    @MainActor
    func handleDidEnterBackground() {
        guard !isAdBeingShown else { return }   // 広告を押して別のアプリへ移った
        Self.returning?.cancel()
        isCovering = false
        Self.backgroundedAt = Date()
    }

    /// 戻ってくる途中。広告を出すときだけ、先に待ち受け画面でホームとバナーを隠す
    @MainActor
    func handleWillReturn() {
        guard Self.backgroundedAt != nil, !isAdBeingShown, !isCovering else { return }
        if let reason = skipReason() { Log.ads("app-open skipped: \(reason)") } else { isCovering = true }
    }

    /// ウィジェットや通知から開いた。知らせが届くのは戻ったあとのこともあるので、待ち受け中でもやめる
    @MainActor
    func handleLinkOpened() {
        Self.linkOpenedAt = Date()
        if !isAdBeingShown { isCovering = false }
    }

    @MainActor
    func handleDidBecomeActive() {
        guard !isAdBeingShown else { return }
        guard isCovering else {
            Self.backgroundedAt = nil
            preloadIfEligible()   // 次回のために読み込むだけ。読み込み完了からは表示しない
            return
        }
        Self.returning?.cancel()
        Self.returning = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            let reason = skipReason()
            Self.backgroundedAt = nil
            if isCovering, reason == nil, let ad = freshAd { present(ad) } else {
                Log.ads("app-open skipped: \(reason ?? "cancelled")")
                isCovering = false
            }
            if !isAdBeingShown { isCovering = false; preloadIfEligible() }
        }
    }

    func adWillDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        isCovering = false
    }

    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        UserDefaults.standard.set(Date(), forKey: Self.lastShownKey)
    }

    #if DEBUG
    /// 診断用: 表示間隔の記録を消す
    static func resetThrottle() {
        UserDefaults.standard.removeObject(forKey: lastShownKey)
        Log.ads("app-open throttle reset")
    }
    #endif
}

/// 広告の前の短い待ち受け画面
struct AppOpenCover: View {
    var body: some View {
        VStack(spacing: 16) {
            CatIllustration(awake: true)
                .frame(width: 140, height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            Text(verbatim: ShareCard.appName).font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
        .accessibilityElement(children: .combine)
    }
}
