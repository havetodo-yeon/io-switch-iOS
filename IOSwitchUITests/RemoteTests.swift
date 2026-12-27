import XCTest

final class RemoteTests: XCTestCase {
    @MainActor func testTwoSwitchesInPreview() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()

        func capture(_ name: String) {
            let snapshot = XCTAttachment(screenshot: app.screenshot())
            snapshot.name = name
            snapshot.lifetime = .keepAlways
            add(snapshot)
        }

        guard app.buttons["preview"].waitForExistence(timeout: 8) else {
            XCTFail("체험 시작 화면이 필요합니다. 등록한 기기의 버튼은 누르지 않습니다.")
            return
        }
        capture("Welcome")
        app.buttons["preview"].tap()
        XCTAssertTrue(app.buttons["exitDemo"].waitForExistence(timeout: 3))
        capture("Remote")
        for (channel, action, label) in [(1, "off", "끄기"), (2, "on", "켜기"),
                                         (1, "on", "켜기"), (2, "off", "끄기")] {
            app.buttons["channel-\(channel)-\(action)"].tap()
            let status = app.staticTexts["status-\(channel)"]
            XCTAssertTrue(status.label.contains(label), status.label)
        }
        app.buttons["settings"].tap()
        let swap = app.switches["swap"]
        XCTAssertTrue(swap.waitForExistence(timeout: 3))
        capture("Settings")
        // SwiftUI exposes the whole row to XCTest. Tap the switch at the trailing edge.
        swap.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        XCTAssertEqual(swap.value as? String, "1")
        app.buttons["save"].tap()
        XCTAssertTrue(app.buttons["exitDemo"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["status-1"].label.contains("보낸 명령 없음"))
        app.buttons["settings"].tap()
        XCTAssertTrue(swap.waitForExistence(timeout: 3))
        XCTAssertEqual(swap.value as? String, "1")
        app.buttons["save"].tap()
        app.buttons["exitDemo"].tap()
        XCTAssertTrue(app.buttons["find"].waitForExistence(timeout: 3))
    }
}
