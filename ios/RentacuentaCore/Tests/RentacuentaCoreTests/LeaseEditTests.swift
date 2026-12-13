import Foundation
import Testing

@testable import RentacuentaCore

private func firstValue<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async throws -> T {
  for try await value in stream { return value }
  throw APIError.app(code: "NO_ENCONTRADO")
}

/// "Editar renta", "Terminar renta" and the unpaid months of ended rentals in Cobros.
@MainActor
@Suite struct LeaseEditTests {
  private var today: String { MXDate.string(from: Date()) }
  private var period: String { MXDate.period(of: today) }

  // MARK: Wire

  @Test func updateLeaseSendsOnlyWhatChanged() async throws {
    let transport = RecordingTransport(response: "null")
    let api = ConvexAPI(transport: transport)
    try await api.updateLease(token: "tok", leaseId: "l1", changes: LeaseChanges(rentCentavos: 1_300_000))
    try await api.updateLease(token: "tok", leaseId: "l1", changes: LeaseChanges(dueDay: 10, bankAccountId: "b2"))
    try await api.endLease(token: "tok", leaseId: "l1", endDate: "2026-12-31")
    #expect(transport.calls.map(\.name) == ["leases:update", "leases:update", "leases:end"])
    #expect(
      transport.calls[0].args == [
        "sessionToken": .string("tok"), "leaseId": .string("l1"), "rentCentavos": .number(1_300_000),
      ])
    #expect(
      transport.calls[1].args == [
        "sessionToken": .string("tok"), "leaseId": .string("l1"), "dueDay": .number(10), "bankAccountId": .string("b2"),
      ])
    #expect(transport.calls[2].args["endDate"] == .string("2026-12-31"))
  }

  @Test func chargeRowsDecodeLeaseEnded() throws {
    let json = #"""
      {"today":"2026-11-17","period":"2026-11","rows":[],"overdue":[
        {"_id":"c0","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana","period":"2026-10","dueDate":"2026-10-05",
         "amountCentavos":1250000,"status":"scheduled","leaseEnded":true},
        {"_id":"c1","leaseId":"l2","unitLabel":"Casa","tenantName":"Luis","period":"2026-10","dueDate":"2026-10-07",
         "amountCentavos":800000,"status":"late"}]}
      """#
    let page = try JSONDecoder().decode(ChargesPage.self, from: Data(json.utf8))
    #expect(page.overdue.map(\.leaseEnded) == [true, false])
  }

  // MARK: Cobros

  @Test func endedRentalRowsSayTheRentalEnded() {
    let ended = ChargeRow(
      id: "c0", leaseId: "l1", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-10", dueDate: "2026-10-05",
      amountCentavos: 1_250_000, status: .scheduled, leaseEnded: true)
    #expect(
      CobrosViewModel.detail(for: ended, today: "2026-11-17", period: "2026-11")
        == .init(text: "Depto 3 · octubre · renta terminada", isLate: false))
    let current = ChargeRow(
      id: "c1", leaseId: "l1", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-11", dueDate: "2026-11-05",
      amountCentavos: 1_250_000, status: .scheduled, leaseEnded: true)
    #expect(CobrosViewModel.detail(for: current, today: "2026-11-17", period: "2026-11").text == "Depto 3 · renta terminada")
    let paid = ChargeRow(
      id: "c2", leaseId: "l1", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-11", dueDate: "2026-11-05",
      amountCentavos: 1_250_000, status: .paid, paidVia: "codi", paidDate: "2026-11-05", leaseEnded: true)
    #expect(CobrosViewModel.detail(for: paid, today: "2026-11-17", period: "2026-11").text == "Depto 3 · pagó el 5 nov")
  }

  @Test func cobrosKeepsUnpaidMonthsOfAnEndedRentalTheTenantCanPay() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let initial = try await firstValue(api.charges(token: session.token, period: nil))
    let current = try #require(initial.rows.first)
    let history = try await firstValue(api.leaseCharges(token: session.token, leaseId: "leases_seed"))
    let lastMonth = try #require(history.first { $0.period == MXDate.addingMonths(-1, to: period) })
    let twoBack = try #require(history.first { $0.period == MXDate.addingMonths(-2, to: period) })
    api.markChargeUnpaid(id: lastMonth.id)
    api.markChargeUnpaid(id: twoBack.id)

    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.overdueRows.count == 2 })

    // Ended today: this month's charge was due by then, so nothing is dropped and every row stays.
    try await api.endLease(token: session.token, leaseId: "leases_seed", endDate: today)
    #expect(await eventually { vm.overdueRows.allSatisfy { $0.leaseEnded } && vm.rows.first?.leaseEnded == true })
    #expect(vm.overdueRows.map(\.id) == [twoBack.id, lastMonth.id])
    #expect(vm.totalCentavos == current.amountCentavos)
    #expect(vm.detail(for: vm.overdueRows[1]).text == "Depto 3 · \(MXDate.monthName(lastMonth.period)) · renta terminada")
    #expect(vm.detail(for: try #require(vm.rows.first)).text == "Depto 3 · renta terminada")
  }

  @Test func monthsDueAfterTheEndLeaveCobros() async throws {
    let api = FakeAPI(seed: .landlordWithLease, attemptActivationDelay: nil)
    let session = makeSession(api)
    let history = try await firstValue(api.leaseCharges(token: session.token, leaseId: "leases_seed"))
    let lastMonth = try #require(history.first { $0.period == MXDate.addingMonths(-1, to: period) })
    let twoBack = try #require(history.first { $0.period == MXDate.addingMonths(-2, to: period) })
    api.markChargeUnpaid(id: lastMonth.id)
    api.markChargeUnpaid(id: twoBack.id)
    // A request in progress keeps last month's charge, but it falls due after the end date.
    api.addAttempt(chargeId: lastMonth.id)
    try await api.endLease(
      token: session.token, leaseId: "leases_seed", endDate: MXDate.adding(days: 1, to: twoBack.dueDate))

    let page = try await firstValue(api.charges(token: session.token, period: nil))
    #expect(page.overdue.map(\.id) == [twoBack.id])
    #expect(page.rows.isEmpty)
    let left = try await firstValue(api.leaseCharges(token: session.token, leaseId: "leases_seed"))
    #expect(left.contains { $0.id == lastMonth.id })
    #expect(!left.contains { $0.period == period })
  }

  // MARK: Editar renta

  private func seededLease(_ api: FakeAPI, _ session: SessionContext) async throws -> LeaseItem {
    try #require(try await firstValue(api.leases(token: session.token)).first)
  }

  private func loaded(_ vm: EditRentalViewModel) async -> Bool {
    vm.start()
    return await eventually { vm.isLoaded }
  }

  @Test func editRentalSendsTheRentAndMovesThisMonthsCharge() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    #expect(vm.rentText == "12500" && vm.dueDay == lease.dueDay && vm.bankAccountId == lease.bankAccountId)
    #expect(!vm.canSave && vm.currentMonthNote == nil)
    #expect(!vm.asksAccount && vm.isLast(.dueDay))

    vm.rentText = "abc"
    #expect(!vm.canContinue(.rent) && vm.rentHint == "Escribe la renta en pesos, por ejemplo 12500.")
    vm.rentText = "13000"
    #expect(vm.canContinue(.rent) && vm.canSave)
    #expect(vm.changes == LeaseChanges(rentCentavos: 1_300_000))
    let due = MXDate.dueDate(period: period, dueDay: lease.dueDay)
    #expect(
      vm.currentMonthNote == "La renta de \(MXDate.monthName(period)) cambia a $13,000 y vence el \(MXDate.short(due)).")
    #expect(await vm.save())

    let after = try await seededLease(api, session)
    #expect(after.rentCentavos == 1_300_000 && after.dueDay == lease.dueDay)
    let charges = try await firstValue(api.leaseCharges(token: session.token, leaseId: lease.id))
    #expect(charges.first { $0.period == period }?.amountCentavos == 1_300_000)
    #expect(charges.filter { $0.period < period }.allSatisfy { $0.amountCentavos == 1_250_000 })
  }

  @Test func aRequestInProgressKeepsThisMonthsCharge() async throws {
    let api = FakeAPI(seed: .landlordWithLease, attemptActivationDelay: nil)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let current = try #require(try await firstValue(api.charges(token: session.token, period: nil)).rows.first)
    api.addAttempt(chargeId: current.id)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    #expect(await eventually { vm.charges?.first { $0.period == period }?.latestAttempt != nil })
    vm.dueDay = lease.dueDay == 1 ? 2 : 1
    let month = MXDate.monthName(period)
    let next = MXDate.monthName(MXDate.addingMonths(1, to: period))
    #expect(
      vm.currentMonthNote
        == "Hay una solicitud de CoDi® en camino para \(month), así que ese mes no cambia. El cambio aplica desde \(next).")
    #expect(vm.changes == LeaseChanges(dueDay: vm.dueDay))
    #expect(await vm.save())
    let charges = try await firstValue(api.leaseCharges(token: session.token, leaseId: lease.id))
    #expect(charges.first { $0.period == period }?.dueDate == current.dueDate)
    #expect(try await seededLease(api, session).dueDay == vm.dueDay)
  }

  @Test func paidMonthNoteAndCentavosRent() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let current = try #require(try await firstValue(api.charges(token: session.token, period: nil)).rows.first)
    api.markChargePaid(id: current.id)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    #expect(await eventually { vm.charges?.first { $0.period == period }?.status == .paid })
    vm.rentText = "12500.5"
    #expect(vm.rentCentavos == 1_250_050)
    #expect(vm.currentMonthNote?.hasPrefix("La renta de \(MXDate.monthName(period)) ya está pagada y no cambia.") == true)
    #expect(EditRentalViewModel.pesosText(1_250_050) == "12500.50")
    #expect(EditRentalViewModel.pesosText(1) == "0.01")
  }

  @Test func anotherUsableClabeAddsTheAccountQuestion() async throws {
    let api = FakeAPI(seed: .landlordWithLease, bankActivationDelay: nil)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let other = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Nómina", holderName: "R", clabe: "002010077777777771", entity: .person))
    api.setAccountStatus(id: other, status: .active)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    #expect(await eventually { vm.asksAccount })
    #expect(vm.step(after: .dueDay) == .account && vm.isLast(.account) && !vm.isLast(.dueDay))
    #expect(vm.accountChoices.map(\.id).sorted() == [lease.bankAccountId, other].sorted())
    #expect(!vm.canContinue(.account))
    vm.bankAccountId = other
    #expect(vm.changes == LeaseChanges(bankAccountId: other) && vm.currentMonthNote == nil)
    #expect(await vm.save())
    #expect(try await seededLease(api, session).bankAccountId == other)
  }

  @Test func aFailedCurrentClabeStaysAChoice() async throws {
    let api = FakeAPI(seed: .landlordWithLease, bankActivationDelay: nil)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    api.setAccountStatus(id: lease.bankAccountId, status: .error)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    // Nothing else to move it to: no account question, but the rent can still change.
    #expect(await eventually { vm.accounts?.first?.status == .error })
    #expect(!vm.asksAccount && vm.accountChoices.map(\.id) == [lease.bankAccountId])
    vm.rentText = "13000"
    #expect(await vm.save())
  }

  @Test func testClabeErrorGoesToTheRent() async throws {
    let api = FakeAPI(seed: .landlordWithLease, fakePey: false)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let vm = EditRentalViewModel(session: session, lease: lease)
    #expect(await loaded(vm))
    defer { vm.stop() }
    vm.rentText = "13000"
    #expect(await vm.save() == false)
    #expect(vm.errorStep == .rent)
    #expect(vm.footerError(for: .rent) == "La CLABE de prueba solo acepta rentas de $0.01.")
    #expect(vm.footerError(for: .dueDay) == "La CLABE de prueba solo acepta rentas de $0.01. Regresa a la renta.")
    vm.rentText = "0.01"
    #expect(vm.errorMessage == nil)
    #expect(await vm.save())
  }

  @Test func anEndedRentalCantBeEdited() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    api.endLease(id: lease.id, endDate: today)
    await #expect(throws: APIError.app(code: "DATOS_INVALIDOS")) {
      try await api.updateLease(token: session.token, leaseId: lease.id, changes: LeaseChanges(rentCentavos: 100))
    }
    let detail = RentalDetailViewModel(session: session, leaseId: lease.id)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.lease != nil })
    #expect(!detail.canEditLease)
  }

  // MARK: Terminar renta

  @Test func endingTodayEndsNowAndRevokesTheLink() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let detail = RentalDetailViewModel(session: session, leaseId: lease.id)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.canEditLease && detail.tenantLink != nil })

    let vm = EndRentalViewModel(session: session, lease: lease)
    vm.start()
    defer { vm.stop() }
    #expect(vm.endDate == today && vm.endsNow && vm.canSave)
    #expect(vm.dateNote == "La renta termina hoy.")
    #expect(vm.confirmationTitle == "¿Terminar la renta hoy?")
    #expect(
      vm.confirmationMessage
        == "Se quitan los meses sin pagar que vencen después de hoy. Los anteriores tu inquilino todavía los puede pagar. El enlace de tu inquilino deja de funcionar."
    )
    vm.endDate = MXDate.adding(days: -1, to: today)
    #expect(!vm.canSave)
    vm.endDate = today
    #expect(await vm.save())
    #expect(await eventually { detail.lease?.status == "ended" && detail.tenantLink == nil })
    #expect(!detail.canEditLease && detail.lease?.endDate == today)
  }

  @Test func aLaterEndDateKeepsTheRentalRunning() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await seededLease(api, session)
    let vm = EndRentalViewModel(session: session, lease: lease)
    let end = MXDate.dueDate(period: MXDate.addingMonths(2, to: period), dueDay: 1)
    vm.endDate = end
    #expect(!vm.endsNow)
    #expect(vm.dateNote == "La renta sigue activa hasta el \(MXDate.short(end)).")
    #expect(vm.confirmationTitle == "¿Terminar la renta el \(MXDate.short(end))?")
    #expect(!vm.confirmationMessage.contains("enlace"))
    #expect(await vm.save())
    let after = try await seededLease(api, session)
    #expect(after.status == "active" && after.endDate == end)
    #expect(try await firstValue(api.tenantLink(token: session.token, leaseId: lease.id)) != nil)
    // Ending again later starts from the saved date.
    #expect(EndRentalViewModel(session: session, lease: after).endDate == end)
  }
}
