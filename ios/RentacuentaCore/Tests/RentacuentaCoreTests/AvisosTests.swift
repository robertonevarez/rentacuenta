import Foundation
import Testing

@testable import RentacuentaCore

@Suite struct AvisosCopyTests {
  @Test func tokenIsLowercaseHex() {
    #expect(PushToken.hex(Data([0x01, 0xAB, 0xFF, 0x00])) == "01abff00")
    #expect(PushToken.hex(Data(repeating: 0xC4, count: 32)).count == 64)
  }

  @Test func debugBuildsUseTheSandbox() {
    #expect(PushEnvironment.forBuild(debug: true) == .development)
    #expect(PushEnvironment.forBuild(debug: false) == .production)
    #expect(PushEnvironment.development.rawValue == "development")
  }

  @Test func messageFollowsTheRole() {
    let landlord = "Te avisamos cuando un inquilino pague, si una renta se atrasa y un día antes de cada vencimiento."
    let tenant = "Te recordamos un día antes de que venza tu renta y te avisamos de cobros nuevos."
    #expect(Avisos.message(isLandlord: true, isTenant: false) == landlord)
    #expect(Avisos.message(isLandlord: false, isTenant: true) == tenant)
    #expect(Avisos.message(isLandlord: true, isTenant: true) == landlord)
    #expect(Avisos.message(isLandlord: false, isTenant: false) == landlord)
  }

  @Test func cuentaRowStatusAndAction() {
    #expect(Avisos.statusLabel(.authorized) == "Activados")
    #expect(Avisos.statusLabel(.denied) == "Desactivados")
    #expect(Avisos.statusLabel(.notDetermined) == "Desactivados")
    #expect(Avisos.rowAction(for: .notDetermined) == .presentPrompt)
    #expect(Avisos.rowAction(for: .denied) == .openSettings)
    #expect(Avisos.rowAction(for: .authorized) == .openSettings)
  }

  @Test func promptOnlyWhileIOSHasNotAskedAndOncePerInstall() {
    #expect(Avisos.shouldPrompt(status: .notDetermined, alreadyShown: false, suppressed: false))
    #expect(!Avisos.shouldPrompt(status: .notDetermined, alreadyShown: true, suppressed: false))
    #expect(!Avisos.shouldPrompt(status: .denied, alreadyShown: false, suppressed: false))
    #expect(!Avisos.shouldPrompt(status: .authorized, alreadyShown: false, suppressed: false))
    #expect(!Avisos.shouldPrompt(status: .notDetermined, alreadyShown: false, suppressed: true))
  }

  @Test func routeComesFromThePayload() {
    let landlord = PushRoute(userInfo: ["aps": ["alert": "x"], "kind": "payment_received", "chargeId": "c1", "role": "landlord"])
    #expect(landlord == PushRoute(kind: "payment_received", chargeId: "c1", role: "landlord"))
    #expect(landlord?.landlordChargeId == "c1")
    let tenant = PushRoute(userInfo: ["kind": "late", "chargeId": "c2", "role": "tenant"])
    #expect(tenant?.landlordChargeId == nil)
    #expect(PushRoute(userInfo: ["aps": [:]]) == nil)
  }
}

@MainActor
@Suite struct AvisosPromptModelTests {
  private func flag() -> AvisosPromptFlag {
    let defaults = UserDefaults(suiteName: "avisos-\(UUID().uuidString)")!
    return AvisosPromptFlag(defaults: defaults)
  }

  @Test func showsAfterTheDelayOnceAndRemembersIt() async {
    let flag = flag()
    let prompt = AvisosPromptModel(flag: flag, suppressed: false, delay: .milliseconds(20)) { .notDetermined }
    let clock = ContinuousClock()
    let start = clock.now
    #expect(await prompt.isDueAfterDelay())
    #expect(clock.now - start >= .milliseconds(20))
    #expect(!prompt.isPresented)
    prompt.present()
    #expect(prompt.isPresented)
    #expect(flag.wasShown)
    let again = AvisosPromptModel(flag: flag, suppressed: false, delay: .zero) { .notDetermined }
    #expect(await again.isDueAfterDelay() == false)
  }

  @Test func notWhenAlreadyAnsweredOrSuppressed() async {
    for status in [PushAuthorization.denied, .authorized] {
      let prompt = AvisosPromptModel(flag: flag(), suppressed: false, delay: .zero) { status }
      #expect(await prompt.isDueAfterDelay() == false)
    }
    let suppressed = AvisosPromptModel(flag: flag(), suppressed: true, delay: .zero) { .notDetermined }
    #expect(await suppressed.isDueAfterDelay() == false)
  }

  @Test func leavingInicioCancelsIt() async {
    let prompt = AvisosPromptModel(flag: flag(), suppressed: false, delay: .seconds(5)) { .notDetermined }
    let task = Task { await prompt.isDueAfterDelay() }
    task.cancel()
    #expect(await task.value == false)
  }

  @Test func promptDelayIsUnderASecond() {
    #expect(Avisos.promptDelay >= .milliseconds(800) && Avisos.promptDelay <= .seconds(1))
  }
}

@MainActor
@Suite struct PushRegistrationTests {
  private let device = String(repeating: "ab", count: 32)

  @Test func tokenIsRegisteredAfterSignInAndForgottenOnLogout() async {
    let api = FakeAPI(seed: .landlord)
    let store = InMemorySessionStore()
    let model = AppModel(api: api, store: store)
    model.start()
    model.didReceivePushToken(device, environment: .development)
    // Signed out: nothing to register yet.
    #expect(api.pushRegistrations.isEmpty)

    let token = api.makeSession()!
    try? store.save(token)
    let signedIn = AppModel(api: api, store: store)
    signedIn.didReceivePushToken(device, environment: .development)
    signedIn.start()
    #expect(await eventually { api.pushRegistrations[device]?.phone == FakeAPI.demoPhone })
    #expect(api.pushRegistrations[device]?.environment == .development)

    await signedIn.logOut()
    #expect(api.pushRegistrations.isEmpty)
  }

  @Test func aNewTokenIsSentWhileSignedIn() async {
    let api = FakeAPI(seed: .landlord)
    let store = InMemorySessionStore()
    try? store.save(api.makeSession()!)
    let model = AppModel(api: api, store: store)
    model.start()
    model.didReceivePushToken(device, environment: .production)
    #expect(await eventually { api.pushRegistrations[device]?.environment == .production })
    let other = String(repeating: "cd", count: 32)
    model.didReceivePushToken(other, environment: .production)
    #expect(await eventually { api.pushRegistrations[other] != nil })
  }

  @Test func aTappedNotificationWaitsForInicio() {
    let api = FakeAPI(seed: .landlord)
    let store = InMemorySessionStore()
    let route = PushRoute(kind: "payment_received", chargeId: "c1", role: "landlord")
    let signedOut = AppModel(api: api, store: store)
    signedOut.start()
    signedOut.openPush(route)
    #expect(signedOut.pendingPushRoute == nil)
    try? store.save(api.makeSession()!)
    let model = AppModel(api: api, store: store)
    model.start()
    model.openPush(route)
    #expect(model.pendingPushRoute == route)
  }
}
