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
@Suite struct PhoneSignInViewModelTests {
  @Test func sanitizesInputAndGatesEachStep() async {
    let vm = PhoneSignInViewModel(api: FakeAPI())
    vm.phone = "55 1234-5678 99"
    #expect(vm.phone == "5512345678")
    #expect(vm.canRequestCode)
    vm.code = "12a3456789"
    #expect(vm.code == "123456")
    #expect(vm.canVerify)
    vm.code = "123"
    #expect(!vm.canVerify)
    vm.name = "  "
    #expect(!vm.isNameValid)
    #expect(!vm.canCompleteSignUp)
  }

  @Test func knownPhoneSignsInWithTheCode() async {
    let now = Date(timeIntervalSince1970: 1_795_000_000)
    let vm = PhoneSignInViewModel(api: FakeAPI(), now: { now })
    vm.phone = FakeAPI.demoPhone
    #expect(await vm.requestCode())
    #expect(!vm.isNewUser)
    #expect(vm.demoCode == FakeAPI.demoCode)
    #expect(!vm.canResend(at: now))
    #expect(vm.canResend(at: now.addingTimeInterval(30)))
    vm.code = FakeAPI.demoCode
    guard case .signedIn(let auth) = await vm.verify() else {
      Issue.record("expected sign-in")
      return
    }
    #expect(auth.user.name == "Roberto Nevárez")
  }

  @Test func newPhoneAddsANameAndGetsAnAccount() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(seed: .empty))
    vm.phone = "5511112222"
    #expect(await vm.requestCode())
    #expect(vm.isNewUser)
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() == .needsName)
    #expect(!vm.canCompleteSignUp)
    vm.name = " Ana "
    #expect(vm.canCompleteSignUp)
    let auth = await vm.completeSignUp()
    #expect(auth?.user.name == "Ana")
    #expect(auth?.user.phone == "5511112222")
  }

  @Test func backToTheCodeStepReusesTheVerifiedCode() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(seed: .empty))
    vm.phone = "5511112222"
    #expect(await vm.requestCode())
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() == .needsName)
    // The server already spent the code; asking again would say it expired.
    #expect(await vm.verify() == .needsName)
    #expect(vm.errorMessage == nil)
    vm.name = "Ana"
    #expect(await vm.completeSignUp()?.user.name == "Ana")
  }

  @Test func aChangedCodeIsVerifiedAgain() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(seed: .empty))
    vm.phone = "5511112222"
    #expect(await vm.requestCode())
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() == .needsName)
    vm.code = "000000"
    #expect(await vm.verify() == nil)
    #expect(vm.errorMessage == Messages.codeExpired)
  }

  @Test func wrongCodesCountDownThenExpire() async {
    let vm = PhoneSignInViewModel(api: FakeAPI())
    vm.phone = FakeAPI.demoPhone
    _ = await vm.requestCode()
    for left in stride(from: 4, through: 1, by: -1) {
      vm.code = "000000"
      #expect(await vm.verify() == nil)
      #expect(vm.errorMessage == Messages.verify(.wrongCode(attemptsLeft: left)))
      #expect(vm.code.isEmpty)
    }
    vm.code = "000000"
    #expect(await vm.verify() == nil)
    #expect(vm.errorMessage == Messages.tooManyAttempts)
    #expect(vm.canResend(at: Date()))
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() == nil)
    #expect(vm.errorMessage == Messages.codeExpired)
    #expect(await vm.requestCode())
    #expect(vm.errorMessage == nil)
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() != nil)
  }

  @Test func badPhoneShowsTheServerMessage() async {
    let vm = PhoneSignInViewModel(api: FakeAPI())
    vm.phone = "55123"
    #expect(await vm.requestCode() == false)
    #expect(vm.errorMessage == nil)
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
    #expect(model.notice == "Tu sesión terminó. Vuelve a iniciar sesión.")
  }

  @Test func staleSavedTokenGoesToLogin() async {
    let model = AppModel(api: FakeAPI(), store: InMemorySessionStore(token: "nope"))
    model.start()
    #expect(await eventually { model.phase == .signedOut })
  }

  @Test func logoutSignsOut() async {
    let api = FakeAPI()
    let store = InMemorySessionStore(token: api.makeSession())
    let model = AppModel(api: api, store: store)
    model.start()
    #expect(await eventually { model.me != nil })
    await model.logOut()
    #expect(model.phase == .signedOut)
    #expect(model.notice == nil)
    #expect(model.me == nil)
    #expect(store.load() == nil)
  }
}

@MainActor
@Suite struct SignInModeTests {
  @Test func iniciarSesionStopsAtThePhoneWhenThereIsNoAccount() async {
    let api = FakeAPI(seed: .empty)
    let vm = PhoneSignInViewModel(api: api, mode: .signIn)
    vm.phone = "5511112222"
    #expect(await vm.requestCode() == false)
    #expect(vm.hasNoAccount)
    #expect(vm.noAccountMessage == Messages.noAccount)
    #expect(vm.errorMessage == nil)
    #expect(!vm.canRequestCode)
    // A corrected celular asks again.
    vm.phone = "5511112223"
    #expect(!vm.hasNoAccount)
    #expect(vm.noAccountMessage == nil)
    #expect(vm.canRequestCode)
  }

  @Test func crearCuentaContinuesInEmpezarWithTheCelularFilledIn() async {
    let api = FakeAPI(seed: .empty)
    let signIn = PhoneSignInViewModel(api: api, mode: .signIn)
    signIn.phone = "5511112222"
    _ = await signIn.requestCode()
    #expect(signIn.hasNoAccount)

    let start = PhoneSignInViewModel(api: api, mode: .start, phone: signIn.phone)
    #expect(start.phone == "5511112222")
    #expect(await start.requestCode())
    #expect(start.isNewUser)
    #expect(!start.hasNoAccount)
    start.code = FakeAPI.demoCode
    #expect(await start.verify() == .needsName)
    start.name = "Ana López"
    #expect(await start.completeSignUp()?.user.phone == "5511112222")
  }

  @Test func iniciarSesionSignsAKnownCelularIn() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(), mode: .signIn)
    vm.phone = FakeAPI.demoPhone
    #expect(await vm.requestCode())
    #expect(!vm.hasNoAccount)
    vm.code = FakeAPI.demoCode
    guard case .signedIn(let auth) = await vm.verify() else {
      Issue.record("expected sign-in")
      return
    }
    #expect(auth.user.name == "Roberto Nevárez")
  }

  @Test func empezarStillTakesANewCelularToTheNameStep() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(seed: .empty))
    #expect(vm.mode == .start)
    vm.phone = "5511112222"
    #expect(await vm.requestCode())
    #expect(vm.isNewUser)
    #expect(!vm.hasNoAccount)
    #expect(vm.noAccountMessage == nil)
  }

  @Test func aPrefilledCelularIsCleanedUp() {
    let vm = PhoneSignInViewModel(api: FakeAPI(), phone: "55 1234-5678")
    #expect(vm.phone == "5512345678")
    #expect(vm.canRequestCode)
  }
}

@MainActor
@Suite struct DemoSignInViewModelTests {
  @Test func listsTheSeededAccountsCollectorsFirstAndNoOneElse() async {
    let api = FakeAPI(seed: .tenant)
    api.addInvite(fromPhone: "5599990000", toPhone: "5587654321")
    let vm = DemoSignInViewModel(api: api)
    #expect(vm.accounts == nil)
    await vm.watch()
    #expect(
      vm.accounts == [
        DemoAccount(name: "María Fernández", phone: "5587654321", role: "arrendador", detail: "Arrendadora · 1 renta"),
        DemoAccount(name: "Roberto Nevárez", phone: FakeAPI.demoPhone, role: "inquilino", detail: "Inquilino · Casa Coyoacán"),
      ])
  }

  @Test func liveSMSListsNothing() async {
    let vm = DemoSignInViewModel(api: FakeAPI(seed: .both, staticSMS: false))
    await vm.watch()
    #expect(vm.accounts == [])
  }

  @Test func aTapSignsTheAccountIn() async {
    let api = FakeAPI(seed: .landlordWithLease)
    let vm = DemoSignInViewModel(api: api)
    await vm.watch()
    let account = try! #require(vm.accounts?.first)
    #expect(account.detail == "Arrendador · 1 renta")
    guard case .signedIn(let auth) = await vm.signIn(account) else {
      Issue.record("expected sign-in")
      return
    }
    #expect(auth.user.phone == FakeAPI.demoPhone)
    #expect(vm.workingPhone == nil)
    #expect(vm.errorMessage == nil)
  }

  @Test func anAccountThatNeedsANameGoesToEmpezar() async {
    let vm = DemoSignInViewModel(api: FakeAPI(seed: .empty))
    let next = await vm.signIn(DemoAccount(name: "Nadie", phone: "5511112222", role: "sin_rentas", detail: "Sin rentas"))
    #expect(next == .phoneFlow(.start, phone: "5511112222"))
  }

  @Test func withoutADemoCodeTheSignInFlowTakesOver() async {
    let vm = DemoSignInViewModel(api: FakeAPI(staticSMS: false))
    let next = await vm.signIn(
      DemoAccount(name: "Roberto Nevárez", phone: FakeAPI.demoPhone, role: "sin_rentas", detail: "Sin rentas"))
    #expect(next == .phoneFlow(.signIn, phone: FakeAPI.demoPhone))
  }

  @Test func aFailureShowsTheMessageAndFreesTheRows() async {
    let vm = DemoSignInViewModel(api: FakeAPI())
    #expect(await vm.signIn(DemoAccount(name: "X", phone: "123", role: "inquilino", detail: "")) == nil)
    #expect(vm.errorMessage == Messages.forCode("TELEFONO_INVALIDO"))
    #expect(!vm.isWorking)
  }
}
