import XCTest

final class RemoteTests: XCTestCase {
    @MainActor func testScheduleLifecycleInPreview() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
        guard app.buttons["preview"].waitForExistence(timeout: 8) else {
            XCTFail("체험 모드에서만 예약을 테스트합니다.")
            return
        }
        app.buttons["preview"].tap()
        app.buttons["schedules"].tap()
        app.buttons["addSchedule"].tap()
        app.segmentedControls["scheduleChannel"].buttons["책상등"].tap()
        app.segmentedControls["schedulePower"].buttons["끄기"].tap()
        app.buttons["평일"].tap()
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "23시")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "30분")
        let editor = XCTAttachment(screenshot: app.screenshot())
        editor.name = "ScheduleEditor"
        editor.lifetime = .keepAlways
        add(editor)
        app.buttons["saveSchedule"].tap()
        let item = app.buttons["schedule-0"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        for value in ["책상등", "끄기", "평일", "23:30"] {
            XCTAssertTrue(item.label.contains(value), item.label)
        }
        let list = XCTAttachment(screenshot: app.screenshot())
        list.name = "Schedules"
        list.lifetime = .keepAlways
        add(list)
        let enabled = app.switches["enabled-0"]
        enabled.tap()
        XCTAssertEqual(enabled.value as? String, "0")
        enabled.tap()
        XCTAssertEqual(enabled.value as? String, "1")
        item.tap()
        app.buttons["주말"].tap()
        app.buttons["saveSchedule"].tap()
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        XCTAssertTrue(item.label.contains("주말"), item.label)
        app.buttons["syncClock"].tap()
        app.buttons["closeSchedules"].tap()
        app.buttons["schedules"].tap()
        item.tap()
        app.buttons["deleteSchedule"].tap()
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.buttons["addSchedule"].waitForExistence(timeout: 5))
        XCTAssertFalse(item.exists)
        app.buttons["closeSchedules"].tap()
        app.buttons["exitDemo"].tap()
    }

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
