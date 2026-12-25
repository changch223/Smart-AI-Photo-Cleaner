//
//  AppOpenAdManager.swift
//  Free Photo CleanUp APP
//
//  Created by chang chiawei on 2025-08-10.
//

import GoogleMobileAds
import UIKit

class AppOpenAdManager: NSObject, FullScreenContentDelegate {
    static let shared = AppOpenAdManager()

    private var appOpenAd: AppOpenAd? // 廣告實體
    private var loadedAt: Date?      // 読み込み完了時刻（4 時間を超えたら古いので使わない）
    private var isLoadingAd = false  // 是否正在載入中
    private var isAdBeingShown = false // 廣告是否正在顯示中

    #if DEBUG
    /// テスト用（Google 公式のアプリ起動広告テスト ID）
    private let adUnitID: String? = "ca-app-pub-3940256099942544/5575463023"
    #else
    /// AdMob に「アプリ起動」形式の広告ユニットがまだ無い（あるのはバナーとインタースティシャルのみ）。
    /// 形式の違う ID では読み込めないので、ユニットを作成して ID を入れるまで本番ではアプリ起動広告を出さない。
    private let adUnitID: String? = nil
    #endif

    /// 読み込むだけ。ここから自動表示はしない（表示は handleDidBecomeActive のみ）
    func loadAd() {
        guard let adUnitID else { return }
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
        Log.ads("app-open dismissed")
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        isAdBeingShown = false
        Log.ads("app-open failed to present: \(error.localizedDescription)")
    }
}

// MARK: - 前景回歸時的展示規則
extension AppOpenAdManager {
    private static let lastShownKey = "AppOpenAdManager.lastShownAt"
    private static var backgroundedAt: Date?
    /// ウィジェットや通知から開いたときは、目的の画面の前に広告を挟まない
    static var skipNext = false
    private static let minBackgroundDuration: TimeInterval = 30
    private static let minIntervalBetweenAds: TimeInterval = 4 * 60 * 60
    private static let maxAdAge: TimeInterval = 4 * 60 * 60

    func handleDidEnterBackground() {
        Self.backgroundedAt = Date()
    }

    /// 表示条件: 非去廣告、launchCount >= 2、背景 >= 30 秒（非冷啟動）、距上次 >= 4 小時、
    /// 目前沒有廣告在顯示、且已載入的廣告在 4 小時以內。条件を満たさなければ表示しない（読み込みだけ先に行う）
    @MainActor
    func handleDidBecomeActive() {
        let backgroundedAt = Self.backgroundedAt
        Self.backgroundedAt = nil

        let openedByLink = Self.skipNext
        Self.skipNext = false
        guard !PurchaseManager.shared.isAdFree else {
            Log.ads("app-open skipped: ad-free")
            return
        }
        // 次回のために先に読み込んでおく（表示は読み込み完了のコールバックからはしない）
        defer { preloadIfEligible() }

        guard CleanupStats.launchCount >= 2 else {
            Log.ads("app-open skipped: launchCount < 2 (\(CleanupStats.launchCount))")
            return
        }
        guard !openedByLink else {
            Log.ads("app-open skipped: opened from widget or notification")
            return
        }
        guard !isAdBeingShown else {
            Log.ads("app-open skipped: ad already showing")
            return
        }
        guard let backgroundedAt else {
            Log.ads("app-open skipped: cold launch")
            return
        }
        let away = Date().timeIntervalSince(backgroundedAt)
        guard away >= Self.minBackgroundDuration else {
            Log.ads("app-open skipped: background only \(Int(away))s (<30s)")
            return
        }
        if let last = UserDefaults.standard.object(forKey: Self.lastShownKey) as? Date,
           Date().timeIntervalSince(last) < Self.minIntervalBetweenAds {
            Log.ads("app-open skipped: shown \(Int(Date().timeIntervalSince(last) / 60)) min ago (<4h)")
            return
        }
        guard let ad = appOpenAd, let loadedAt, Date().timeIntervalSince(loadedAt) < Self.maxAdAge else {
            Log.ads("app-open skipped: no fresh ad loaded yet")
            return
        }
        present(ad)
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
