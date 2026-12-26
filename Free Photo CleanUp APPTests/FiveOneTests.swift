//
//  FiveOneTests.swift
//  5.1: 星を頼むタイミングと、共有画像のリンク
//

import CoreImage
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Free_Photo_CleanUp_APP

struct FiveOneTests {
    private let now = Date(timeIntervalSince1970: 1_798_200_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
    private var ready: ReviewTiming {
        ReviewTiming(now: now, firstDay: ago(10), playedDays: 3, version: "5.1")
    }

    @Test func neverAsksOnFirstDay() {
        var t = ready
        t.firstDay = now
        for m in [ReviewTiming.Moment.pack, .final, .cleanup] { #expect(!t.shouldAsk(m)) }
        t.firstDay = nil
        #expect(!t.shouldAsk(.cleanup))
    }

    @Test func packNeedsThreeDays() {
        var t = ready
        #expect(t.shouldAsk(.pack))
        t.playedDays = 2
        #expect(!t.shouldAsk(.pack))
        #expect(t.shouldAsk(.final) && t.shouldAsk(.cleanup))
    }

    @Test func waitsBetweenRequestsAndVersions() {
        var t = ready
        t.lastAsked = ago(119); t.askedVersion = "5.0"
        #expect(!t.shouldAsk(.pack))
        t.lastAsked = ago(121)
        #expect(t.shouldAsk(.pack))
        t.askedVersion = "5.1"
        #expect(!t.shouldAsk(.pack))
    }

    @Test func staysQuietOnADayWithTrouble() {
        var t = ready
        t.troubleAt = now
        #expect(!t.shouldAsk(.cleanup))
        t.troubleAt = ago(1)
        #expect(t.shouldAsk(.cleanup))
    }

    @Test func updatersAreNotFirstDayUsers() throws {
        let d = try #require(UserDefaults(suiteName: "FiveOneTests"))
        d.removePersistentDomain(forName: "FiveOneTests")
        ReviewPrompt.noteLaunch(launchCount: 8, now: now, store: d)
        #expect(d.object(forKey: "ReviewPrompt.firstDay") as? Date == .distantPast)
        d.removePersistentDomain(forName: "FiveOneTests")
        ReviewPrompt.noteLaunch(launchCount: 1, now: now, store: d)
        ReviewPrompt.noteLaunch(launchCount: 2, now: now.addingTimeInterval(90_000), store: d)
        #expect(d.object(forKey: "ReviewPrompt.firstDay") as? Date == now)
        d.removePersistentDomain(forName: "FiveOneTests")
    }

    /// 送信で縮められても読めるよう、幅 600 px の JPEG にしてから読み取る
    @MainActor @Test func everySharedImageCarriesAReadableLink() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image {
            UIColor.orange.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
        }
        for theme in CardTheme.allCases {
            let cards: [(AppLink.Source, AnyView)] = [
                (.ask, AnyView(AskCard(a: photo, b: photo, theme: theme))),
                (.winner, AnyView(WinnerCard(month: "2026-12", photo: photo, theme: theme))),
                (.calendar, AnyView(CalendarCard(year: 2026, photos: [1: photo], theme: theme))),
                (.result, AnyView(ShareCard(type: PackLogic.tasteType([]), results: [], theme: theme)))]
            for (source, card) in cards {
                #expect(try read(card) == [AppLink.store(source).absoluteString], "\(theme) \(source)")
            }
        }
        #expect(try read(AnyView(AskCard(a: photo, b: photo, theme: .standard, showsLink: false))).isEmpty)
    }

    @MainActor private func read(_ view: AnyView) throws -> [String] {
        let r = ImageRenderer(content: view)
        r.scale = 3
        let full = try #require(r.uiImage)
        let size = CGSize(width: 600, height: 600 * full.size.height / full.size.width)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
        let jpeg = try #require(small.jpegData(compressionQuality: 0.6).flatMap(CIImage.init(data:)))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
        return (detector?.features(in: jpeg) ?? []).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }
}
