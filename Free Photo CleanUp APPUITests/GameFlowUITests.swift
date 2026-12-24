//
//  GameFlowUITests.swift
//  写真が入ったシミュレータで、初回起動から削除・アルバムまでを通しで確認する
//

import XCTest

final class GameFlowUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    @MainActor func testPackFromFirstLaunchToDeletion() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-storeShots", "YES"]
        app.launch()

        let sample = app.buttons["Photo of a cat with open eyes"]
        if sample.waitForExistence(timeout: 5) {
            sample.tap()
            XCTAssertTrue(app.staticTexts["Nice pick! There’s no wrong answer"].waitForExistence(timeout: 5))
            app.buttons["Continue"].tap()
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN {'Allow Full Access', 'フルアクセスを許可'}")).firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 15))
            for _ in 0..<5 where allow.exists {
                Thread.sleep(forTimeInterval: 1.5)   // 表示アニメーション中のタップは無視される
                if allow.exists { allow.tap() }
                _ = allow.waitForNonExistence(timeout: 3)
            }
        }

        // 似た写真が見つかるまで待つ
        let similar = NSPredicate(format: "label CONTAINS 'similar photos'")
        XCTAssertTrue(app.buttons.containing(similar).firstMatch.waitForExistence(timeout: 60))
        shot("home")
        app.buttons.containing(similar).firstMatch.tap()

        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose this photo'"))
        // 1 手進めて戻す
        wait(photos)
        photos.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        app.buttons["Undo"].tap()
        shot("duel")

        // 1 組目は写真を選び、2 組目は「どっちも残す」、3 組目は「どっちもいらない」
        var guardCount = 0, roundsDone = 0
        while !app.staticTexts["Today’s photo taste"].exists, guardCount < 30 {
            guardCount += 1
            if app.buttons["Next round"].exists { shot("reveal"); roundsDone += 1; app.buttons["Next round"].tap() }
            else if app.buttons["See results"].exists { shot("reveal"); app.buttons["See results"].tap() }
            else {
                wait(photos)
                let last = app.buttons["Don’t need it"]
                switch roundsDone {
                case 0: photos.element(boundBy: 0).tap()
                case 1: app.buttons["Keep both"].tap()
                default: if last.exists { shot("lastone"); last.tap() } else { app.buttons["Neither"].tap() }
                }
            }
            _ = app.staticTexts["Today’s photo taste"].waitForExistence(timeout: 1)
        }
        XCTAssertTrue(app.staticTexts["Today’s photo taste"].exists)
        shot("result")

        let review = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'To review'")).firstMatch
        app.swipeUp()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.tap()
        let staged = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Will be deleted' OR label ENDSWITH 'To delete' OR label ENDSWITH 'will be deleted'"))
        shot("candidates")
        let before = staged.count
        if before > 1 {
            staged.element(boundBy: 0).tap()
            XCTAssertEqual(staged.count, before - 1)
        }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete'")).firstMatch.tap()
        let label = NSPredicate(format: "label IN {'Delete', '削除'}")
        let inSystem = springboard.buttons.matching(label).firstMatch
        let confirm = inSystem.waitForExistence(timeout: 10) ? inSystem : app.alerts.buttons.matching(label).firstMatch
        Thread.sleep(forTimeInterval: 1.5)
        confirm.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Recently Deleted'")).firstMatch.waitForExistence(timeout: 15))
        shot("completion")

        app.terminate()
        app.launch()
        let album = app.buttons["Best Album"]
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        album.tap()
        XCTAssertTrue(app.staticTexts["30"].waitForExistence(timeout: 5))
        shot("album")
    }

    @MainActor private func wait(_ photos: XCUIElementQuery) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            photos.count >= 1 && photos.element(boundBy: 0).isEnabled
        }, object: nil)
        _ = XCTWaiter.wait(for: [ready], timeout: 10)
    }

    @MainActor private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
