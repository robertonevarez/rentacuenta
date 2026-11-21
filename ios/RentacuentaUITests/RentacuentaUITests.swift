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

  func testSignUpLandsOnChoices() {
    let app = launch(seed: "empty")
    app.buttons["welcome.start"].tap()
    type("5598765432", into: app.textFields["signin.phone"])
    app.buttons["signin.phone.next"].tap()
    XCTAssertTrue(app.textFields["signin.code"].waitForExistence(timeout: 5))
    type("123456", into: app.textFields["signin.code"])
    type("Ana López", into: app.textFields["signin.name"])
    app.buttons["signin.submit"].tap()

    XCTAssertTrue(app.navigationBars["Inicio"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.buttons["Rentas"].exists)
    XCTAssertTrue(app.tabBars.buttons["Cuenta"].exists)
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "inicio.choices").firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["inicio.collect"].exists)
    app.buttons["inicio.pay"].tap()
    XCTAssertTrue(element(app, containing: "¿Cuál es el celular de tu arrendador?").waitForExistence(timeout: 5))
    XCTAssertTrue(app.textFields["invite.phone"].exists)
  }

  func testWrongCodeShowsAttemptsLeftThenLogsIn() {
    let app = launch()
    logIn(app, code: "000000")
    let error = app.descendants(matching: .any).matching(identifier: "signin.error").firstMatch
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    XCTAssertTrue(error.label.contains("Te quedan 4 intentos"), error.label)

    type("123456", into: app.textFields["signin.code"])
    XCTAssertTrue(app.navigationBars["Inicio"].waitForExistence(timeout: 5))
  }

  func testCollectARentFromTheChoices() {
    let app = launch()
    logIn(app)
    XCTAssertTrue(app.buttons["inicio.collect"].waitForExistence(timeout: 5))

    app.buttons["inicio.collect"].tap()
    XCTAssertTrue(app.buttons["rental.addClabe"].waitForExistence(timeout: 5))
    app.buttons["rental.addClabe"].tap()
    type("012180015826225713", into: app.textFields["clabe.number"])
    app.buttons["clabe.number.next"].tap()
    app.buttons["clabe.holder.next"].tap()
    app.buttons["clabe.entity.next"].tap()
    app.buttons["clabe.save"].tap()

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

  func testPayingAndCollectingShareInicio() {
    let app = launch(seed: "both")
    logIn(app)
    let rent = app.descendants(matching: .any).matching(identifier: "inicio.rent").firstMatch
    XCTAssertTrue(rent.waitForExistence(timeout: 5))
    XCTAssertTrue(rent.label.contains("$9,800"), rent.label)
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "cobros.summary").firstMatch.exists)
    XCTAssertTrue(element(app, containing: "Ana López", "$12,500").exists)

    app.tabBars.buttons["Rentas"].tap()
    XCTAssertTrue(element(app, containing: "María Fernández", "Casa Coyoacán").waitForExistence(timeout: 5))
  }

  func testCuentaShowsTheCLABEAndLogsOut() {
    let app = launch(seed: "landlordWithLease")
    logIn(app)
    XCTAssertTrue(element(app, containing: "Ana López", "$12,500").waitForExistence(timeout: 5))

    app.tabBars.buttons["Cuenta"].tap()
    XCTAssertTrue(element(app, containing: "Cuenta de rentas", "Activa").waitForExistence(timeout: 5))
    app.buttons["cuenta.logout"].tap()
    let confirm = app.buttons.matching(identifier: "cuenta.logout.confirm").firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.buttons["welcome.start"].waitForExistence(timeout: 5))
  }

  func testIniciarSesionSignsADemoAccountInWithOneTap() {
    let app = launch(seed: "landlordWithLease")
    app.buttons["welcome.signIn"].tap()
    let account = app.buttons["signin.account.5512345678"]
    XCTAssertTrue(account.waitForExistence(timeout: 5))
    XCTAssertTrue(account.label.contains("Arrendador · 1 renta"), account.label)
    account.tap()
    XCTAssertTrue(element(app, containing: "Ana López", "$12,500").waitForExistence(timeout: 5))
  }

  func testIniciarSesionWithAnUnknownCelularOffersCrearCuenta() {
    let app = launch()
    app.buttons["welcome.signIn"].tap()
    XCTAssertTrue(app.buttons["signin.otherPhone"].waitForExistence(timeout: 5))
    app.buttons["signin.otherPhone"].tap()
    type("5598765432", into: app.textFields["signin.phone"])
    app.buttons["signin.phone.next"].tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "signin.noAccount").firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons["signin.phone.next"].label, "Crear cuenta")
    app.buttons["signin.phone.next"].tap()
    // Empezar opens with the celular already filled in.
    XCTAssertTrue(element(app, containing: "Enviar código").waitForExistence(timeout: 5))
    app.buttons["signin.phone.next"].firstMatch.tap()
    type("123456", into: app.textFields["signin.code"])
    XCTAssertTrue(app.textFields["signin.name"].waitForExistence(timeout: 5))
  }
}
