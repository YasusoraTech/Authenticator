//
//  AuthenticatorScreenshots.swift
//  Authenticator
//
//  Copyright (c) 2016-2026 Authenticator authors
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import UniformTypeIdentifiers
import XCTest

@MainActor
class AuthenticatorScreenshots: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false

        demoApp().launch()
    }

    /// The app in demo mode, with the demo QR code image in the scanner.
    private func demoApp() -> XCUIApplication {
        let app = XCUIApplication()
        setupSnapshot(app)
        if let demoScannerImagePath = UserDefaults.standard.string(forKey: "demo-scanner-image") {
            app.launchArguments += ["-demo-scanner-image", demoScannerImagePath]
        }
        return app
    }

    func testScreenshots() {
        let app = XCUIApplication()

        // Wait for the scroll bars to fade.
        sleep(1)
        // Take a screenshot of the token list.
        snapshot("0-TokenList")

        // Open the add-token scanner.
        app.buttons["Add token"].tap()
        // Wait for the HUD to fade.
        sleep(1)
        // Take a screenshot of the token scanner.
        snapshot("1-ScanToken")

        app.buttons["Manual token entry"].tap()
        // Wait for the scroll bars to fade.
        sleep(1)
        // Take a screenshot of the token entry form.
        snapshot("2-AddToken")
    }

    /// App Store screenshots for the App Store Connect tool: full resolution, real status bar, saved into the
    /// project's AppStore/screenshots/en-US as `<n>-<screen>-<pixel width>.png`. Runs only from the
    /// "Authenticator App Store Screenshots" scheme, which sets APPSTORE_SCREENSHOTS, so ordinary test runs
    /// don't rewrite the images. Run it on the iPhone 18 Pro and iPhone 18 Pro Max simulators, and on
    /// iPhone Duo closed and open (set the pose in Xcode's Device Hub; a test can't fold it), and on the
    /// 13-inch iPad Pro, where it turns the iPad to landscape.
    func testAppStoreScreenshots() throws {
        guard ProcessInfo.processInfo.environment["APPSTORE_SCREENSHOTS"] != nil else {
            throw XCTSkip("Run from the \"Authenticator App Store Screenshots\" scheme to save App Store screenshots.")
        }
        // On iPad, landscape shows the sidebar next to a wide list.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        let app = demoApp()
        let lightArguments = app.launchArguments

        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        try saveAppStoreScreenshot("1-accounts")

        // Exactly one early screenshot is dark, to show that dark mode is supported.
        app.launchArguments = lightArguments + ["-screenshotDark"]
        relaunch(app)
        selectView("Studio", in: app)
        XCTAssertTrue(app.navigationBars["Studio"].waitForExistence(timeout: 5))
        try saveAppStoreScreenshot("2-tag-dark")

        app.launchArguments = lightArguments
        relaunch(app)
        app.buttons["Add token"].tap()
        XCTAssertTrue(app.buttons["Manual token entry"].waitForExistence(timeout: 5))
        try saveAppStoreScreenshot("3-scan")

        app.buttons["Manual token entry"].tap()
        // In regular width the sidebar also lists "Tags" and "Personal", so look only outside it.
        let forms = app.tables.matching(NSPredicate(format: "identifier != %@", "sidebar"))
        forms.cells.staticTexts["Tags"].tap()
        forms.cells.staticTexts["Personal"].tap()
        app.navigationBars["Tags"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Add Token"].waitForExistence(timeout: 5))
        try saveAppStoreScreenshot("4-add")

        relaunch(app)
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.tables["settings"].waitForExistence(timeout: 5))
        try saveAppStoreScreenshot("5-settings")
    }

    private func relaunch(_ app: XCUIApplication) {
        app.terminate()
        app.launch()
    }

    private func saveAppStoreScreenshot(_ name: String) throws {
        // Let animations finish and scroll bars fade.
        sleep(2)
        // iPhone Duo has two screens and the unused one captures as solid black,
        // which compresses far smaller than a real screen.
        let screenshot = try XCTUnwrap(XCUIScreen.screens
            .map { $0.screenshot() }
            .max { $0.pngRepresentation.count < $1.pngRepresentation.count })
        let window = XCUIApplication().windows.firstMatch.frame
        let png = try Self.appStoreSized(screenshot, landscape: window.width > window.height)
        let width = try XCTUnwrap(UIImage(data: png)?.cgImage?.width)
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("AppStore/screenshots/en-US")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png.write(to: folder.appendingPathComponent("\(name)-\(width).png"))
    }

    /// Landscape captures come out sideways: turn them upright. The open iPhone Duo also captures a pixel short of
    /// Apple's 2853x2007, so it's scaled to that. Other screens are saved as captured.
    private static func appStoreSized(_ screenshot: XCUIScreenshot, landscape: Bool) throws -> Data {
        let cgImage = try XCTUnwrap(screenshot.image.cgImage)
        let sideways = landscape && cgImage.width < cgImage.height
        let duoShort = min(cgImage.width, cgImage.height) == 2006
        guard sideways || duoShort else { return screenshot.pngRepresentation }
        let upright = sideways ? CGSize(width: cgImage.height, height: cgImage.width)
                               : CGSize(width: cgImage.width, height: cgImage.height)
        let wide = upright.width > upright.height
        let size = !duoShort ? upright : wide ? CGSize(width: 2853, height: 2007) : CGSize(width: 2007, height: 2853)
        // Turned left (iPad in these tests), the capture needs a turn the other way.
        let turn: UIImage.Orientation = XCUIDevice.shared.orientation == .landscapeLeft ? .left : .right
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = try XCTUnwrap(UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIImage(cgImage: cgImage, scale: 1, orientation: sideways ? turn : .up)
                .draw(in: CGRect(origin: .zero, size: size))
        }.cgImage)
        // App Store Connect rejects PNGs with an alpha channel.
        let opaque = try XCTUnwrap(CGContext(
            data: nil, width: rendered.width, height: rendered.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        opaque.draw(rendered, in: CGRect(x: 0, y: 0, width: rendered.width, height: rendered.height))
        let data = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(opaque.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    func testSettingsNavigationAndCounterCode() {
        let app = XCUIApplication()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))

        let counterToken = app.buttons["john@appleseed.com, Tags: Old"]
        XCTAssertTrue(counterToken.waitForExistence(timeout: 5))
        let previousCode = counterToken.value as? String
        XCTAssertNotNil(previousCode)
        // On shorter screens the card can sit under the floating Add Account bar, which takes the tap.
        let addBar = app.buttons["Add token"]
        for _ in 0..<3 where counterToken.frame.maxY > addBar.frame.minY - 8 { app.tables.firstMatch.swipeUp() }
        app.buttons["Next code"].firstMatch.tap()
        // The new code appears after the tap is handled, so wait for it rather than reading at once.
        let changed = NSPredicate { element, _ in (element as? XCUIElement)?.value as? String != previousCode }
        wait(for: [XCTNSPredicateExpectation(predicate: changed, object: counterToken)], timeout: 5)

        selectView("Studio", in: app)
        XCTAssertTrue(app.navigationBars["Studio"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["GitHub, johnappleseed, Tags: Personal, Studio"].exists)
        XCTAssertFalse(counterToken.exists)

        selectView("Shared accounts", in: app)
        XCTAssertTrue(app.navigationBars["Shared accounts"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Dropbox, Tags: Studio"].exists)

        app.buttons["Settings"].firstMatch.tap()
        let settings = app.tables["settings"]
        let export = settings.staticTexts["Save Backup…"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        for _ in 0..<3 where !export.isHittable { settings.swipeUp() }
        export.tap()
        let prompt = app.alerts["Choose a Passphrase"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Cancel"].tap()

        settings.staticTexts["All Accounts"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Google, john.appleseed@gmail.com, Tags: Personal"].exists)
        chooseFromMoreMenu("Show Tags on Cards", in: app)
        XCTAssertTrue(app.buttons["Google, john.appleseed@gmail.com"].waitForExistence(timeout: 5))
        chooseFromMoreMenu("Show Tags on Cards", in: app)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Google")
        XCTAssertTrue(app.buttons["Google, john.appleseed@gmail.com, Tags: Personal"].waitForExistence(timeout: 5))
        XCTAssertFalse(counterToken.exists)
    }

    func testAssignTagsWhenAddingAndEditing() {
        let app = XCUIApplication()
        let nav = app.navigationBars
        app.buttons["Add token"].tap()
        app.buttons["Manual token entry"].tap()
        app.tables.staticTexts["Tags"].tap()
        app.tables.staticTexts["Old"].tap()
        nav["Tags"].buttons["Done"].tap()
        XCTAssertTrue(app.tables.cells.containing(.staticText, identifier: "Tags").staticTexts["#Old"].waitForExistence(timeout: 5))
        nav["Add Token"].buttons["Add"].tap()
        XCTAssertFalse(app.staticTexts["Failed to add token."].exists)
        XCTAssertFalse(app.staticTexts["The secret key is invalid."].exists)

        XCTAssertTrue(nav.buttons["Settings"].waitForExistence(timeout: 5))
        selectView("Old", in: app)
        let google = app.buttons["Google, john.appleseed@gmail.com, Tags: Old"]
        XCTAssertTrue(google.waitForExistence(timeout: 5))

        chooseFromMoreMenu("Edit List", in: app)
        app.buttons["Google, john.appleseed@gmail.com, Tags: Old"].tap()
        app.tables.staticTexts["Tags"].tap()
        app.tables.staticTexts["Old"].tap()
        nav["Tags"].buttons["Done"].tap()
        XCTAssertTrue(app.tables.staticTexts["Add tags"].waitForExistence(timeout: 5))
        nav["Edit Token"].buttons["Save"].tap()
        XCTAssertFalse(app.buttons["Google, john.appleseed@gmail.com"].exists)
    }

    func testBuildFilterAndChooseDefault() {
        let app = XCUIApplication()
        let nav = app.navigationBars
        nav.buttons["Settings"].tap()
        let settings = app.tables["settings"]
        let newFilter = settings.staticTexts["New Filter"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        for _ in 0..<3 where !newFilter.isHittable { settings.swipeUp() }
        newFilter.tap()

        let name = app.textFields["Filter name"]
        XCTAssertTrue(nav["New Filter"].waitForExistence(timeout: 5))
        name.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { name.tap() }
        name.typeText("Current or studio")
        app.buttons["Include Tag"].tap()
        app.collectionViews.buttons["Personal"].tap()
        app.buttons["Exclude Tag"].tap()
        app.collectionViews.buttons["Old"].tap()
        app.buttons["Add Or Group"].tap()
        app.buttons["Include Tag, group 2"].tap()
        app.collectionViews.buttons["Studio"].tap()
        nav["New Filter"].buttons["Save"].tap()

        // Saving returns to Settings, which now lists the filter and its rules.
        let saved = settings.staticTexts["Current or studio"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(settings.staticTexts["Include Personal · Exclude Old  or  Include Studio"].exists)

        let defaultView = settings.staticTexts["Default View"]
        for _ in 0..<4 where !defaultView.isHittable { settings.swipeUp() }
        defaultView.tap()
        let savedFilter = app.tables.cells.staticTexts["Current or studio"]
        XCTAssertTrue(savedFilter.waitForExistence(timeout: 5))
        for _ in 0..<3 where !savedFilter.isHittable { app.tables.firstMatch.swipeUp() }
        savedFilter.tap()

        let savedDefault = settings.cells.containing(.staticText, identifier: "Default View").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        for _ in 0..<4 where !savedDefault.isHittable { settings.swipeUp() }
        XCTAssertTrue(savedDefault.staticTexts["Current or studio"].exists)

        // The name also shows as the Default View value, so pick the row by its rules.
        let filterRow = settings.cells.containing(.staticText, identifier: "Include Personal · Exclude Old  or  Include Studio").firstMatch
        for _ in 0..<4 where !filterRow.isHittable { settings.swipeDown() }
        filterRow.tap()
        XCTAssertTrue(nav["Current or studio"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["GitHub, johnappleseed, Tags: Personal, Studio"].exists)
        XCTAssertTrue(app.buttons["Dropbox, Tags: Studio"].exists)
        XCTAssertFalse(app.buttons["john@appleseed.com, Tags: Old"].exists)
    }

    private func selectView(_ title: String, in app: XCUIApplication) {
        // In regular width (iPad, iPhone Duo open) the views are in the sidebar instead of the chip row.
        let sidebar = app.tables["sidebar"]
        if sidebar.exists {
            sidebar.cells.staticTexts[title].tap()
            return
        }
        let chip = app.scrollViews.buttons[title]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        // The chip row scrolls with the list, so bring it back on screen first.
        let chipRow = app.scrollViews.containing(.button, identifier: "All").firstMatch
        for _ in 0..<4 where !app.scrollViews.buttons["All"].isHittable { app.tables.firstMatch.swipeDown() }
        for _ in 0..<3 where !chip.isHittable { chipRow.swipeLeft() }
        chip.tap()
    }

    private func chooseFromMoreMenu(_ title: String, in app: XCUIApplication) {
        app.navigationBars.buttons["More"].tap()
        let item = app.collectionViews.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }
}
