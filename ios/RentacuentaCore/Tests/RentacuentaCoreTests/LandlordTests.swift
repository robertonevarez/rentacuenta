import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct CobrosViewModelTests {
  @Test func emptyLandlordShowsTwoSetupSteps() async {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let vm = CobrosViewModel(session: session)
    #expect(vm.content == .loading)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content != .loading })
    guard case .setup(let steps) = vm.content else {
      Issue.record("expected setup, got \(vm.content)")
      return
    }
    #expect(steps.map(\.kind) == [.clabe, .rental])
    #expect(steps.map(\.title) == ["Tu CLABE", "Tu primera renta"])
    #expect(steps.map(\.actionTitle) == ["Agregar CLABE", "Nueva renta"])
    #expect(steps.allSatisfy { !$0.done })
    #expect(vm.nextStep?.kind == .clabe)

    _ = try? await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    #expect(await eventually { vm.nextStep?.kind == .rental })
    if case .setup(let s) = vm.content {
      #expect(s[0].done)
      #expect(s[0].detail == Messages.clabeValidation)
    }
  }

  @Test func nextStepSkipsAPendingClabeButNotAFailedOne() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.leases = []
    vm.accounts = [account(.error)]
    #expect(vm.nextStep?.kind == .clabe)
    vm.accounts = [account(.pending)]
    #expect(vm.nextStep?.kind == .rental)
    vm.leases = [lease(start: "2026-12-01")]
    #expect(vm.nextStep == nil)
  }

  @Test func listWithChargeAndHistory() async {
    let vm = CobrosViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .list })
    #expect(vm.rows.count == 1)
    #expect(vm.dueRows.map(\.tenantName) == ["Ana López"])
    #expect(vm.paidRows.isEmpty)
    #expect(Money.short(centavos: vm.totalCentavos) == "$12,500")
    #expect(vm.paidCentavos == 0)
    #expect(vm.segments == [false])
    #expect(vm.upcomingLeases.isEmpty)
    #expect(vm.accountProblem == nil)
  }

  @Test func paymentMovesTheRowToPagado() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let vm = CobrosViewModel(session: makeSession(api))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.dueRows.count == 1 })
    api.markChargePaid(id: try #require(vm.dueRows.first).id)
    #expect(await eventually { vm.paidRows.count == 1 })
    #expect(vm.dueRows.isEmpty)
    #expect(vm.paidCentavos == 1_250_000)
    #expect(vm.segments == [true])
  }

  @Test func rowDetailWording() {
    func row(_ status: ChargeStatus, due: String = "2026-11-05", paid: String? = nil, via: String? = nil) -> ChargeRow {
      ChargeRow(
        id: "c", leaseId: "l", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-11", dueDate: due,
        amountCentavos: 100, status: status, paidVia: via, paidDate: paid)
    }
    let detail = CobrosViewModel.detail(for:today:)
    #expect(detail(row(.scheduled), "2026-11-02") == .init(text: "Depto 3 · vence el 5 nov", isLate: false))
    #expect(detail(row(.sent), "2026-11-05") == .init(text: "Depto 3 · vence hoy", isLate: false))
    #expect(detail(row(.sent), "2026-11-07") == .init(text: "Depto 3 · venció el 5 nov", isLate: false))
    #expect(detail(row(.expired), "2026-11-07") == .init(text: "Depto 3 · venció el 5 nov", isLate: false))
    #expect(detail(row(.late), "2026-11-09") == .init(text: "Depto 3 · 4 días tarde", isLate: true))
    #expect(detail(row(.late, due: "2026-11-08"), "2026-11-09") == .init(text: "Depto 3 · 1 día tarde", isLate: true))
    #expect(detail(row(.paid, paid: "2026-11-04", via: "codi"), "2026-11-09").text == "Depto 3 · pagó el 4 nov")
    #expect(detail(row(.paid, via: "declared"), "2026-11-09").text == "Depto 3 · pagado · sin CoDi")
    #expect(detail(row(.paid, paid: "2026-11-06", via: "declared"), "2026-11-09").text == "Depto 3 · pagó el 6 nov · sin CoDi")
    #expect(
      CobrosViewModel.detail(for: row(.scheduled), today: "2026-11-02", period: "2026-12").text
        == "Depto 3 · noviembre · vence el 5 nov")
  }

  @Test func accountAlertFollowsTheAccountsActiveLeasesUse() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    let old = account(.active, id: "b1", alias: "Vieja")
    let new = account(.registerFailed, id: "b2", alias: "Nueva")

    // A newer CLABE failing doesn't matter while the lease's account works.
    vm.accounts = [new, old]
    vm.leases = [lease(start: "2026-01-01", accountId: "b1", accountStatus: .active)]
    #expect(vm.accountProblem == nil)

    // The lease's own account failing does, even when another one works.
    let oldFailed = account(.error, id: "b1", alias: "Vieja")
    vm.accounts = [account(.active, id: "b2", alias: "Nueva"), oldFailed]
    vm.leases = [lease(start: "2026-01-01", accountId: "b1", accountStatus: .error)]
    #expect(vm.accountProblem?.id == "b1")
    #expect(vm.accountProblemMessage == "CoDi no aceptó la CLABE Vieja •••• 5713.")

    // With only ended leases: an alert only when no account is usable.
    vm.leases = [lease(start: "2026-01-01", accountId: "b1", accountStatus: .error, status: "ended")]
    #expect(vm.accountProblem == nil)
    vm.accounts = [new]
    #expect(vm.accountProblem?.id == "b2")
  }

  @Test func failedClabeDuringSetupIsExplainedInTheStep() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.leases = []
    vm.accounts = [account(.registerFailed)]
    #expect(vm.accountProblem == nil)
    guard case .setup(let steps) = vm.content else {
      Issue.record("expected setup")
      return
    }
    #expect(steps[0].detail == "CoDi no aceptó esta CLABE.")
    #expect(!steps[0].done)
    #expect(vm.nextStep?.actionTitle == "Agregar CLABE")
  }

  @Test func overdueRowsLeadPorCobrarButStayOutOfTheMonthTotal() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    func row(_ id: String, period: String, due: String, _ status: ChargeStatus) -> ChargeRow {
      ChargeRow(
        id: id, leaseId: "l", unitLabel: "Depto 3", tenantName: "Ana", period: period, dueDate: due,
        amountCentavos: 100, status: status)
    }
    vm.accounts = []
    vm.leases = [lease(start: "2026-01-01")]
    vm.page = ChargesPage(
      today: "2026-11-09", period: "2026-11",
      rows: [row("nov", period: "2026-11", due: "2026-11-05", .late), row("paid", period: "2026-11", due: "2026-11-01", .paid)],
      overdue: [row("oct", period: "2026-10", due: "2026-10-05", .late), row("sep", period: "2026-09", due: "2026-09-05", .late)])
    #expect(vm.dueRows.map(\.id) == ["sep", "oct", "nov"])
    #expect(vm.totalCentavos == 200)
    #expect(vm.segments == [true, false])
    #expect(vm.detail(for: vm.dueRows[1]) == .init(text: "Depto 3 · octubre · 35 días tarde", isLate: true))
    #expect(vm.detail(for: vm.dueRows[2]) == .init(text: "Depto 3 · 4 días tarde", isLate: true))
  }

  @Test func lastMonthsUnpaidRentStaysInCobros() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.dueRows.count == 1 })
    var history: [LeaseCharge] = []
    for try await charges in api.leaseCharges(token: session.token, leaseId: "leases_seed") {
      history = charges
      break
    }
    let lastMonth = try #require(history.dropFirst().first)
    api.markChargeUnpaid(id: lastMonth.id)
    #expect(await eventually { vm.dueRows.count == 2 })
    #expect(vm.dueRows.first?.id == lastMonth.id)
    #expect(vm.dueRows.first?.status == .late)
    #expect(vm.detail(for: vm.dueRows[0]).text.contains(MXDate.monthName(lastMonth.period)))
    #expect(vm.totalCentavos == 1_250_000)
    #expect(vm.segments == [false])
  }

  @Test func upcomingLeasesHaveNoChargeYet() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.accounts = []
    vm.leases = [lease(start: "2026-12-01")]
    #expect(vm.content == .list)
    #expect(vm.upcomingLeases.map(\.id) == ["l1"])
    #expect(vm.monthName == "Noviembre")
  }
}

@MainActor
@Suite struct RentalTests {
  @Test func rentasListsRentalsAndFreeUnits() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    _ = try await api.createUnit(token: session.token, label: "Depto 4", address: nil)
    let vm = RentasViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.freeUnits.count == 1 })
    #expect(vm.rentals.map(\.tenantName) == ["Ana López"])
    #expect(vm.rentals[0].tenantPhone == "5598765432")
    #expect(vm.rentals[0].bankAccountAlias == "Cuenta de rentas")
    #expect(vm.freeUnits.map(\.label) == ["Depto 4"])
    #expect(!vm.isEmpty)
    #expect(RentasViewModel.detail(for: lease(start: "2026-12-01"), today: "2026-11-19") == "Casa · empieza el 1 dic")
    #expect(RentasViewModel.detail(for: lease(start: "2026-01-01"), today: "2026-11-19") == "Casa · día 1")
  }

  @Test func detailShowsTwelveMonths() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { !rentas.rentals.isEmpty })
    let vm = RentalDetailViewModel(session: session, leaseId: rentas.rentals[0].id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.charges?.count == 6 && vm.lease != nil })
    #expect(vm.months.count == 12)
    #expect(vm.months.map(\.state) == Array(repeating: .none, count: 6) + Array(repeating: .paid, count: 5) + [.pending])
    #expect(vm.months.last?.period == MXDate.period(of: MXDate.string(from: Date())))
    #expect(vm.summary == "5 de 6 meses pagados")
    #expect(!vm.isGone)
  }

  @Test func monthStates() {
    func charge(_ status: ChargeStatus) -> LeaseCharge {
      LeaseCharge(id: "c", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 1, status: status)
    }
    #expect(RentalDetailViewModel.state(of: nil) == .none)
    #expect(RentalDetailViewModel.state(of: charge(.paid)) == .paid)
    #expect(RentalDetailViewModel.state(of: charge(.expired)) == .pending)
    #expect(RentalDetailViewModel.state(of: charge(.late)) == .late)
    #expect(RentalDetailViewModel.state(of: charge(.sent)) == .pending)
  }

  @Test func newRentalWithEverythingNewSkipsPickers() async throws {
    let api = FakeAPI(now: { MXDate.date(from: "2026-11-19")! }, bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    // The phone says October; the server's date wins once it arrives.
    let vm = NewRentalViewModel(session: session, today: MXDate.date(from: "2026-10-02")!)
    #expect(vm.today == "2026-10-02")
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.bankAccountId != nil && vm.today == "2026-11-19" })
    #expect(vm.firstStep == .unitLabel)
    #expect(vm.step(after: .unitLabel) == .tenantName)
    #expect(vm.step(after: .tenantName) == .tenantPhone)
    #expect(vm.step(after: .tenantPhone) == .rent)
    #expect(vm.step(after: .rent) == .dueDay)
    #expect(vm.isLast(.dueDay))

    vm.unitLabel = "Depto 3"
    vm.tenantName = "Ana López"
    vm.tenantPhone = "+52 1 55 9876 5432"
    #expect(vm.tenantPhone == "5598765432")
    vm.rentText = "12,500"
    vm.dueDay = 5
    #expect(vm.startDate == "2026-12-01")
    #expect(vm.firstChargeText == "El primer cobro es el 5 dic.")
    vm.dueDay = 25
    #expect(vm.startDate == "2026-11-19")
    #expect(vm.firstChargeText == "El primer cobro es el 25 nov.")
    #expect(vm.canContinue(.dueDay))
    #expect(await vm.save() != nil)

    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.rentals.count == 1 })
    #expect(rentas.rentals[0].unitLabel == "Depto 3")
    #expect(rentas.rentals[0].tenantName == "Ana López")
    #expect(rentas.rentals[0].rentCentavos == 1_250_000)
    #expect(rentas.rentals[0].startDate == "2026-11-19")
  }

  @Test func newRentalPicksExistingUnitAndTenant() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Otra", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let unitId = try await api.createUnit(token: session.token, label: "Casa", address: nil)
    let tenantId = try await api.createTenant(token: session.token, name: "Luis", phone: "5511112222")
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded })
    #expect(vm.firstStep == .unit)
    #expect(vm.unitChoice == nil)
    #expect(!vm.canContinue(.unit))
    vm.unitChoice = .existing(unitId)
    #expect(vm.step(after: .unit) == .tenant)
    vm.tenantChoice = .new
    #expect(vm.step(after: .tenant) == .tenantName)
    vm.tenantPhone = "5511112222"
    #expect(vm.phoneHint == "Ya tienes a Luis con ese celular. Regresa y elígelo de la lista.")
    #expect(!vm.canContinue(.tenantPhone))
    vm.tenantChoice = .existing(tenantId)
    #expect(vm.step(after: .tenant) == .rent)
    #expect(vm.step(after: .dueDay) == .account)
    vm.rentText = "doce mil"
    #expect(vm.rentHint == "Escribe la renta en pesos, por ejemplo 12500.")
    #expect(!vm.canSave)
    vm.rentText = "8000"
    #expect(vm.canSave)
    #expect(await vm.save() != nil)
    #expect(await eventually { vm.availableUnits.isEmpty })
  }

  @Test func newRentalKeepsAPreselectedUnitWhileLoading() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let unitId = try await api.createUnit(token: session.token, label: "Casa", address: nil)
    let vm = NewRentalViewModel(session: session)
    vm.unitChoice = .existing(unitId)
    vm.accounts = []
    vm.tenants = []
    #expect(vm.unitChoice == .existing(unitId))
    vm.units = [UnitItem(id: unitId, label: "Casa")]
    #expect(vm.unitChoice == .existing(unitId))
    #expect(vm.tenantChoice == .new)
    vm.units = []
    #expect(vm.unitChoice == .new)
  }

  @Test func newRentalNeedsAUsableAccount() async {
    let vm = NewRentalViewModel(session: makeSession(FakeAPI()))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded })
    #expect(vm.needsAccount)
  }

  @Test func newRentalRejectsTheLandlordsOwnPhone() async {
    let vm = NewRentalViewModel(session: makeSession(FakeAPI()), ownPhone: FakeAPI.demoPhone)
    vm.tenantChoice = .new
    vm.tenantName = "Yo"
    vm.tenantPhone = "+52 55 1234 5678"
    #expect(vm.isOwnPhone)
    #expect(vm.phoneHint == Messages.ownPhone)
    #expect(!vm.canContinue(.tenantPhone))
    vm.tenantPhone = "5598765432"
    #expect(vm.phoneHint == nil)
    #expect(vm.canContinue(.tenantPhone))
  }

  @Test func newRentalRetriesAfterAPartialFailureWithoutDuplicates() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let accountId = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    api.setAccountStatus(id: accountId, status: .active)
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.bankAccountId == accountId && vm.account?.status == .active })
    vm.unitLabel = "Depto 3"
    vm.tenantName = "Ana López"
    vm.tenantPhone = "5598765432"
    vm.rentText = "9000"
    #expect(vm.canSave)

    // The account fails between choosing it and saving: the unit and tenant exist, the lease doesn't.
    api.setAccountStatus(id: accountId, status: .error)
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == Messages.forCode("CUENTA_NO_VALIDA"))
    // One account: no account step, so the pay day (the last step) shows it.
    #expect(vm.errorStep == .dueDay)
    #expect(vm.footerError(for: .dueDay) == Messages.forCode("CUENTA_NO_VALIDA"))
    #expect(await eventually { vm.tenants.count == 1 && vm.units.count == 1 })
    #expect(vm.duplicateTenant == nil)
    #expect(vm.phoneHint == nil)

    api.setAccountStatus(id: accountId, status: .active)
    #expect(await eventually { vm.canSave })
    #expect(await vm.save() != nil)
    #expect(await eventually { vm.tenants.count == 1 && vm.units.count == 1 })
  }

  @Test func newRentalCreatesWhatTheFormSaysAfterAnEdit() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let accountId = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    api.setAccountStatus(id: accountId, status: .active)
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.account?.status == .active })
    vm.unitLabel = "Depto 3"
    vm.tenantName = "Ana López"
    vm.tenantPhone = "5598765432"
    vm.rentText = "9000"
    api.setAccountStatus(id: accountId, status: .error)
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage != nil)

    vm.tenantPhone = "5511112222"
    #expect(vm.errorMessage == nil)
    api.setAccountStatus(id: accountId, status: .active)
    #expect(await eventually { vm.canSave })
    #expect(await vm.save() != nil)

    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.rentals.count == 1 })
    #expect(rentas.rentals[0].tenantPhone == "5511112222")
  }

  @Test func newRentalShowsAServerErrorOnTheStepWhereTheAnswerIsTyped() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    // Without ownPhone the app can't catch the landlord's own celular; the server does.
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.account != nil })
    vm.unitLabel = "Depto 3"
    vm.tenantName = "Yo"
    vm.tenantPhone = FakeAPI.demoPhone
    vm.rentText = "9000"
    #expect(await vm.save() == nil)
    #expect(vm.errorStep == .tenantPhone)
    #expect(vm.footerError(for: .tenantPhone) == Messages.ownPhone)
    #expect(vm.footerError(for: .rent) == nil)
    #expect(vm.footerError(for: .dueDay) == "\(Messages.ownPhone) Regresa al celular de tu inquilino.")
    vm.tenantPhone = "5598765432"
    #expect(vm.errorStep == nil && vm.footerError(for: .dueDay) == nil)
  }

  @Test func newRentalNamesAPropertyThatGotARentalMeanwhile() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let accountId = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let casa = try await api.createUnit(token: session.token, label: "Casa", address: nil)
    _ = try await api.createUnit(token: session.token, label: "Depto 4", address: nil)
    let tenantId = try await api.createTenant(token: session.token, name: "Luis", phone: "5511112222")
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.availableUnits.count == 2 })
    vm.unitChoice = .existing(casa)
    vm.tenantChoice = .existing(tenantId)
    vm.rentText = "9000"
    #expect(vm.canSave)

    _ = try await api.createLease(
      token: session.token,
      lease: NewLease(
        unitId: casa, tenantId: tenantId, bankAccountId: accountId, rentCentavos: 100, dueDay: 5,
        startDate: "2026-11-01"))
    #expect(await eventually { vm.unitChoice == nil })
    #expect(!vm.canSave)
    let message = "Casa ya tiene una renta. Regresa y elige otra propiedad."
    #expect(vm.lostUnitMessage == message)
    #expect(vm.footerError(for: .unit) == message)
    #expect(vm.footerError(for: .dueDay) == message)
    #expect(vm.footerError(for: .rent) == nil)
    vm.unitChoice = .existing(vm.availableUnits[0].id)
    #expect(vm.lostUnitMessage == nil)
  }

  @Test func newRentalPrefersAnActiveAccount() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let active = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Activa", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    api.setAccountStatus(id: active, status: .active)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Nueva", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let vm = NewRentalViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.usableAccounts.count == 2 })
    #expect(vm.usableAccounts.first?.alias == "Nueva")
    #expect(vm.bankAccountId == active)
  }

  @Test func newRentalRentHints() {
    let vm = NewRentalViewModel(session: makeSession(FakeAPI()))
    vm.rentText = "1500,50"
    #expect(vm.rentCentavos == 150_050)
    #expect(vm.rentHint == nil)
    vm.rentText = "0"
    #expect(vm.rentHint == "La renta tiene que ser mayor a $0.")
    vm.rentText = "2000000"
    #expect(vm.rentHint == "La renta puede ser de hasta $1,000,000.")
    vm.rentText = "doce"
    #expect(vm.rentHint == "Escribe la renta en pesos, por ejemplo 12500.")
  }

  @Test func screensUseTheServersDate() async throws {
    let api = FakeAPI(seed: .landlordWithLease, now: { MXDate.date(from: "2026-11-19")! })
    let session = makeSession(api)
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.today == "2026-11-19" })

    let detail = RentalDetailViewModel(session: session, leaseId: "leases_seed", today: MXDate.date(from: "2025-01-10")!)
    #expect(detail.months.last?.period == "2025-01")
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.months.last?.period == "2026-11" })
  }

  @Test func screensClearTheirErrorWhenTheyStartAgain() async {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = SessionContext(api: api, token: "expired", onError: { Messages.forError($0) })
    let accounts = AccountsViewModel(session: session)
    accounts.start()
    #expect(await eventually { accounts.errorMessage != nil })
    accounts.stop()
    accounts.start()
    #expect(accounts.errorMessage == nil)
    accounts.stop()

    let rentas = RentasViewModel(session: session)
    rentas.start()
    #expect(await eventually { rentas.errorMessage != nil })
    rentas.stop()
    rentas.start()
    #expect(rentas.errorMessage == nil)
    rentas.stop()
  }

  @Test func newRentalMeasuresLengthsLikeTheServer() {
    let vm = NewRentalViewModel(session: makeSession(FakeAPI()))
    vm.tenantName = String(repeating: "🏠", count: 61)
    #expect(!vm.isTenantNameValid)
    vm.tenantName = String(repeating: "🏠", count: 60)
    #expect(vm.isTenantNameValid)
    vm.unitLabel = String(repeating: "🏠", count: 41)
    #expect(!vm.isUnitLabelValid)
  }
}

@MainActor
@Suite struct FormViewModelTests {
  @Test func addUnit() async {
    let api = FakeAPI()
    let vm = AddUnitViewModel(session: makeSession(api))
    #expect(!vm.isLabelValid)
    #expect(!vm.canSave)
    vm.label = "  Depto 3 "
    #expect(vm.isLabelValid)
    #expect(vm.canSave)
    #expect(await vm.save() != nil)
  }

  @Test func addTenantValidatesPhoneAndDuplicates() async {
    let api = FakeAPI()
    let vm = AddTenantViewModel(session: makeSession(api))
    #expect(!vm.isNameValid)
    vm.name = "Ana López"
    #expect(vm.isNameValid)
    vm.phone = "55987"
    #expect(vm.phoneHint == "El celular lleva 10 dígitos. Llevas 5.")
    #expect(!vm.canSave)
    vm.phone = "5598765432"
    #expect(vm.phoneHint == nil)
    #expect(await vm.save() != nil)
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == "Ya tienes un inquilino con ese celular.")
  }

  @Test func addTenantRejectsTheLandlordsOwnPhone() async {
    let api = FakeAPI()
    let vm = AddTenantViewModel(session: makeSession(api), ownPhone: FakeAPI.demoPhone)
    vm.name = "Yo"
    vm.phone = FakeAPI.demoPhone
    #expect(vm.phoneHint == Messages.ownPhone)
    #expect(!vm.canSave)

    let unaware = AddTenantViewModel(session: makeSession(api))
    unaware.name = "Yo"
    unaware.phone = FakeAPI.demoPhone
    #expect(await unaware.save() == nil)
    #expect(unaware.errorMessage == Messages.ownPhone)
  }

  @Test func addClabe() async {
    let api = FakeAPI(bankActivationDelay: nil)
    let vm = AddClabeViewModel(session: makeSession(api), holderName: "Roberto")
    vm.clabe = "0121 8001 5826 2257 14"
    #expect(vm.clabe == "012180015826225714")
    #expect(vm.clabeHint == CLABE.message(for: .badCheckDigit))
    #expect(!vm.canSave)
    vm.clabe = CLABE.peyTestClabe
    #expect(vm.clabeHint == nil)
    #expect(vm.isTestClabe)
    #expect(vm.canSave)
    vm.holderName = " "
    #expect(!vm.isHolderValid)
    #expect(!vm.canSave)
    vm.holderName = "Roberto"
    vm.alias = ""
    #expect(!vm.isAliasValid)
    #expect(!vm.canSave)
    vm.alias = "Rentas"
    #expect(await vm.save() != nil)
  }
}

private func account(_ status: BankAccountStatus, id: String = "b", alias: String = "Cuenta de rentas") -> BankAccount {
  BankAccount(
    id: id, alias: alias, holderName: "Roberto", entity: .person, clabe: "012180015826225713", status: status)
}

private func lease(
  start: String, accountId: String = "b", accountStatus: BankAccountStatus? = nil, status: String = "active"
) -> LeaseItem {
  LeaseItem(
    id: "l1", unitId: "u", unitLabel: "Casa", tenantId: "t", tenantName: "Ana", bankAccountId: accountId,
    bankAccountStatus: accountStatus, rentCentavos: 100, dueDay: 1, startDate: start, status: status)
}
