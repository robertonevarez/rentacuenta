import Foundation
import Testing

@testable import RentacuentaCore

/// Waits for a condition driven by async streams, failing after `timeout`.
@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
  let clock = ContinuousClock()
  let deadline = clock.now.advanced(by: timeout)
  while clock.now < deadline {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return condition()
}

@MainActor
func makeSession(_ api: FakeAPI, token: String? = nil) -> SessionContext {
  SessionContext(api: api, token: token ?? api.makeSession()!, onError: { Messages.forError($0) })
}

@MainActor
@Suite struct LoginViewModelTests {
  @Test func sanitizesInputAndGatesSubmit() {
    let vm = LoginViewModel(api: FakeAPI())
    vm.phone = "55 1234-5678 99"
    vm.pin = "12a3456789"
    #expect(vm.phone == "5512345678")
    #expect(vm.pin == "123456")
    #expect(vm.canSubmit)
    vm.pin = "123"
    #expect(!vm.canSubmit)
  }

  @Test func wrongPinThenLock() async {
    let now = Date(timeIntervalSince1970: 1_795_000_000)
    let vm = LoginViewModel(api: FakeAPI(now: { now }), now: { now })
    vm.phone = FakeAPI.demoPhone
    for attempt in 1...4 {
      vm.pin = "000000"
      #expect(await vm.submit() == nil)
      #expect(vm.errorMessage == (attempt == 4 ? Messages.login(.wrongPin(attemptsLeft: 1)) : "PIN incorrecto. Te quedan \(5 - attempt) intentos."))
      #expect(vm.pin.isEmpty)
    }
    vm.pin = "000000"
    _ = await vm.submit()
    #expect(vm.errorMessage == "Tu cuenta está bloqueada por seguridad. Intenta de nuevo en 15 minutos.")
    vm.pin = FakeAPI.demoPin
    #expect(await vm.submit() == nil)
    #expect(vm.errorMessage?.contains("bloqueada") == true)
  }

  @Test func successAndUnknownPhone() async {
    let vm = LoginViewModel(api: FakeAPI())
    vm.phone = "5500000000"
    vm.pin = "123456"
    #expect(await vm.submit() == nil)
    #expect(vm.errorMessage?.contains("No encontramos") == true)
    vm.phone = FakeAPI.demoPhone
    vm.pin = FakeAPI.demoPin
    let auth = await vm.submit()
    #expect(auth?.user.name == "Roberto Nevárez")
    #expect(vm.errorMessage == nil)
  }
}

@MainActor
@Suite struct SignUpViewModelTests {
  @Test func validation() {
    let vm = SignUpViewModel(api: FakeAPI(seed: .empty))
    vm.name = "  "
    vm.phone = "5511112222"
    vm.pin = "111111"
    vm.pinConfirmation = "111112"
    #expect(vm.pinMismatch)
    #expect(!vm.isPinConfirmed)
    #expect(!vm.canSubmit)
    vm.pinConfirmation = "111111"
    #expect(vm.isPinConfirmed)
    #expect(!vm.isNameValid)
    #expect(!vm.canSubmit)
    vm.name = "Ana"
    #expect(vm.isNameValid)
    #expect(vm.canSubmit)
  }

  @Test func duplicatePhoneAndSuccess() async {
    let vm = SignUpViewModel(api: FakeAPI())
    vm.name = "Otro"
    vm.phone = FakeAPI.demoPhone
    vm.pin = "111111"
    vm.pinConfirmation = "111111"
    #expect(await vm.submit() == nil)
    #expect(vm.errorMessage == "Ese teléfono ya tiene cuenta. Inicia sesión.")
    vm.phone = "5511112222"
    let auth = await vm.submit()
    #expect(auth?.user.phone == "5511112222")
  }
}

@MainActor
@Suite struct AppModelTests {
  @Test func startsSignedOutWithoutToken() {
    let model = AppModel(api: FakeAPI(), store: InMemorySessionStore())
    model.start()
    #expect(model.phase == .signedOut)
  }

  @Test func authenticateSavesTokenAndWatchesMe() async {
    let api = FakeAPI(seed: .landlordWithLease)
    let store = InMemorySessionStore()
    let model = AppModel(api: api, store: store)
    model.start()
    let auth = AuthSuccess(sessionToken: api.makeSession()!, user: UserSummary(id: "x", phone: FakeAPI.demoPhone, name: "R"))
    model.didAuthenticate(auth)
    #expect(model.phase == .signedIn)
    #expect(store.load() == auth.sessionToken)
    #expect(await eventually { model.me?.isLandlord == true })
    #expect(model.mode == .landlord)
  }

  @Test func unauthorizedSignsOut() async {
    let api = FakeAPI()
    let store = InMemorySessionStore(token: api.makeSession())
    let model = AppModel(api: api, store: store)
    model.start()
    #expect(model.phase == .signedIn)
    #expect(await eventually { model.me != nil })
    api.expireAllSessions()
    #expect(await eventually { model.phase == .signedOut })
    #expect(store.load() == nil)
    #expect(model.notice == "Tu sesión terminó. Vuelve a entrar.")
  }

  @Test func staleSavedTokenGoesToLogin() async {
    let model = AppModel(api: FakeAPI(), store: InMemorySessionStore(token: "nope"))
    model.start()
    #expect(await eventually { model.phase == .signedOut })
  }

  @Test func modeSwitchAndLogout() async {
    let api = FakeAPI()
    let store = InMemorySessionStore(token: api.makeSession())
    let model = AppModel(api: api, store: store)
    model.start()
    await model.switchMode(to: .tenant)
    #expect(model.mode == .tenant)
    await model.logOut()
    #expect(model.phase == .signedOut)
    #expect(model.notice == nil)
    #expect(store.load() == nil)
  }

  @Test func initialMode() {
    let user = UserSummary(id: "u", phone: "5512345678", name: "R")
    #expect(AppModel.initialMode(for: MeInfo(user: user, isLandlord: false, isTenant: true)) == .tenant)
    #expect(AppModel.initialMode(for: MeInfo(user: user, isLandlord: true, isTenant: true)) == .landlord)
    #expect(AppModel.initialMode(for: MeInfo(user: user, isLandlord: false, isTenant: false)) == .landlord)
    let tenantLast = UserSummary(id: "u", phone: "5512345678", name: "R", lastMode: .tenant)
    #expect(AppModel.initialMode(for: MeInfo(user: tenantLast, isLandlord: true, isTenant: true)) == .tenant)
  }
}
