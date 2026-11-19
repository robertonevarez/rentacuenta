import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct CobrosViewModelTests {
  @Test func emptyLandlordShowsSetupSteps() async {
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
    #expect(steps.map(\.kind) == [.clabe, .unit, .tenant, .lease])
    #expect(steps.allSatisfy { !$0.done })
    #expect(vm.nextStep?.kind == .clabe)

    _ = try? await api.createUnit(token: session.token, label: "Depto 3", address: nil)
    #expect(await eventually {
      if case .setup(let s) = vm.content { return s[1].done }
      return false
    })
  }

  @Test func nextStepSkipsAPendingClabe() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.units = []
    vm.tenants = []
    vm.leases = []
    func account(_ status: BankAccountStatus) -> BankAccount {
      BankAccount(
        id: "b", alias: "Cuenta de rentas", holderName: "Roberto", entity: .person, clabe: "012180015826225713",
        status: status)
    }
    vm.accounts = [account(.error)]
    #expect(vm.nextStep?.kind == .clabe)
    vm.accounts = [account(.pending)]
    #expect(vm.nextStep?.kind == .unit)
    vm.leases = [
      LeaseItem(id: "l1", unitId: "u", unitLabel: "Casa", tenantId: "t", tenantName: "Ana", bankAccountId: "b",
                rentCentavos: 100, dueDay: 1, startDate: "2026-12-01")
    ]
    #expect(vm.nextStep == nil)
  }

  @Test func listWithChargeAndBadge() async {
    let vm = CobrosViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .list })
    #expect(vm.rows.count == 1)
    #expect(vm.rows[0].tenantName == "Ana López")
    #expect(vm.rows[0].badge == "Pendiente")
    #expect(Money.format(centavos: vm.totalCentavos) == "$12,500.00")
    #expect(vm.paidCentavos == 0)
    #expect(vm.upcomingLeases.isEmpty)
    #expect(vm.primaryAccount?.status == .active)
  }

  @Test func upcomingLeasesHaveNoChargeYet() {
    let vm = CobrosViewModel(session: makeSession(FakeAPI()))
    vm.page = ChargesPage(today: "2026-11-17", period: "2026-11", rows: [])
    vm.units = []
    vm.tenants = []
    vm.accounts = []
    vm.leases = [
      LeaseItem(id: "l1", unitId: "u", unitLabel: "Casa", tenantId: "t", tenantName: "Ana", bankAccountId: "b",
                rentCentavos: 100, dueDay: 1, startDate: "2026-12-01")
    ]
    #expect(vm.content == .list)
    #expect(vm.upcomingLeases.map(\.id) == ["l1"])
    #expect(vm.monthTitle == "Noviembre 2026")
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
    #expect(vm.phoneHint == "El teléfono lleva 10 dígitos. Llevas 5.")
    #expect(!vm.canSave)
    vm.phone = "5598765432"
    #expect(vm.phoneHint == nil)
    #expect(await vm.save() != nil)
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == "Ya tienes un inquilino con ese teléfono.")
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

  @Test func addLeaseNeedsEverything() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let today = MXDate.date(from: "2026-11-17")!
    let vm = AddLeaseViewModel(session: session, today: today)
    #expect(vm.dueDay == 17)
    #expect(!vm.isLoaded)
    #expect(vm.missingPrerequisite == "Primero agrega tu CLABE para recibir la renta.")

    vm.accounts = [BankAccount(id: "b0", alias: "Mala", holderName: "R", entity: .person, clabe: "x", status: .registerFailed)]
    #expect(vm.bankAccountId == nil)
    vm.accounts = [BankAccount(id: "b1", alias: "Rentas", holderName: "R", entity: .person, clabe: "x", status: .pending)]
    #expect(vm.bankAccountId == "b1")
    vm.units = [UnitItem(id: "u1", label: "Ocupada", activeLeaseId: "l9")]
    #expect(vm.missingPrerequisite == "Agrega una unidad libre antes de crear el contrato.")
    vm.units.append(UnitItem(id: "u2", label: "Libre"))
    #expect(vm.unitId == "u2")
    vm.tenants = [TenantItem(id: "t1", name: "Ana", phone: "5598765432")]
    #expect(vm.tenantId == "t1")
    #expect(vm.isLoaded)
    #expect(vm.missingPrerequisite == nil)

    vm.rentText = "doce mil"
    #expect(vm.rentHint != nil)
    #expect(!vm.canSave)
    vm.rentText = "12,500"
    vm.dueDay = 5
    let draft = try #require(vm.draft)
    #expect(draft == NewLease(unitId: "u2", tenantId: "t1", bankAccountId: "b1", rentCentavos: 1_250_000, dueDay: 5, startDate: "2026-11-17"))
    vm.dueDay = 32
    #expect(vm.draft == nil)
  }

  @Test func addLeaseEndToEndCreatesCharge() async throws {
    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    _ = try await api.registerBankAccount(
      token: session.token, account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    _ = try await api.createUnit(token: session.token, label: "Depto 3", address: nil)
    _ = try await api.createTenant(token: session.token, name: "Ana López", phone: "5598765432")

    let vm = AddLeaseViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    vm.rentText = "12500"
    #expect(await eventually { vm.canSave })
    #expect(await vm.save() != nil)

    let cobros = CobrosViewModel(session: session)
    cobros.start()
    defer { cobros.stop() }
    #expect(await eventually { cobros.content == .list && cobros.rows.count == 1 })
    #expect(cobros.rows[0].amountCentavos == 1_250_000)
    #expect(await eventually { vm.availableUnits.isEmpty })
  }
}
