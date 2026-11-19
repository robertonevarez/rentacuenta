import XCTest

/// Main flows against the in-memory backend (`-useFakeBackend`), so no network is needed.
final class RentacuentaUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  private func launch(seed: String = "landlord") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-useFakeBackend", "-fakeSeed", seed, "-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX"]
    app.launch()
    return app
  }

  private func type(_ text: String, into element: XCUIElement) {
    XCTAssertTrue(element.waitForExistence(timeout: 5), "missing \(element)")
    element.tap()
    element.typeText(text)
  }

  private func element(_ app: XCUIApplication, containing parts: String...) -> XCUIElement {
    let format = parts.map { _ in "label CONTAINS %@" }.joined(separator: " AND ")
    return app.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: parts)).firstMatch
  }

  private func logIn(_ app: XCUIApplication, pin: String = "123456") {
    app.buttons["welcome.login"].tap()
    type("5512345678", into: app.textFields["login.phone"])
    app.buttons["login.phone.next"].tap()
    type(pin, into: app.secureTextFields["login.pin"])
    app.buttons["login.submit"].tap()
  }

  func testSignUpLandsOnEmptyCobros() {
    let app = launch(seed: "empty")
    app.buttons["welcome.signup"].tap()
    type("Ana López", into: app.textFields["signup.name"])
    app.buttons["signup.name.next"].tap()
    type("5598765432", into: app.textFields["signup.phone"])
    app.buttons["signup.phone.next"].tap()
    type("246810", into: app.secureTextFields["signup.pin"])
    app.buttons["signup.pin.next"].tap()
    type("246810", into: app.secureTextFields["signup.pinConfirmation"])
    app.buttons["signup.submit"].tap()

    XCTAssertTrue(app.navigationBars["Cobros"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "cobros.empty").firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["setup.next"].exists)
    XCTAssertTrue(app.buttons["setup.clabe"].exists)
    XCTAssertTrue(app.buttons["setup.lease"].exists)
  }

  func testWrongPinShowsAttemptsLeftThenLogsIn() {
    let app = launch()
    logIn(app, pin: "000000")
    let error = app.descendants(matching: .any).matching(identifier: "login.error").firstMatch
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    XCTAssertTrue(error.label.contains("Te quedan 4 intentos"), error.label)

    type("123456", into: app.secureTextFields["login.pin"])
    app.buttons["login.submit"].tap()
    XCTAssertTrue(app.navigationBars["Cobros"].waitForExistence(timeout: 5))
  }

  func testAddClabeUnitTenantAndLease() {
    let app = launch()
    logIn(app)
    XCTAssertTrue(app.buttons["setup.clabe"].waitForExistence(timeout: 5))

    app.buttons["setup.clabe"].tap()
    type("012180015826225713", into: app.textFields["clabe.number"])
    app.buttons["clabe.number.next"].tap()
    app.buttons["clabe.holder.next"].tap()
    app.buttons["clabe.entity.next"].tap()
    app.buttons["clabe.save"].tap()
    XCTAssertTrue(element(app, containing: "Cuenta de rentas", "Pendiente").waitForExistence(timeout: 5))
    XCTAssertTrue(element(app, containing: "Cuenta de rentas", "Activa").waitForExistence(timeout: 8))

    app.buttons["setup.unit"].tap()
    type("Depto 3", into: app.textFields["unit.label"])
    app.buttons["unit.label.next"].tap()
    app.buttons["unit.save"].tap()

    XCTAssertTrue(app.buttons["setup.tenant"].waitForExistence(timeout: 5))
    app.buttons["setup.tenant"].tap()
    type("Ana López", into: app.textFields["tenant.name"])
    app.buttons["tenant.name.next"].tap()
    type("5598765432", into: app.textFields["tenant.phone"])
    app.buttons["tenant.save"].tap()

    XCTAssertTrue(app.buttons["setup.lease"].waitForExistence(timeout: 5))
    app.buttons["setup.lease"].tap()
    XCTAssertTrue(app.buttons["lease.unit.next"].waitForExistence(timeout: 5))
    app.buttons["lease.unit.next"].tap()
    app.buttons["lease.tenant.next"].tap()
    type("12500", into: app.textFields["lease.rent"])
    XCTAssertTrue(element(app, containing: "$12,500.00").waitForExistence(timeout: 5))
    app.buttons["lease.rent.next"].tap()
    app.buttons["lease.dueDay.next"].tap()
    app.buttons["lease.start.next"].tap()
    app.buttons["lease.save"].tap()

    let row = element(app, containing: "Ana López", "Depto 3", "$12,500.00", "Pendiente")
    XCTAssertTrue(row.waitForExistence(timeout: 5))
  }

  func testSwitchToTenantModeAndLogOut() {
    let app = launch(seed: "landlordWithLease")
    logIn(app)
    XCTAssertTrue(element(app, containing: "Ana López", "Pendiente").waitForExistence(timeout: 5))

    app.buttons["toolbar.cuenta"].tap()
    let tenantSegment = app.buttons["Inquilino"]
    XCTAssertTrue(tenantSegment.waitForExistence(timeout: 5))
    tenantSegment.tap()
    XCTAssertTrue(app.navigationBars["Mi renta"].waitForExistence(timeout: 5))

    app.buttons["toolbar.cuenta"].tap()
    app.buttons["cuenta.logout"].tap()
    let confirm = app.buttons.matching(identifier: "cuenta.logout.confirm").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 5))
  }
}
