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

  private func logIn(_ app: XCUIApplication, code: String = "123456") {
    app.buttons["welcome.start"].tap()
    type("5512345678", into: app.textFields["signin.phone"])
    app.buttons["signin.phone.next"].tap()
    type(code, into: app.textFields["signin.code"])
  }

  func testSignUpLandsOnEmptyCobros() {
    let app = launch(seed: "empty")
    app.buttons["welcome.start"].tap()
    type("5598765432", into: app.textFields["signin.phone"])
    app.buttons["signin.phone.next"].tap()
    XCTAssertTrue(app.textFields["signin.code"].waitForExistence(timeout: 5))
    type("123456", into: app.textFields["signin.code"])
    type("Ana López", into: app.textFields["signin.name"])
    app.buttons["signin.submit"].tap()

    XCTAssertTrue(app.navigationBars["Cobros"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.buttons["Rentas"].exists)
    XCTAssertTrue(app.tabBars.buttons["Cuenta"].exists)
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "cobros.empty").firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["setup.next"].exists)
    XCTAssertTrue(app.buttons["setup.clabe"].exists)
    XCTAssertTrue(app.buttons["setup.rental"].exists)
  }

  func testWrongCodeShowsAttemptsLeftThenLogsIn() {
    let app = launch()
    logIn(app, code: "000000")
    let error = app.descendants(matching: .any).matching(identifier: "signin.error").firstMatch
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    XCTAssertTrue(error.label.contains("Te quedan 4 intentos"), error.label)

    type("123456", into: app.textFields["signin.code"])
    XCTAssertTrue(app.navigationBars["Cobros"].waitForExistence(timeout: 5))
  }

  func testAddClabeThenFirstRental() {
    let app = launch()
    logIn(app)
    XCTAssertTrue(app.buttons["setup.clabe"].waitForExistence(timeout: 5))

    app.buttons["setup.clabe"].tap()
    type("012180015826225713", into: app.textFields["clabe.number"])
    app.buttons["clabe.number.next"].tap()
    app.buttons["clabe.holder.next"].tap()
    app.buttons["clabe.entity.next"].tap()
    app.buttons["clabe.save"].tap()
    XCTAssertTrue(element(app, containing: "Agrega tu CLABE", "listo").waitForExistence(timeout: 5))

    app.buttons["setup.next"].tap()
    type("Depto 3", into: app.textFields["rental.unitLabel"])
    app.buttons["rental.unitLabel.next"].tap()
    type("Ana López", into: app.textFields["rental.tenantName"])
    app.buttons["rental.tenantName.next"].tap()
    type("5598765432", into: app.textFields["rental.tenantPhone"])
    app.buttons["rental.tenantPhone.next"].tap()
    type("12500", into: app.textFields["rental.rent"])
    XCTAssertTrue(element(app, containing: "$12,500").waitForExistence(timeout: 5))
    app.buttons["rental.rent.next"].tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "rental.firstCharge").firstMatch.waitForExistence(timeout: 5))
    app.buttons["rental.save"].tap()

    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "cobros.summary").firstMatch.waitForExistence(timeout: 5))
    app.tabBars.buttons["Rentas"].tap()
    let row = element(app, containing: "Ana López", "Depto 3", "$12,500")
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "rental.months").firstMatch.waitForExistence(timeout: 5))
  }

  func testSwitchToTenantModeAndLogOut() {
    let app = launch(seed: "landlordWithLease")
    logIn(app)
    XCTAssertTrue(element(app, containing: "Ana López", "$12,500").waitForExistence(timeout: 5))

    app.tabBars.buttons["Cuenta"].tap()
    XCTAssertTrue(element(app, containing: "Cuenta de rentas", "Activa").waitForExistence(timeout: 5))
    let tenantSegment = app.buttons["Inquilino"]
    XCTAssertTrue(tenantSegment.waitForExistence(timeout: 5))
    tenantSegment.tap()
    XCTAssertTrue(app.navigationBars["Mi renta"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.buttons["Historial"].exists)

    app.tabBars.buttons["Cuenta"].tap()
    app.buttons["cuenta.logout"].tap()
    let confirm = app.buttons.matching(identifier: "cuenta.logout.confirm").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.buttons["welcome.start"].waitForExistence(timeout: 5))
  }
}
