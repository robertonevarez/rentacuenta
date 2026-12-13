import Foundation
import Testing

@testable import RentacuentaCore

/// The app's side of the backend changes in ee6d31f: account failure codes, ended rentals the
/// tenant still sees, payable charges, session renewal and the new error codes.
@MainActor
@Suite struct BackendAdoptionTests {
  // MARK: Decoding

  @Test func bankAccountsDecodeFailureCodeAndActiveLeaseCount() throws {
    let json = #"""
      [{"_id":"b1","alias":"Rentas","holderName":"R","entity":"PERSON","clabe":"012180015826225713",
        "status":"REGISTER_FAILED","failureCode":"SIN_RESPUESTA","activeLeaseCount":2,"isPeyTestAccount":false,
        "mode":"live","createdAt":1},
       {"_id":"b2","alias":"Vieja","holderName":"R","entity":"PERSON","clabe":"012180015826225713",
        "status":"ERROR","failureCode":"ALGO_NUEVO","activeLeaseCount":0.0,"isPeyTestAccount":false,"createdAt":1},
       {"_id":"b3","alias":"Activa","holderName":"R","entity":"BUSINESS","clabe":"012180015826225713",
        "status":"ACTIVE","isPeyTestAccount":true,"createdAt":1}]
      """#
    let accounts = try JSONDecoder().decode([BankAccount].self, from: Data(json.utf8))
    #expect(accounts[0].failure == .noAnswer && accounts[0].activeLeaseCount == 2)
    // A code this version doesn't know reads as a rejection.
    #expect(accounts[1].failure == .rejected && accounts[1].activeLeaseCount == 0)
    #expect(accounts[2].failure == nil && accounts[2].activeLeaseCount == 0 && accounts[2].isPeyTestAccount)
  }

  @Test func tenantRentalsDecodeStatusAndPayable() throws {
    let json = #"""
      [{"leaseId":"l1","unitLabel":"Casa","landlordName":"María","rentCentavos":980000,"dueDay":5,
        "startDate":"2026-01-01","endDate":"2026-11-30","status":"ended","charges":[
          {"_id":"dic","period":"2026-12","dueDate":"2026-12-05","amountCentavos":980000,"status":"late","payable":false},
          {"_id":"nov","period":"2026-11","dueDate":"2026-11-05","amountCentavos":980000,"status":"late","payable":true}]},
       {"leaseId":"l2","unitLabel":"Depto","landlordName":"Ana","rentCentavos":500000,"dueDay":1,
        "startDate":"2026-01-01","charges":[
          {"_id":"x","period":"2026-11","dueDate":"2026-11-01","amountCentavos":500000,"status":"scheduled"}]}]
      """#
    let rentals = try JSONDecoder().decode([TenantRental].self, from: Data(json.utf8))
    #expect(rentals[0].status == "ended" && !rentals[0].isActive)
    #expect(rentals[0].charges.map(\.payable) == [false, true])
    #expect(rentals[0].dueCharge?.id == "nov")
    #expect(rentals[0].endedText == "Terminó el 30 nov")
    // Older backends: no status means active, and every unpaid charge is payable.
    #expect(rentals[1].isActive && rentals[1].charges[0].payable && rentals[1].endedText == nil)
  }

  @Test func meDecodesTheServersDate() throws {
    let json = #"{"user":{"_id":"u1","phone":"5512345678","name":"R"},"isLandlord":false,"isTenant":true,"today":"2026-11-20"}"#
    #expect(try JSONDecoder().decode(MeInfo.self, from: Data(json.utf8)).today == "2026-11-20")
    let old = #"{"user":{"_id":"u1","phone":"5512345678","name":"R"},"isLandlord":false,"isTenant":true}"#
    #expect(try JSONDecoder().decode(MeInfo.self, from: Data(old.utf8)).today == nil)
  }

  // MARK: Account failures and the CLABE alert

  @Test func accountFailuresAreExplainedInSpanish() {
    func account(_ status: BankAccountStatus, _ failure: BankAccountFailure?) -> BankAccount {
      BankAccount(
        id: "b", alias: "Rentas", holderName: "R", entity: .person, clabe: "012180015826225713", status: status,
        failure: failure)
    }
    #expect(account(.error, .rejected).explanation == "CoDi® no aceptó esta CLABE.")
    #expect(account(.registerFailed, .noAnswer).explanation == "No pudimos agregar esta CLABE. Agrégala de nuevo.")
    #expect(account(.error, .testMode).explanation == "Esta CLABE se agregó en modo de prueba. Agrégala de nuevo.")
    #expect(account(.registerFailed, nil).explanation == "CoDi® no aceptó esta CLABE.")
    #expect(account(.pending, nil).explanation == Messages.clabeValidation)
    #expect(account(.error, .rejected).problemMessage == "CoDi® no aceptó la CLABE Rentas •••• 5713.")
    #expect(
      account(.registerFailed, .noAnswer).problemMessage == "No pudimos agregar la CLABE Rentas •••• 5713. Agrégala de nuevo.")
  }

  @Test func alertOnlyForAccountsActiveRentalsPayInto() async throws {
    let api = FakeAPI(seed: .landlordWithLease, bankActivationDelay: nil)
    let session = makeSession(api)
    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .list && vm.accounts?.first?.activeLeaseCount == 1 })
    let leased = try #require(vm.accounts?.first)

    // A new CLABE failing, which no rental uses, is explained in Cuenta but not alerted.
    let spare = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Otra", holderName: "R", clabe: "002010077777777771", entity: .person))
    api.setAccountStatus(id: spare, status: .registerFailed, failure: .noAnswer)
    #expect(await eventually { vm.accounts?.first { $0.id == spare }?.failure == .noAnswer })
    #expect(vm.accountProblem == nil)

    // The account the rental pays into failing is.
    api.setAccountStatus(id: leased.id, status: .error)
    #expect(await eventually { vm.accountProblem?.id == leased.id })
    #expect(vm.accountProblemMessage == "CoDi® no aceptó la CLABE Cuenta de rentas •••• 5713.")

    // Once that rental ends, nothing pays into it any more.
    api.endLease(id: "leases_seed", endDate: MXDate.string(from: Date()))
    #expect(await eventually { vm.accounts?.first { $0.id == leased.id }?.activeLeaseCount == 0 })
    #expect(vm.accountProblem == nil)
  }

  @Test func setupStepUsesTheFailureCode() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.leases = []
    vm.accounts = [
      BankAccount(
        id: "b", alias: "Rentas", holderName: "R", entity: .person, clabe: "012180015826225713",
        status: .registerFailed, failure: .noAnswer)
    ]
    #expect(vm.accountProblem == nil)
    guard case .setup(let steps) = vm.content else {
      Issue.record("expected setup")
      return
    }
    #expect(steps[0].detail == "No pudimos agregar esta CLABE. Agrégala de nuevo.")
  }

  // MARK: Ended rentals and payable charges

  @Test func endedRentalsAreHistoryNotTuRenta() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let inicio = InicioViewModel(session: session)
    let rentas = RentasViewModel(session: session)
    inicio.start()
    rentas.start()
    defer {
      inicio.stop()
      rentas.stop()
    }
    #expect(await eventually { inicio.pays && rentas.payingRentals.count == 1 })
    let today = MXDate.string(from: Date())
    api.endLease(id: "leases_paying", endDate: today)
    #expect(await eventually { !inicio.pays && rentas.endedRentals.count == 1 })
    #expect(inicio.payingRentals.isEmpty)
    #expect(rentas.payingRentals.isEmpty && !rentas.isEmpty)
    let ended = try #require(rentas.endedRentals.first)
    #expect(RentasViewModel.detail(for: ended, today: today) == "Casa Coyoacán · terminó el \(MXDate.short(today))")
    // Nothing left to pay: Inicio offers the start again; the history lives in Rentas and Puntaje.
    #expect(await eventually { inicio.content == .choices })
  }

  @Test func onlyPayableChargesOfferPagar() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let today = MXDate.string(from: Date())
    let period = MXDate.period(of: today)
    // The rental ended the day before this month's charge was due: that charge is no longer payable.
    let rentals = try await firstValue(api.tenantRentals(token: session.token))
    let current = try #require(rentals.first?.charges.first { $0.period == period })
    api.endLease(id: "leases_paying", endDate: MXDate.adding(days: -1, to: current.dueDate))

    let detail = RentalDetailViewModel(session: session, leaseId: "leases_paying", isPaying: true)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.paidRental?.isActive == false })
    let charge = try #require(detail.charges?.first { $0.id == current.id })
    #expect(!charge.payable)
    #expect(!detail.canRequest(charge))
    #expect(detail.dueCharge == nil && detail.paymentTarget(for: charge) == nil)
    await #expect(throws: APIError.app(code: "RENTA_TERMINADA")) {
      _ = try await api.pagarPush(token: session.token, chargeId: current.id)
    }

    // A month due on or before the end date can still be paid after the rental ended.
    api.markChargeUnpaid(id: try #require(detail.charges?.first { $0.period < period }).id)
    #expect(await eventually { detail.dueCharge != nil })
    let due = try #require(detail.dueCharge)
    #expect(due.payable && detail.canRequest(due))
    #expect(detail.paymentTarget(for: due, ownPhone: FakeAPI.demoPhone)?.name == "María Fernández")
  }

  // MARK: Error codes on the step they are about

  @Test func repeatedClabeShowsOnTheClabeStep() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let vm = AddClabeViewModel(session: session, holderName: "Roberto")
    vm.clabe = CLABE.peyTestClabe
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == "Ya agregaste esta CLABE.")
    #expect(vm.errorStep == .clabe)
    #expect(vm.footerError(for: .clabe) == "Ya agregaste esta CLABE.")
    #expect(vm.footerError(for: .alias) == "Ya agregaste esta CLABE. Regresa a la CLABE.")
    #expect(vm.footerError(for: .holder) == nil)
    vm.clabe = "002010077777777771"
    #expect(vm.errorMessage == nil && vm.footerError(for: .alias) == nil)
    #expect(await vm.save() != nil)
  }

  @Test func testClabeRentGoesBackToTheRentOrTheAccount() async throws {
    let api = FakeAPI(bankActivationDelay: nil, fakePey: false)
    let session = makeSession(api)
    let test = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Prueba", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    api.setAccountStatus(id: test, status: .active)
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.bankAccountId == test })
    vm.unitLabel = "Depto 3"
    vm.tenantName = "Ana López"
    vm.tenantPhone = "5598765432"
    vm.rentText = "9000"
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == "La CLABE de prueba solo acepta rentas de $0.01.")
    // One account, so no account question: the rent is what can change.
    #expect(vm.errorStep == .rent)
    #expect(vm.footerError(for: .rent) == "La CLABE de prueba solo acepta rentas de $0.01.")
    #expect(vm.footerError(for: .dueDay) == "La CLABE de prueba solo acepta rentas de $0.01. Regresa a la renta.")

    let real = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Banco", holderName: "R", clabe: "002010077777777771", entity: .person))
    #expect(await eventually { vm.usableAccounts.count == 2 })
    vm.bankAccountId = test
    #expect(await vm.save() == nil)
    #expect(vm.errorStep == .account)
    #expect(vm.footerError(for: .account) == "La CLABE de prueba solo acepta rentas de $0.01.")
    vm.bankAccountId = real
    #expect(vm.errorMessage == nil)
    #expect(await vm.save() != nil)
  }

  @Test func testClabeOnAnInviteShowsUnderTheAccount() async throws {
    let api = FakeAPI(seed: .landlordWithLease, fakePey: false)
    let session = makeSession(api)
    let inviteId = api.addInvite(fromPhone: "5522220002")
    let vm = ReceivedInviteViewModel(session: session, inviteId: inviteId)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.canAccept })
    #expect(await vm.accept() == nil)
    #expect(vm.accountErrorMessage == "La CLABE de prueba solo acepta rentas de $0.01.")
    #expect(vm.otherErrorMessage == nil)
  }

  @Test func newCodesHaveMessages() {
    #expect(Messages.forCode("CLABE_REPETIDA") == "Ya agregaste esta CLABE.")
    #expect(Messages.forCode("CLABE_DE_PRUEBA") == "La CLABE de prueba solo acepta rentas de $0.01.")
  }

  // MARK: Session renewal

  @Test func convexRenewSessionSendsTheTokenAndReadsExpiresAt() async throws {
    let transport = RecordingTransport(response: #"{"expiresAt":1767225600000}"#)
    let expiresAt = try await ConvexAPI(transport: transport).renewSession(token: "tok")
    #expect(expiresAt == Date(timeIntervalSince1970: 1_767_225_600))
    #expect(transport.calls == [.init(name: "auth:renewSession", args: ["sessionToken": .string("tok")])])
  }

  @Test func launchAndForegroundRenewTheSession() async throws {
    let api = FakeAPI()
    let token = try #require(api.makeSession())
    let model = AppModel(api: api, store: InMemorySessionStore(token: token))
    model.start()
    #expect(await eventually { api.renewedTokens == [token] })
    model.didBecomeActive()
    #expect(await eventually { api.renewedTokens == [token, token] })
    #expect(model.phase == .signedIn)
  }

  @Test func renewalSignsOutOnlyADeadSession() async throws {
    let api = FakeAPI()
    let token = try #require(api.makeSession())
    let model = AppModel(api: api, store: InMemorySessionStore(token: token))
    model.start()
    #expect(await eventually { api.renewedTokens.count == 1 })
    api.expireAllSessions()
    #expect(await eventually { model.phase == .signedOut })
    #expect(model.notice == "Tu sesión terminó. Vuelve a iniciar sesión.")

    // Any other failure is ignored: the next launch or foreground tries again.
    let failing = AppModel(
      api: ConvexAPI(transport: FailingMutationTransport()), store: InMemorySessionStore(token: "tok"))
    failing.start()
    failing.didBecomeActive()
    try await Task.sleep(for: .milliseconds(100))
    #expect(failing.phase == .signedIn && failing.notice == nil)
  }

  @Test func signedOutAppDoesNotRenew() {
    let api = FakeAPI()
    let model = AppModel(api: api, store: InMemorySessionStore())
    model.start()
    model.didBecomeActive()
    #expect(api.renewedTokens.isEmpty)
  }
}

private func firstValue<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async throws -> T {
  for try await value in stream { return value }
  throw APIError.app(code: "NO_ENCONTRADO")
}

/// Mutations fail as if the server were down; subscriptions stay open without values.
private final class FailingMutationTransport: BackendTransport, @unchecked Sendable {
  func mutation<T: Decodable & Sendable>(_ name: String, args: WireArgs) async throws -> T {
    throw APIError.server(message: "down")
  }

  func subscribe<T: Decodable & Sendable>(_ name: String, args: WireArgs) -> AsyncThrowingStream<T, Error> {
    AsyncThrowingStream { _ in }
  }
}
