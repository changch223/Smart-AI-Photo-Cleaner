//
//  FiveTwoTests.swift
//  5.2: アプリ起動広告を出してよい場面
//

import Foundation
import Testing
@testable import Free_Photo_CleanUp_APP

struct FiveTwoTests {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private func ago(_ s: Double) -> Date { now.addingTimeInterval(-s) }
    private var ready: AppOpenRule {
        AppOpenRule(now: now, launchCount: 2, isOnHome: true, backgroundedAt: ago(60))
    }
    private func blocked(_ change: (inout AppOpenRule) -> Void) -> Bool {
        var r = ready
        change(&r)
        return r.skipReason != nil
    }

    @Test func showsOnlyWhenReturningToHome() {
        #expect(ready.skipReason == nil)
        #expect(blocked { $0.isOnHome = false })
        #expect(blocked { $0.backgroundedAt = nil })
        #expect(blocked { $0.backgroundedAt = ago(29) })
        #expect(!blocked { $0.backgroundedAt = ago(30) })
    }

    @Test func staysQuietForBuyersNewUsersLinksAndReviews() {
        #expect(blocked { $0.isAdFree = true })
        #expect(blocked { $0.launchCount = 1 })
        #expect(blocked { $0.openedByLink = true })
        #expect(blocked { $0.askedReviewJustNow = true })
    }

    @Test func keepsItsDistanceFromOtherAds() {
        #expect(blocked { $0.lastShown = ago(4 * 3600 - 1) })
        #expect(!blocked { $0.lastShown = ago(4 * 3600) })
        #expect(blocked { $0.lastOtherAd = ago(599) })
        #expect(!blocked { $0.lastOtherAd = ago(600) })
        // 時計が戻されても、止まり続けない
        #expect(!blocked { $0.lastShown = now.addingTimeInterval(3600) })
    }
}
