//
//  FiveFlowUITests.swift
//  5.0 の画面を、写真が入ったシミュレータで通しで確認する
//

import XCTest

final class FiveFlowUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String], language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-storeShots", "YES"] + extra
        app.launch()
        let next = app.buttons.matching(NSPredicate(format: "label IN {'Continue', '続ける'}")).firstMatch
        if next.waitForExistence(timeout: 3) {
            next.tap()
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN {'Allow Full Access', 'フルアクセスを許可'}")).firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 15))
            for _ in 0..<5 where allow.exists {
                Thread.sleep(forTimeInterval: 1.5)
                if allow.exists { allow.tap() }
                _ = allow.waitForNonExistence(timeout: 3)
            }
        }
        return app
    }

    /// 動いているアプリに、システム側からリンクを開かせる（ウィジェットと同じ経路）
    @MainActor private func openLink(_ s: String) {
        XCUIDevice.shared.system.open(URL(string: s)!)
        let open = springboard.buttons.matching(NSPredicate(format: "label IN {'Open', '開く'}")).firstMatch
        if open.waitForExistence(timeout: 5) { Thread.sleep(forTimeInterval: 0.8); open.tap() }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func tap(_ e: XCUIElement, _ file: StaticString = #filePath, _ line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 20), "\(e)", file: file, line: line)
        e.tap()
    }

    /// ホームに戻ったときだけ、アプリ起動広告（テスト用）が出る。写真を選んでいる途中には出ない。
    /// 引数で前回の広告と星のお願いの時刻を消しているので、間隔の決まりには影響されない
    @MainActor func testAppOpenAd() throws {
        func leaveAndReturn(_ app: XCUIApplication, by back: (() -> Void)? = nil) {
            Thread.sleep(forTimeInterval: 8)   // 広告の読み込み
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 45)   // 30 秒以上。背景に移るのが遅れることがある
            if let back { back() } else { app.activate() }
            Thread.sleep(forTimeInterval: 5)
        }
        let args = ["-storeShots", "NO", "-CleanupStats.launchCount", "5", "-AppOpenAdManager.lastShownAt", "none",
                    "-LastReviewPromptDateKey", "none", "-InterstitialAdManager.lastShownAt", "none"]
        var app = launch(args)
        let play = app.navigationBars.buttons["Settings"]
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        leaveAndReturn(app)
        shot("ad_home")
        XCTAssertFalse(play.exists && play.isHittable, "ホームに広告が出ていない")
        // 閉じたら、待ち受け画面が残らずホームに戻る
        // 「Continue to app」は部品として見つからないことがあるので、見えている位置を押す
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.095)).tap()
        Thread.sleep(forTimeInterval: 3)
        shot("ad_closed")
        XCTAssertTrue(play.isHittable, "広告を閉じてもホームに戻らない")
        app.terminate()

        app = launch(args)
        XCTAssertTrue(app.navigationBars.buttons["Settings"].waitForExistence(timeout: 30))
        leaveAndReturn(app) { self.openLink("bestone://album") }
        shot("ad_link")
        XCTAssertTrue(app.navigationBars["Best Album"].exists)
        XCTAssertTrue(app.navigationBars["Best Album"].buttons.firstMatch.isHittable, "リンクから開いたのに広告が出た")
        app.terminate()

        app = launch(args + ["-uiRoute", "pack"])
        let photo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 60))
        leaveAndReturn(app)
        shot("ad_pack")
        XCTAssertTrue(photo.isHittable, "選んでいる途中に広告が出た")
    }

    /// 決勝戦（9 枚以上から選ぶ）→ 今月の 1 枚 → カレンダー → 画像の保存
    @MainActor func testMonthlyFinalAndCalendar() throws {
        let app = launch(["-seedAlbum", "YES", "-uiRoute", "final"])
        XCTAssertTrue(app.buttons["Start with 8 photos"].waitForExistence(timeout: 30))
        shot("final_entries")
        app.buttons["Start with 8 photos"].tap()
        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'"))
        var matches = 0
        while !app.buttons["See the calendar"].exists, matches < 12 {
            let ready = expectation(for: NSPredicate(format: "count >= 2 AND SELF.firstMatch.isEnabled == YES"), evaluatedWith: photos)
            wait(for: [ready], timeout: 20)
            if matches == 0 { shot("final_duel") }
            photos.element(boundBy: matches % 2).tap()
            matches += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(matches, 7)
        let share = app.buttons["Share or save image"]
        XCTAssertTrue(share.waitForExistence(timeout: 20))
        shot("final_winner")
        share.tap()
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Save Image'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        shot("winner_share")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 20))
        let calendar = app.buttons["See the calendar"]
        Thread.sleep(forTimeInterval: 1)
        if !calendar.isHittable { app.swipeUp() }   // 小さい画面では下に隠れている
        wait(for: [expectation(for: NSPredicate(format: "isHittable == YES"), evaluatedWith: calendar)], timeout: 10)
        calendar.tap()
        XCTAssertTrue(app.navigationBars["Year Calendar"].waitForExistence(timeout: 10))
        XCTAssertTrue(share.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["1 of 12 months done. You can pick for past months any time."].exists)
        shot("calendar")
        if !share.isHittable { app.swipeUp() }
        share.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        shot("calendar_share")
        save.tap()
        // 保存が終わるとシートが閉じる。閉じる前に「戻る」を押しても効かない
        XCTAssertTrue(save.waitForNonExistence(timeout: 20))
        let back = app.navigationBars["Year Calendar"].buttons.firstMatch
        wait(for: [expectation(for: NSPredicate(format: "isHittable == YES"), evaluatedWith: back)], timeout: 10)
        XCTAssertEqual(app.state, .runningForeground, "写真への保存で落ちない")
        back.tap()
        XCTAssertTrue(app.buttons["Pick again"].waitForExistence(timeout: 10))
        shot("album")
    }

    @MainActor func testThemesTasteAndWidgets() throws {
        var app = launch(["-seedAlbum", "YES", "-uiRoute", "themes"])
        tap(app.buttons["Sunset"])
        shot("theme_sunset")
        XCTAssertFalse(app.buttons["Use this theme"].exists, "未購入の柄は使えない")
        app.buttons["Celebration"].tap(); shot("theme_party")
        app.buttons["Sea"].tap(); shot("theme_sea")
        app = launch(["-uiRoute", "taste"])
        XCTAssertTrue(app.staticTexts["Still getting to know you"].waitForExistence(timeout: 20))
        shot("taste")
        app = launch(["-uiRoute", "widgets", "-WidgetSync.showsPhoto", "YES"], language: "ja")
        Thread.sleep(forTimeInterval: 4)
        app = launch(["-uiRoute", "widgets", "-WidgetSync.showsPhoto", "YES"], language: "ja")
        Thread.sleep(forTimeInterval: 3)
        shot("widgets")
        app = launch(["-uiRoute", "widgets", "-widgetDays", "12"])
        Thread.sleep(forTimeInterval: 3)
        shot("widgets_en")
    }

    @MainActor func testReminderSettings() throws {
        let app = launch(["-uiRoute", "settings"])
        let toggle = app.switches["Remind me to play"]
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20))
        for _ in 0..<4 where !toggle.exists { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(app.switches["Send usage data"].exists, "送り先が未設定の間は出さない")
        // 前回のテストが途中で止まり、オンのまま残っていることがある
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN {'Allow', '許可'}")).firstMatch
        if allow.waitForExistence(timeout: 5) { Thread.sleep(forTimeInterval: 1); allow.tap() }
        let wednesday = app.buttons["Wednesday"]
        XCTAssertTrue(wednesday.waitForExistence(timeout: 10))
        for d in ["Sunday", "Wednesday", "Saturday"] where !app.buttons[d].isSelected { app.buttons[d].tap() }
        XCTAssertTrue(wednesday.isSelected && app.buttons["Sunday"].isSelected)
        shot("reminder")
        for d in ["Wednesday", "Sunday", "Saturday"] { app.buttons[d].tap() }
        app.swipeUp(velocity: .slow)
        XCTAssertTrue(app.staticTexts["With no days selected, you’ll be reminded on the 1st of each month."].waitForExistence(timeout: 5))
        app.swipeDown(velocity: .slow)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(wednesday.waitForNonExistence(timeout: 5))
    }

    /// 星のお願いは、うれしい場面で 1 回だけ。頼んだ直後に広告は出さない
    @MainActor func testReviewRequest() throws {
        let app = XCUIApplication()
        func open(_ extra: [String]) {
            app.launchArguments = ["-AppleLanguages", "(en)"] + extra
            app.launch()
        }
        launch([]).terminate()   // 初回の案内と写真の許可
        let later = NSPredicate(format: "label IN {'Not Now', '今はしない'}")
        func prompt(_ seconds: TimeInterval) -> XCUIElement? {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                for a in [app, springboard] {
                    let b = a.buttons.matching(later).firstMatch
                    if b.exists { return b }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            return nil
        }
        func dismiss(_ found: XCUIElement?) throws {
            let b = try XCTUnwrap(found)
            for _ in 0..<5 where b.exists {
                Thread.sleep(forTimeInterval: 1.5)   // 表示アニメーション中のタップは無視される
                if b.exists { b.tap() }
                _ = b.waitForNonExistence(timeout: 3)
            }
            XCTAssertFalse(b.exists)
            Thread.sleep(forTimeInterval: 1)
        }
        open(["-uiRoute", "completion", "-reviewSoon", "YES"])
        XCTAssertTrue(app.buttons["Back to Home"].waitForExistence(timeout: 20))
        let button = prompt(12)
        shot("review_prompt")
        try dismiss(button)
        app.buttons["Back to Home"].tap()
        XCTAssertTrue(app.buttons["Best Album"].waitForExistence(timeout: 5), "広告をはさまずに戻る")
        // 同じバージョンでは、もう頼まない
        open(["-uiRoute", "completion"])
        XCTAssertTrue(app.buttons["Back to Home"].waitForExistence(timeout: 20))
        XCTAssertNil(prompt(6))
        // 月の 1 枚が決まったとき
        open(["-seedAlbum", "YES", "-uiRoute", "final", "-reviewSoon", "YES"])
        tap(app.buttons["Start with 8 photos"])
        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'"))
        for _ in 0..<60 where !app.buttons["Pick again"].exists {
            if photos.firstMatch.exists, photos.firstMatch.isEnabled { photos.firstMatch.tap() }
            Thread.sleep(forTimeInterval: 0.6)
        }
        let second = prompt(15)
        shot("review_final")
        try dismiss(second)
        open(["-uiRoute", "settings"])
        for _ in 0..<6 where !app.buttons["Write a review"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["Get help or suggest an idea"].exists)
        shot("settings_voice")
    }

    /// 対戦中に友だちに聞く。リンクで開いても、途中のパックは消えない
    @MainActor func testAskFriendAndLinks() throws {
        let app = launch([])
        XCTAssertTrue(app.buttons["Best Album"].waitForExistence(timeout: 30))
        openLink("bestone://pack")
        let ask = app.buttons["Ask a friend"]
        XCTAssertTrue(ask.waitForExistence(timeout: 60))
        let ready = expectation(for: NSPredicate(format: "isEnabled == YES"), evaluatedWith: ask)
        wait(for: [ready], timeout: 20)
        shot("duel_ask")
        ask.tap()
        XCTAssertTrue(app.buttons["Choose who to ask"].waitForExistence(timeout: 20))
        shot("ask")
        let link = app.switches["Add app link"]
        XCTAssertEqual(link.value as? String, "1", "はじめはリンク付き")
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(NSPredicate(format: "value == '0'").evaluate(with: link) || link.value as? String == "0")
        shot("ask_nolink")
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.navigationBars["Ask a friend"].buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Choose who to ask"].waitForNonExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'")).firstMatch.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10) && undo.isEnabled)
        openLink("bestone://album")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(undo.exists && undo.isEnabled, "途中のパックが続く")
        // 最後まで遊んだあとの結果画面からは、リンクで新しいパックが始まる
        let photo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'")).firstMatch
        for _ in 0..<40 where !app.staticTexts["Today’s photo taste"].exists {
            if app.buttons["Next round"].exists { app.buttons["Next round"].tap() }
            else if app.buttons["See results"].exists { app.buttons["See results"].tap() }
            else if photo.exists, photo.isEnabled { photo.tap() }
            Thread.sleep(forTimeInterval: 0.7)
        }
        XCTAssertTrue(app.staticTexts["Today’s photo taste"].exists)
        shot("result")
        openLink("bestone://pack")
        XCTAssertTrue(ask.waitForExistence(timeout: 30), "新しいパックが始まる")
    }

    /// ホーム画面に本物のウィジェットを置く（日本語のシミュレータ用）
    @MainActor func testPlaceWidgetOnHomeScreen() throws {
        _ = launch([])
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
        tap(springboard.buttons.matching(NSPredicate(format: "label IN {'編集', 'Edit'}")).firstMatch)
        tap(springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'ウィジェットを追加' OR label CONTAINS 'Add Widget'")).firstMatch)
        let search = springboard.searchFields.firstMatch
        tap(search)
        search.typeText("スマートAI")
        Thread.sleep(forTimeInterval: 2)
        shot("widget_search")
        tap(springboard.cells.firstMatch)
        Thread.sleep(forTimeInterval: 2)
        shot("widget_gallery")
        tap(springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'ウィジェットを追加' OR label CONTAINS 'Add Widget'")).firstMatch)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        shot("widget_home")
    }
}
