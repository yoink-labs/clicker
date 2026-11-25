import XCTest

final class ClickerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testTheDemoRemoteSendsAKey() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()

        let demoRow = app.buttons["Clicker Demo TV, Demo, demo"]
        XCTAssertTrue(demoRow.waitForExistence(timeout: 15), "The demo TV should be on the device list")
        if !demoRow.isHittable {
            app.swipeUp()
        }
        demoRow.tap()

        let okKey = app.buttons["OK"]
        XCTAssertTrue(okKey.waitForExistence(timeout: 15), "The remote should open for the demo TV")
        okKey.tap()

        let status = app.buttons["connection-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "The connection status should be visible")

        let deadline = Date().addingTimeInterval(10)
        var sentOneKey = false
        while Date() < deadline {
            if let value = status.value as? String, value.contains("1 key") {
                sentOneKey = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(sentOneKey, "Sending OK should be counted in the connection strip")
    }

    func testTouchpadAndNumberPadSendKeys() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()

        let demoRow = app.buttons["Clicker Demo TV, Demo, demo"]
        XCTAssertTrue(demoRow.waitForExistence(timeout: 15))
        if !demoRow.isHittable {
            app.swipeUp()
        }
        demoRow.tap()

        let touchpadMode = app.buttons["mode-touchpad"]
        XCTAssertTrue(touchpadMode.waitForExistence(timeout: 15), "The remote should offer a touchpad")
        touchpadMode.tap()

        let pad = app.descendants(matching: .any)["touchpad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5), "The touchpad should appear")
        pad.tap()
        XCTAssertTrue(waitForKeyCount("1 key", in: app), "A tap on the touchpad sends OK")

        app.buttons["mode-numbers"].tap()
        let five = app.buttons["5"]
        XCTAssertTrue(five.waitForExistence(timeout: 5), "The number pad should appear")
        five.tap()
        XCTAssertTrue(waitForKeyCount("2 keys", in: app), "A digit key is sent")

        app.buttons["mode-buttons"].tap()
        XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout: 5), "Buttons mode comes back")
    }

    private func waitForKeyCount(_ text: String, in app: XCUIApplication) -> Bool {
        let status = app.buttons["connection-status"]
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if let value = status.value as? String, value.contains(text) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    func testTheIntroCanBeSkipped() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-onboarding"]
        app.launch()

        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 15), "The intro should show a Skip button")
        skip.tap()

        XCTAssertTrue(
            app.buttons["Clicker Demo TV, Demo, demo"].waitForExistence(timeout: 15),
            "Skipping the intro should land on the device list"
        )
    }
}
