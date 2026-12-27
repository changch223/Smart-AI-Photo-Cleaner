//
//  ReviewPrompt.swift
//  Free Photo CleanUp APP
//
//  星のお願い。Apple の標準の画面だけを使い、先に気持ちを聞いて相手を選ぶことはしない
//

import StoreKit
import SwiftUI

/// いつ頼むかの判断（保存や画面に触れない）
struct ReviewTiming {
    enum Moment { case pack, final, cleanup }

    static let minDays = 120   // システムの上限は 365 日に 3 回
    static let minPlayedDays = 3

    var now = Date()
    var firstDay: Date?        // 最初に使った日。nil は記録がない
    var playedDays = 0
    var lastAsked: Date?
    var askedVersion: String?
    var version = ""
    var troubleAt: Date?
    var calendar = Calendar.current

    func shouldAsk(_ moment: Moment) -> Bool {
        guard let firstDay, !calendar.isDate(firstDay, inSameDayAs: now) else { return false }
        if let troubleAt, calendar.isDate(troubleAt, inSameDayAs: now) { return false }
        if askedVersion == version { return false }
        if let lastAsked, (calendar.dateComponents([.day], from: lastAsked, to: now).day ?? 0) < Self.minDays { return false }
        return moment != .pack || playedDays >= Self.minPlayedDays
    }
}

enum ReviewPrompt {
    private static let lastPromptKey = "LastReviewPromptDateKey"   // 4.0 から同じ名前
    private static let versionKey = "ReviewPrompt.version"
    private static let firstDayKey = "ReviewPrompt.firstDay"
    private static let troubleKey = "ReviewPrompt.trouble"
    private static var store: UserDefaults { .standard }

    /// 起動ごとに呼ぶ。前のバージョンから使っている人は、初日として扱わない
    static func noteLaunch(launchCount: Int, now: Date = Date(), store: UserDefaults = .standard) {
        #if DEBUG
        // 確認用: `-reviewSoon YES` で、頼める状態から始める
        if store === UserDefaults.standard, store.bool(forKey: "reviewSoon") { resetRecord(); return }
        #endif
        guard store.object(forKey: firstDayKey) == nil else { return }
        store.set(launchCount > 1 ? Date.distantPast : now, forKey: firstDayKey)
    }

    /// 写真の読み込み、削除、購入に失敗した。その日は頼まない
    static func noteTrouble() { store.set(Date(), forKey: troubleKey) }

    #if DEBUG
    static func resetRecord() {
        [lastPromptKey, versionKey, troubleKey].forEach(store.removeObject)
        store.set(Date.distantPast, forKey: firstDayKey)
        Log.ui("review prompt record reset")
    }
    #endif

    /// 頼んでから 10 分の間。画面をまたいでも、続けて全画面の広告を出さない
    static var askedJustNow: Bool {
        guard let last = store.object(forKey: lastPromptKey) as? Date else { return false }
        return (0..<600).contains(Date().timeIntervalSince(last))
    }

    /// システムが表示しなくても、頼んだ記録は残す
    @MainActor
    static func ask(_ moment: ReviewTiming.Moment) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let timing = ReviewTiming(firstDay: store.object(forKey: firstDayKey) as? Date,
                                  playedDays: GameStore.shared.data.playedDays.count,
                                  lastAsked: store.object(forKey: lastPromptKey) as? Date,
                                  askedVersion: store.string(forKey: versionKey),
                                  version: version,
                                  troubleAt: store.object(forKey: troubleKey) as? Date)
        guard timing.shouldAsk(moment), !Log.storeShots,
              // 共有の画面や写真の拡大を開いている間は、割り込まない
              let window = UIApplication.shared.keyWindow(), window.rootViewController?.presentedViewController == nil,
              let scene = window.windowScene else { return }
        AppStore.requestReview(in: scene)
        store.set(Date(), forKey: lastPromptKey)
        store.set(version, forKey: versionKey)
        Log.ui("review requested: \(moment)")
    }
}

extension View {
    /// うれしい場面が画面に出て、少し落ち着いてから頼む。先に進んだら頼まない。moment が nil の間は待つ
    func asksForReview(_ moment: ReviewTiming.Moment?, after seconds: Double = 2) -> some View {
        task(id: moment) {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let moment else { return }
            ReviewPrompt.ask(moment)
        }
    }
}
