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
    #expect(detail(row(.paid, via: "declared"), "2026-11-09").text == "Depto 3 · pagado sin CoDi")
  }

  @Test func failedAccountIsTheOnlyAccountBanner() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.accounts = [account(.pending)]
    #expect(vm.accountProblem == nil)
    vm.accounts = [account(.registerFailed), account(.active)]
    #expect(vm.accountProblem?.status == .registerFailed)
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
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let vm = NewRentalViewModel(session: session, today: MXDate.date(from: "2026-11-19")!)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded && vm.bankAccountId != nil })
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
    #expect(vm.rentHint != nil)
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

private func account(_ status: BankAccountStatus) -> BankAccount {
  BankAccount(
    id: "b", alias: "Cuenta de rentas", holderName: "Roberto", entity: .person, clabe: "012180015826225713",
    status: status)
}

private func lease(start: String) -> LeaseItem {
  LeaseItem(
    id: "l1", unitId: "u", unitLabel: "Casa", tenantId: "t", tenantName: "Ana", bankAccountId: "b",
    rentCentavos: 100, dueDay: 1, startDate: start)
}
