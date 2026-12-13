import Foundation
import Testing

@testable import RentacuentaCore

/// Fixes from docs/review-2026-11-20.md, items 12 to 29.
@MainActor
@Suite struct ReviewFixesTests {
  // MARK: 16, the server's date

  @Test func newRentalWaitsForTheServersDateAndSuggestsItsDay() async throws {
    let api = FakeAPI(now: { MXDate.date(from: "2026-11-19")! }, bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let vm = NewRentalViewModel(session: session, today: MXDate.date(from: "2026-10-02")!)
    #expect(vm.dueDay == 2)
    vm.units = []
    vm.tenants = []
    vm.accounts = []
    #expect(!vm.isLoaded)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.today == "2026-11-19" })
    #expect(vm.dueDay == 19)

    let picked = NewRentalViewModel(session: session, today: MXDate.date(from: "2026-10-02")!)
    picked.dueDay = 7
    picked.start()
    defer { picked.stop() }
    #expect(await eventually { picked.today == "2026-11-19" })
    #expect(picked.dueDay == 7)
  }

  @Test func inviteAndReceivedInviteUseTheServersDate() async {
    let api = FakeAPI(seed: .landlord, now: { MXDate.date(from: "2026-11-19")! })
    let session = makeSession(api)
    let invite = InviteLandlordViewModel(session: session, today: MXDate.date(from: "2026-10-02")!)
    #expect(invite.dueDay == 2)
    invite.start()
    defer { invite.stop() }
    #expect(await eventually { invite.today == "2026-11-19" })
    #expect(invite.dueDay == 19)

    let received = ReceivedInviteViewModel(session: session, inviteId: "none")
    received.start()
    defer { received.stop() }
    #expect(await eventually { received.today == "2026-11-19" })
  }

  // MARK: 15, a CLABE failing mid-flow

  @Test func newRentalNamesTheClabeThatFailedWhileOpen() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let id = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.bankAccountId == id })
    #expect(vm.needsAccountMessage == nil)
    api.setAccountStatus(id: id, status: .error)
    #expect(await eventually { vm.needsAccount })
    #expect(vm.needsAccountMessage == "CoDi® no aceptó la CLABE Rentas •••• 5713.")
  }

  // MARK: 17 and 26, months and payments

  @Test func summaryCountsAMonthOnlyOnceItIsDue() {
    let vm = RentalDetailViewModel(
      session: makeSession(FakeAPI()), leaseId: "l", today: MXDate.date(from: "2026-11-03")!)
    vm.charges = [
      LeaseCharge(id: "nov", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 1, status: .scheduled),
      LeaseCharge(id: "oct", period: "2026-10", dueDate: "2026-10-05", amountCentavos: 1, status: .paid),
    ]
    #expect(vm.summary == "1 de 1 mes pagado")
    vm.today = "2026-11-05"
    #expect(vm.summary == "1 de 2 meses pagados")
    #expect(vm.months.last?.state == .pending)
  }

  @Test func paymentRowsShowThePaidDate() {
    func charge(_ status: ChargeStatus, via: String? = nil, paid: String? = nil) -> LeaseCharge {
      LeaseCharge(
        id: "c", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 1, status: status, paidVia: via, paidDate: paid)
    }
    let detail = RentalDetailViewModel.paymentDetail(for:)
    #expect(detail(charge(.paid, via: "codi", paid: "2026-11-04")) == "Pagado el 4 nov")
    #expect(detail(charge(.paid, via: "declared", paid: "2026-11-06")) == "Pagado el 6 nov · sin CoDi®")
    #expect(detail(charge(.paid, via: "declared")) == "Pagado · sin CoDi®")
    #expect(detail(charge(.late)) == "Atrasado")
    #expect(detail(charge(.scheduled)) == "Pendiente")
  }

  @Test func tuRentaStopsAtTheEndOfTheRental() throws {
    let paid = LeaseCharge(
      id: "nov", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 980_000, status: .paid, paidVia: "codi",
      paidDate: "2026-11-03")
    func rental(end: String?, charges: [LeaseCharge]) -> TenantRental {
      TenantRental(
        leaseId: "l", unitLabel: "Casa", landlordName: "María", rentCentavos: 980_000, dueDay: 5,
        startDate: "2026-01-01", endDate: end, charges: charges)
    }
    #expect(rental(end: nil, charges: [paid]).status(today: "2026-11-19").text == "Pagada el 3 nov · la próxima vence el 5 dic")
    #expect(
      rental(end: "2026-11-30", charges: [paid]).status(today: "2026-11-19").text
        == "Pagada el 3 nov · tu renta termina el 30 nov")
    #expect(rental(end: "2026-12-10", charges: [paid]).status(today: "2026-11-19").text.hasSuffix("vence el 5 dic"))

    let json = #"""
      {"leaseId":"l","unitLabel":"Casa","landlordName":"María","rentCentavos":980000,"dueDay":5,
       "startDate":"2026-01-01","endDate":"2026-11-30","charges":[]}
      """#
    let decoded = try JSONDecoder().decode(TenantRental.self, from: Data(json.utf8))
    #expect(decoded.endDate == "2026-11-30")
  }

  // MARK: 19, only ended rentals

  @Test func onlyEndedRentalsHaveNothingToCollect() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.accounts = [
      BankAccount(
        id: "b", alias: "Rentas", holderName: "R", entity: .person, clabe: CLABE.peyTestClabe, status: .active)
    ]
    func lease(_ status: String) -> LeaseItem {
      LeaseItem(
        id: "l1", unitId: "u", unitLabel: "Casa", tenantId: "t", tenantName: "Ana", bankAccountId: "b",
        rentCentavos: 100, dueDay: 1, startDate: "2026-01-01", status: status)
    }
    vm.leases = [lease("ended")]
    #expect(vm.content == .list)
    #expect(vm.hasNothingToCollect)
    vm.leases = [lease("active")]
    #expect(!vm.hasNothingToCollect)
  }

  // MARK: 20 and 29, logout and the saved session

  @Test func logoutNeverSaysTheSessionEnded() async {
    let api = FakeAPI()
    let token = api.makeSession()
    let store = InMemorySessionStore(token: token)
    let model = AppModel(api: api, store: store)
    model.start()
    #expect(await eventually { model.me != nil })
    await model.logOut()
    #expect(model.phase == .signedOut)
    // A screen still subscribed with the old token hears NO_AUTORIZADO after the server call.
    model.handle(APIError.app(code: APIError.unauthorizedCode), token: token)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(model.notice == nil)
    #expect(store.load() == nil)
  }

  @Test func anOldSessionsErrorDoesNotSignOutTheCurrentOne() async {
    let api = FakeAPI()
    let model = AppModel(api: api, store: InMemorySessionStore(token: api.makeSession()))
    model.start()
    model.handle(APIError.app(code: APIError.unauthorizedCode), token: "fake_session_old")
    #expect(model.phase == .signedIn)
    model.handle(APIError.app(code: APIError.unauthorizedCode), token: model.token)
    #expect(model.phase == .signedOut)
    #expect(model.notice == "Tu sesión terminó. Vuelve a iniciar sesión.")
  }

  @Test func aSessionThatCantBeSavedStillSignsInAndSaysSo() {
    struct FailingStore: SessionStore {
      func load() -> String? { nil }
      func save(_ token: String) throws { throw CocoaError(.fileWriteUnknown) }
      func clear() {}
    }
    let api = FakeAPI()
    let model = AppModel(api: api, store: FailingStore())
    model.start()
    model.didAuthenticate(
      AuthSuccess(sessionToken: api.makeSession()!, user: UserSummary(id: "x", phone: FakeAPI.demoPhone, name: "R")))
    #expect(model.phase == .signedIn)
    #expect(model.sessionWarning == Messages.sessionNotSaved)
  }

  // MARK: 21, sign-in

  @Test func phoneStepSaysWhyItCantSend() {
    let vm = PhoneSignInViewModel(api: FakeAPI())
    #expect(vm.phoneHint == nil)
    vm.phone = "5512"
    #expect(vm.phoneHint == "El celular lleva 10 dígitos. Llevas 4.")
    #expect(!vm.canRequestCode)
    vm.phone = "0512345678"
    #expect(vm.phoneHint == "Los números de México no empiezan con 0 ni 1.")
  }

  @Test func resendConfirmsAndKeepsACodeTypedMeanwhile() async {
    let vm = PhoneSignInViewModel(api: FakeAPI(latency: .milliseconds(150)))
    vm.phone = FakeAPI.demoPhone
    #expect(await vm.requestCode())
    #expect(vm.notice == nil)
    let resend = Task { await vm.requestCode() }
    try? await Task.sleep(for: .milliseconds(50))
    vm.code = FakeAPI.demoCode
    #expect(await resend.value)
    #expect(vm.code == FakeAPI.demoCode)
    #expect(vm.notice == Messages.codeResent)
    vm.clearError()
    #expect(vm.notice == nil)
  }

  @Test func anExpiredSignUpSendsThePersonBackForANewCode() async {
    let api = FakeAPI(seed: .empty)
    let vm = PhoneSignInViewModel(api: api)
    vm.phone = "5511112222"
    #expect(await vm.requestCode())
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() == .needsName)
    api.expireSignupTokens()
    vm.name = "Ana"
    #expect(await vm.completeSignUp() == nil)
    #expect(vm.errorMessage == Messages.signupExpired)
    #expect(!vm.canCompleteSignUp)
    #expect(vm.canResend(at: Date()))
  }

  // MARK: 22, rent hints

  @Test func rentHintsTellZeroFromTooMuch() {
    let max = NewRentalViewModel.maxRentCentavos
    #expect(Messages.rentHint("", max: max) == nil)
    #expect(Messages.rentHint("12500", max: max) == nil)
    #expect(Messages.rentHint("0.50", max: max) == nil)
    #expect(Messages.rentHint("0", max: max) == "La renta tiene que ser mayor a $0.")
    #expect(Messages.rentHint("1000000.01", max: max) == "La renta puede ser de hasta $1,000,000.")
    #expect(Messages.rentHint("doce", max: max) == "Escribe la renta en pesos, por ejemplo 12500.")
    let invite = InviteLandlordViewModel(session: makeSession(FakeAPI()))
    invite.rentText = "0"
    #expect(invite.rentHint == "La renta tiene que ser mayor a $0.")
  }

  // MARK: 27, limits

  @Test func textLimitsCountLikeTheServer() {
    #expect(TextLimit.length("  🏠🏠 ") == 4)
    #expect(TextLimit.fits(String(repeating: "🏠", count: 40), TextLimit.unitLabel))
    #expect(TextLimit.hint(String(repeating: "🏠", count: 41), TextLimit.unitLabel) == "Máximo 80 caracteres. Llevas 82.")
    #expect(TextLimit.hint("Depto 3", TextLimit.unitLabel) == nil)
  }

  @Test func formsCheckTheServersLimits() {
    let session = makeSession(FakeAPI())
    let unit = AddUnitViewModel(session: session)
    unit.label = "Depto 3"
    unit.address = String(repeating: "a", count: 301)
    #expect(!unit.canSave)
    #expect(unit.addressHint == "Máximo 300 caracteres. Llevas 301.")
    unit.address = String(repeating: "a", count: 300)
    #expect(unit.canSave)

    let clabe = AddClabeViewModel(session: session, holderName: String(repeating: "R", count: 256))
    clabe.clabe = CLABE.peyTestClabe
    #expect(!clabe.isHolderValid && clabe.holderHint != nil)
    clabe.holderName = "Roberto"
    clabe.alias = String(repeating: "a", count: 256)
    #expect(!clabe.isAliasValid && !clabe.canSave)

    let tenant = AddTenantViewModel(session: session)
    tenant.name = String(repeating: "a", count: 121)
    #expect(!tenant.isNameValid && tenant.nameHint != nil)

    let signIn = PhoneSignInViewModel(api: FakeAPI())
    signIn.name = String(repeating: "🏠", count: 61)
    #expect(!signIn.isNameValid && signIn.nameHint == "Máximo 120 caracteres. Llevas 122.")
  }

  // MARK: 28, the fake backend follows the real one

  @Test func fakeBackendFollowsTheServersRules() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    func code(_ body: () async throws -> Void) async -> String? {
      do {
        try await body()
        return nil
      } catch {
        return (error as? APIError)?.code
      }
    }
    // Phone rule: normalized, and never starting with 0 or 1.
    #expect(await code { _ = try await api.requestCode(phone: "+52 1 55 1234 5678") } == nil)
    #expect(await code { _ = try await api.createTenant(token: session.token, name: "Ana", phone: "0512345678") }
      == "TELEFONO_INVALIDO")
    // Lengths in UTF-16 units.
    #expect(await code {
      _ = try await api.createUnit(token: session.token, label: String(repeating: "🏠", count: 41), address: nil)
    } == "DATOS_INVALIDOS")
    #expect(await code {
      _ = try await api.createUnit(token: session.token, label: "Casa", address: String(repeating: "a", count: 301))
    } == "DATOS_INVALIDOS")

    // "Registrando", then "En validación".
    let accountId = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    var statuses: [BankAccountStatus] = []
    let watch = Task { @MainActor in
      for try await accounts in api.bankAccounts(token: session.token) {
        if let s = accounts.first?.status, statuses.last != s { statuses.append(s) }
      }
    }
    defer { watch.cancel() }
    #expect(await eventually { statuses.last == .pending })
    #expect(statuses.first == .registering || statuses == [.pending])
    api.setAccountStatus(id: accountId, status: .active)

    // An archived unit leaves the list and can't get a rental.
    let unitId = try await api.createUnit(token: session.token, label: "Bodega", address: nil)
    let tenantId = try await api.createTenant(token: session.token, name: "Ana", phone: "5598765432")
    api.archiveUnit(id: unitId)
    var units: [UnitItem] = []
    for try await list in api.units(token: session.token) {
      units = list
      break
    }
    #expect(!units.contains { $0.id == unitId })
    #expect(await code {
      _ = try await api.createLease(
        token: session.token,
        lease: NewLease(
          unitId: unitId, tenantId: tenantId, bankAccountId: accountId, rentCentavos: 1, dueDay: 5,
          startDate: MXDate.provisionalToday()))
    } == "DATOS_INVALIDOS")
  }
}
