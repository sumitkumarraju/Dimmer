import XCTest

final class DimmerUITests: XCTestCase {
    @MainActor func testMacBookNavigation() throws {
        let app = XCUIApplication()
        app.launch()
        let button = app.buttons["MacBook display"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout:12))
        XCTAssertTrue(app.buttons["Screen remote"].exists)
        button.tap()
        XCTAssertTrue(app.sliders["MacBook brightness"].waitForExistence(timeout:4))
        XCTAssertTrue(app.staticTexts["Night Shift warmth"].firstMatch.exists)
        app.buttons["Done"].tap()
    }

    @MainActor func testSyntheticDesktop() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.staticTexts["Test surface"].waitForExistence(timeout:10) else {
            throw XCTSkip("Requires DesktopFixture and an isolated simulator pairing.")
        }
        app.buttons["Screen remote"].tap()
        let surface = app.images["Mac desktop"].firstMatch
        XCTAssertTrue(app.buttons["Pointer"].waitForExistence(timeout:10))
        guard surface.waitForExistence(timeout:3) else { XCTFail("No synthetic desktop"); return }
        let center = surface.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        let end = surface.coordinate(withNormalizedOffset:CGVector(dx:0.65,dy:0.72))
        center.tap()
        Thread.sleep(forTimeInterval:0.55)
        center.doubleTap()
        Thread.sleep(forTimeInterval:0.55)
        center.press(forDuration:0.65)
        for mode in ["Pointer","Drag","Scroll"] {
            app.buttons[mode].tap()
            center.press(forDuration:0.09,thenDragTo:end)
        }
        app.buttons["Keyboard"].tap()
        let field = app.textFields["Type on Mac"]
        XCTAssertTrue(field.waitForExistence(timeout:3))
        field.tap()
        field.typeText("Dimmer test")
        app.buttons["Send"].firstMatch.tap()
        app.buttons["Return"].firstMatch.tap()
        app.buttons["Hide keyboard"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Screen remote"].waitForExistence(timeout:4))
    }
    @MainActor func testMenuNavigation() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.buttons["Monitor menu"].waitForExistence(timeout:9) else {
            throw XCTSkip("Connect an EW270Q first.")
        }
        app.buttons["Monitor menu"].tap()
        for (tab,title) in [("Picture","Contrast"),("Color","Red gain"),("Audio","Monitor volume"),("Input","Video source"),("Learn","Learn a setting"),("System","Menu language")] {
            if tab != "Picture" {
                let button = app.buttons[tab].firstMatch
                button.tap()
            }
            XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:12))
            let shot = XCTAttachment(screenshot:app.screenshot())
            shot.name = tab
            shot.lifetime = .keepAlways
            add(shot)
        }
        app.buttons["Done"].tap()
    }

    // Use a simulator paired with Dimmer Mac. Never touch sleep or power.
    @MainActor func testLiveConnection() throws {
        let app = XCUIApplication()
        app.launch()
        let menu = app.buttons["Connection options"]
        guard menu.waitForExistence(timeout:6) else {
            throw XCTSkip("Pair this simulator with Dimmer Mac first.")
        }
        XCTAssertTrue(app.buttons["Lights out"].waitForExistence(timeout:12))
        XCTAssertTrue(app.buttons["Wake"].exists)
        XCTAssertTrue(app.buttons["Sleep displays"].exists)
        XCTAssertTrue(app.staticTexts["Keyboard"].exists)
        XCTAssertGreaterThan(app.sliders.count,0)
        menu.tap()
        let reconnect = app.buttons["Reconnect"].firstMatch
        XCTAssertTrue(reconnect.waitForExistence(timeout:3))
        reconnect.tap()
        XCTAssertTrue(app.buttons["Lights out"].waitForExistence(timeout:12))
        XCTAssertGreaterThan(app.sliders.count,0)
    }
}
