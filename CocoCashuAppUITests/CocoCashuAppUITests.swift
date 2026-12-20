//
//  CocoCashuAppUITests.swift
//  CocoCashuAppUITests
//

import XCTest

/// The main flows, on the demo wallet: 1000 sats of play money in memory on a
/// fake mint (`-uiTestWallet`). Nothing here creates a real seed, touches the
/// Keychain or the wallet files, or contacts a mint.
final class CocoCashuAppUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // A fixed locale without digit grouping, so "1000 sats" reads the same
        // on every machine ("1 000" or "1,000" otherwise).
        app.launchArguments = ["-uiTestWallet", "-AppleLocale", "en_US_POSIX", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["1000 sats"].waitForExistence(timeout: 20), "the demo wallet did not open")
    }

    private func balanceShows(_ sats: Int, timeout: TimeInterval = 15) -> Bool {
        app.staticTexts["\(sats) sats"].waitForExistence(timeout: timeout)
    }

    /// Replace a text field's contents.
    private func enter(_ text: String, in field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // Tap at the trailing edge: the cursor must be after the old text for
        // the deletes to remove it (a tap in the middle can land before it).
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        if let current = field.value as? String, !current.isEmpty, current != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text, "the field does not hold what was typed")
    }

    @MainActor
    func testLaunchShowsTheDemoWalletAndItsMint() {
        XCTAssertTrue(app.staticTexts["fake.mint: 1000 sats"].exists)
        XCTAssertTrue(app.buttons["Mint"].exists)
        XCTAssertTrue(app.buttons["Send"].exists)
        XCTAssertTrue(app.buttons["Receive"].exists)
        XCTAssertTrue(app.buttons["Pay"].exists)
    }

    @MainActor
    func testDepositAddsToTheBalance() {
        app.buttons["Mint"].tap()
        XCTAssertTrue(app.staticTexts["Deposit to fake.mint"].waitForExistence(timeout: 5))
        let amount = app.textFields.firstMatch
        let getInvoice = app.buttons["Get Invoice"]

        // Zero is not an amount.
        enter("0", in: amount)
        XCTAssertFalse(getInvoice.isEnabled)

        enter("21", in: amount)
        XCTAssertTrue(getInvoice.isEnabled)
        getInvoice.tap()

        // The fake mint counts the invoice as paid at once.
        XCTAssertTrue(balanceShows(1021))
        XCTAssertTrue(app.staticTexts["Minted"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSendCreatesATokenThatCanBeTakenBack() {
        app.buttons["Send"].tap()
        let create = app.buttons["Create Token"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled, "no amount entered yet")

        enter("10", in: app.textFields.firstMatch)
        create.tap()
        XCTAssertTrue(app.staticTexts["Token Created!"].waitForExistence(timeout: 10))

        // Closing the sheet keeps the token: it is on the main screen.
        app.buttons["Keep for Later"].tap()
        XCTAssertTrue(app.staticTexts["Unshared token: 10 sats"].waitForExistence(timeout: 5))
        XCTAssertTrue(balanceShows(990))

        // Marking it as shared asks first; cancelling keeps it.
        app.staticTexts["Unshared token: 10 sats"].tap()
        XCTAssertTrue(app.staticTexts["Token Created!"].waitForExistence(timeout: 5))
        app.buttons["I've Shared It"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Token Created!"].exists)

        // And it can be taken back.
        app.buttons["Take It Back Into My Wallet"].tap()
        XCTAssertTrue(balanceShows(1000))
        XCTAssertFalse(app.staticTexts["Unshared token: 10 sats"].exists)
    }

    @MainActor
    func testPayShowsTheFeeBeforePayingAndTheResultAfter() {
        app.buttons["Pay"].tap()
        let pay = app.buttons["Pay Invoice"]
        XCTAssertTrue(pay.waitForExistence(timeout: 5))
        XCTAssertFalse(pay.isEnabled)

        // Typed as it will be stored. (The tidying of "LIGHTNING:LNBC…" is a
        // unit test: the field rewrites its text when the prefix is complete,
        // and keys typed during that rewrite can land out of order on a slow
        // simulator.)
        let invoice = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        invoice.tap()
        invoice.typeText("lnbc100n1uitest")

        XCTAssertTrue(app.staticTexts["Amount: 10 sats"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Lightning fee: up to 2 sats"].waitForExistence(timeout: 20))
        XCTAssertTrue(pay.isEnabled)
        pay.tap()

        // 10 paid and 1 of the 2 reserved sats used: the other comes back.
        XCTAssertTrue(balanceShows(989, timeout: 20))
    }

    @MainActor
    func testReceiveRefusesTextThatIsNotAToken() {
        app.buttons["Receive"].tap()
        let claim = app.buttons["Claim Token"]
        XCTAssertTrue(claim.waitForExistence(timeout: 5))
        XCTAssertFalse(claim.isEnabled)

        let input = app.textViews.firstMatch
        input.tap()
        input.typeText("this is not a token")
        claim.tap()

        XCTAssertTrue(app.buttons["Claim Token"].waitForExistence(timeout: 5), "the sheet stays open")
        XCTAssertTrue(balanceShows(1000, timeout: 2) || app.staticTexts["fake.mint: 1000 sats"].exists)
    }

    @MainActor
    func testMintsScreenListsTheMintAndAddsAnother() {
        app.buttons["Settings"].tap()
        let mints = app.buttons["Mints"]
        if !mints.waitForExistence(timeout: 5) || !mints.isHittable { app.swipeUp() }
        mints.tap()

        XCTAssertTrue(app.staticTexts["https://fake.mint"].waitForExistence(timeout: 5))
        let add = app.buttons["Add Mint"]
        XCTAssertFalse(add.isEnabled)

        enter("Second.Mint/", in: app.textFields.firstMatch)
        add.tap()
        // Stored under one spelling, whatever was typed.
        XCTAssertTrue(app.staticTexts["https://second.mint"].waitForExistence(timeout: 10))
    }
}
