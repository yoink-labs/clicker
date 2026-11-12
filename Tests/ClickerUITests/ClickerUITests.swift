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
