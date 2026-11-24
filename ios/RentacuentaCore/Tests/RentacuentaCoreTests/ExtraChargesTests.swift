import Foundation
import Testing

@testable import RentacuentaCore

private func firstValue<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async throws -> T {
  for try await value in stream { return value }
  throw APIError.app(code: "NO_ENCONTRADO")
}

/// "Otros cobros": one-off charges (deposit, water...) next to the rent, never in the score, the
/// strip or the rent's pinned button.
@MainActor
@Suite struct ExtraChargesTests {
  private var today: String { MXDate.string(from: Date()) }
  private var period: String { MXDate.period(of: today) }
  private let mariaPhone = "5587654321"

  // MARK: Wire

  @Test func createAndDeleteSendTheBackendArgs() async throws {
    let transport = RecordingTransport(response: #""c9""#)
    let api = ConvexAPI(transport: transport)
    let id = try await api.createExtraCharge(
      token: "tok",
      charge: NewExtraCharge(leaseId: "l1", category: .water, amountCentavos: 35_000, dueDate: "2026-11-20"))
    #expect(id == "c9")
    _ = try await api.createExtraCharge(
      token: "tok",
      charge: NewExtraCharge(
        leaseId: "l1", category: .other, label: "Pintura", amountCentavos: 150_000, dueDate: "2026-11-30"))
    #expect(
      transport.calls[0].args == [
        "sessionToken": .string("tok"), "leaseId": .string("l1"), "category": .string("water"),
        "amountCentavos": .number(35_000), "dueDate": .string("2026-11-20"),
      ])
    #expect(transport.calls[1].args["label"] == .string("Pintura"))
    #expect(transport.calls.map(\.name) == ["charges:createExtra", "charges:createExtra"])

    let deleting = RecordingTransport(response: "null")
    try await ConvexAPI(transport: deleting).deleteExtraCharge(token: "tok", chargeId: "c9")
    #expect(deleting.calls == [.init(name: "charges:deleteExtra", args: ["sessionToken": .string("tok"), "chargeId": .string("c9")])])
  }

  @Test func chargesDecodeTheirKindAndOlderBackendsReadAsRent() throws {
    let json = #"""
      [{"_id":"c1","period":"2026-11","dueDate":"2026-11-05","amountCentavos":980000,"status":"scheduled"},
       {"_id":"c2","kind":"extra","category":"water","label":"Agua","period":"2026-11","dueDate":"2026-11-20",
        "amountCentavos":35000,"status":"late"}]
      """#
    let charges = try JSONDecoder().decode([LeaseCharge].self, from: Data(json.utf8))
    #expect(charges.map(\.kind) == [.rent, .extra])
    #expect(charges.map(\.title) == ["Noviembre 2026", "Agua"])
    let row = try JSONDecoder().decode(
      ChargeRow.self,
      from: Data(
        #"{"_id":"c2","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana","kind":"extra","label":"Luz","period":"2026-11","dueDate":"2026-11-20","amountCentavos":35000,"status":"scheduled"}"#
          .utf8))
    #expect(row.isExtra && row.title == "Luz")
  }

  @Test func extraReceiptsNameTheConceptInsteadOfTheMonth() throws {
    let receipt = try JSONDecoder().decode(
      Receipt.self,
      from: Data(
        #"{"folio":"RC-7","landlordName":"Roberto","tenantName":"Ana","unitLabel":"Depto 3","kind":"extra","concept":"Depósito en garantía","period":"2025-10","periodLabel":"octubre 2025","amountCentavos":1250000,"paidDate":"2025-10-01","paidVia":"codi","dueDate":"2025-10-01"}"#
          .utf8))
    #expect(receipt.title == "Recibo de pago")
    #expect(receipt.subtitle == "Depto 3 · Depósito en garantía")
    #expect(receipt.lines.contains(ReceiptLine("Concepto", "Depósito en garantía")))
    #expect(!receipt.lines.contains { $0.label == "Mes" })

    let rent = Receipt(
      folio: "RC-1", landlordName: "R", tenantName: "A", unitLabel: "Depto 3", period: "2026-11", amountCentavos: 1,
      paidDate: "2026-11-05", dueDate: "2026-11-05")
    #expect(rent.title == "Recibo de renta" && rent.subtitle == "Depto 3 · Noviembre 2026")
    #expect(rent.lines.contains(ReceiptLine("Mes", "Noviembre 2026")))
  }

  // MARK: Nuevo cobro

  @Test func otherAsksForANameAndTheRestSkipIt() {
    let vm = NewExtraChargeViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)), leaseId: "l", today: today)
    #expect(!vm.canContinue(.category))
    vm.category = .water
    #expect(vm.step(after: .category) == .amount)
    #expect(vm.name == "Agua")
    vm.category = .other
    #expect(vm.step(after: .category) == .label)
    #expect(vm.step(after: .label) == .amount && vm.step(after: .amount) == .dueDate && vm.isLast(.dueDate))
    vm.label = "   "
    #expect(!vm.canContinue(.label))
    vm.label = "  Cambio   de chapa "
    #expect(vm.canContinue(.label) && vm.name == "Cambio de chapa")
    vm.label = String(repeating: "a", count: 25)
    #expect(!vm.canContinue(.label))
    #expect(vm.labelHint == "Máximo 24 caracteres. Llevas 25.")
  }

  @Test func amountAndDueDateFollowTheBackendLimits() {
    let session = makeSession(FakeAPI(seed: .landlordWithLease))
    let vm = NewExtraChargeViewModel(session: session, leaseId: "l", today: "2026-11-24")
    #expect(vm.dueDate == "2026-11-24")
    vm.amountText = "abc"
    #expect(vm.amountHint == "Escribe el monto en pesos, por ejemplo 1500." && !vm.canContinue(.amount))
    vm.amountText = "0"
    #expect(vm.amountHint == "El monto tiene que ser mayor a $0.")
    vm.amountText = "1000001"
    #expect(vm.amountHint != nil && vm.amountCentavos == nil)
    vm.amountText = "350.50"
    #expect(vm.amountCentavos == 35_050 && vm.amountHint == nil)
    #expect(vm.dueDateText == "Vence hoy.")
    vm.dueDate = "2026-11-20"
    #expect(vm.dueDateText == "Venció el 20 nov.")
    vm.dueDate = MXDate.adding(days: 367, to: "2026-11-24")
    #expect(!vm.isDueDateValid)

    let ending = NewExtraChargeViewModel(session: session, leaseId: "l", endDate: "2026-11-15", today: "2026-11-24")
    #expect(ending.dueDate == "2026-11-15" && ending.latestDueDate == "2026-11-15")
  }

  @Test func savingAddsItToOtrosCobrosWithoutTouchingTheRent() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let rental = RentalDetailViewModel(session: session, leaseId: "leases_seed")
    rental.start()
    defer { rental.stop() }
    #expect(await eventually { rental.lease != nil && rental.charges != nil })
    let months = rental.months, summary = rental.summary, due = rental.dueCharge?.id
    #expect(rental.showsExtras && rental.canAddExtra && rental.extras.isEmpty)

    let vm = NewExtraChargeViewModel(session: session, leaseId: "leases_seed", today: rental.today)
    vm.category = .deposit
    vm.amountText = "12500"
    #expect(vm.canSave)
    let id = try #require(await vm.save())

    #expect(await eventually { rental.extras.map(\.id) == [id] })
    #expect(rental.extras[0].title == "Depósito" && rental.extras[0].amountCentavos == 1_250_000)
    #expect(rental.months == months && rental.summary == summary && rental.dueCharge?.id == due)
    #expect(!rental.payments.contains { $0.id == id })
    #expect(RentalDetailViewModel.extraDetail(for: rental.extras[0], today: rental.today) == "Pendiente · vence hoy")
  }

  @Test func savingOnAnEndedRentalExplainsIt() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    api.endLease(id: "leases_seed", endDate: today)
    let vm = NewExtraChargeViewModel(session: session, leaseId: "leases_seed", today: today)
    vm.category = .gas
    vm.amountText = "400"
    #expect(await vm.save() == nil)
    #expect(vm.footerError(for: .dueDate) == "Esta renta ya terminó.")
    #expect(vm.footerError(for: .amount) == nil)
  }

  // MARK: Cobros

  @Test func cobrosCountsThisMonthsExtrasAndNamesThem() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.page != nil && vm.leases != nil })
    let total = vm.totalCentavos
    let segments = vm.segments.count
    _ = try await api.createExtraCharge(
      token: session.token,
      charge: NewExtraCharge(leaseId: "leases_seed", category: .water, amountCentavos: 35_000, dueDate: today))
    #expect(await eventually { vm.rows.count == 2 })
    #expect(vm.totalCentavos == total + 35_000 && vm.segments.count == segments + 1)
    let extra = try #require(vm.dueRows.first { $0.isExtra })
    #expect(vm.detail(for: extra).text == "Agua · Depto 3 · vence hoy")
    #expect(vm.upcomingLeases.isEmpty)

    api.markChargePaid(id: extra.id)
    #expect(await eventually { vm.paidRows.contains { $0.id == extra.id } })
    #expect(vm.paidCentavos >= 35_000)
  }

  @Test func anExtraAloneDoesNotHideAnUpcomingRental() {
    let lease = LeaseItem(id: "l1", unitId: "u", unitLabel: "Depto 3", tenantId: "t", tenantName: "Ana", bankAccountId: "b", rentCentavos: 1, dueDay: 5, startDate: "2026-12-01")
    let vm = CobrosViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.leases = [lease]
    vm.accounts = []
    vm.page = ChargesPage(
      today: "2026-11-24", period: "2026-11",
      rows: [
        ChargeRow(
          id: "c1", leaseId: "l1", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-11", dueDate: "2026-11-28",
          amountCentavos: 1_250_000, status: .scheduled, kind: .extra, label: "Depósito")
      ])
    #expect(vm.upcomingLeases.map(\.id) == ["l1"])
    #expect(vm.detail(for: vm.rows[0]).text == "Depósito · Depto 3 · vence el 28 nov")
  }

  // MARK: Charge detail

  @Test func onlyAnUnpaidExtraWithNoOpenRequestCanBeDeleted() async throws {
    let api = FakeAPI(seed: .landlordWithLease, attemptActivationDelay: nil)
    let session = makeSession(api)
    let extraId = try await api.createExtraCharge(
      token: session.token,
      charge: NewExtraCharge(leaseId: "leases_seed", category: .other, label: "Llaves", amountCentavos: 20_000, dueDate: today))
    let rentId = try #require(try await firstValue(api.charges(token: session.token, period: nil)).rows.first { !$0.isExtra }?.id)

    let rent = ChargeDetailViewModel(session: session, chargeId: rentId)
    rent.start()
    defer { rent.stop() }
    #expect(await eventually { rent.detail != nil })
    #expect(!rent.isExtra && !rent.canDelete)

    let vm = ChargeDetailViewModel(session: session, chargeId: extraId)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail != nil && vm.lease != nil })
    #expect(vm.isExtra && vm.title == "Llaves" && vm.canDelete)
    #expect(vm.paymentTarget?.extraLabel == "Llaves")

    let attempt = try await api.cobrarAhora(token: session.token, chargeId: extraId, kind: .push)
    #expect(await eventually { vm.hasOpenRequest })
    #expect(!vm.canDelete)
    api.endAttempt(id: attempt, status: .expired)
    #expect(await eventually { vm.canDelete })

    #expect(await vm.delete())
    #expect(vm.didDelete)
    let history = try await firstValue(api.leaseCharges(token: session.token, leaseId: "leases_seed"))
    #expect(!history.contains { $0.id == extraId })
  }

  @Test func deleteRefusesWhatMoneyAlreadyReached() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await api.createExtraCharge(
      token: session.token,
      charge: NewExtraCharge(leaseId: "leases_seed", category: .maintenance, amountCentavos: 50_000, dueDate: today))
    api.markChargePaid(id: id)
    await #expect(throws: APIError.app(code: "YA_PAGADO")) {
      try await api.deleteExtraCharge(token: session.token, chargeId: id)
    }
  }

  // MARK: Tenant

  @Test func tenantPaysExtrasFromTheirRowsAndTheRentKeepsThePinnedPagar() async throws {
    let api = FakeAPI(seed: .both)
    let maria = makeSession(api, token: api.makeSession(phone: mariaPhone))
    let roberto = makeSession(api)
    let before = try await firstValue(api.myScore(token: roberto.token))
    let extraId = try await api.createExtraCharge(
      token: maria.token,
      charge: NewExtraCharge(leaseId: "leases_paying", category: .electricity, amountCentavos: 42_000, dueDate: today))

    let vm = InicioViewModel(session: roberto)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.paying != nil && vm.me != nil })
    let rental = try #require(vm.payingRentals.first { $0.leaseId == "leases_paying" })
    #expect(rental.dueCharge?.isExtra == false)
    #expect(rental.dueExtras.map(\.id) == [extraId])
    #expect(vm.status(of: rental).amountCentavos == 980_000)
    let extra = try #require(vm.dueExtras.first)
    #expect(vm.detail(for: extra).text == "Casa Coyoacán · vence hoy")

    let target = PaymentTarget(charge: extra.charge, name: rental.landlordName, unitLabel: rental.unitLabel)
    #expect(target.isExtra)
    let sheet = PaymentSheetViewModel(session: roberto, role: .pay, target: target)
    #expect(sheet.title == "Pagar cobro")
    #expect(sheet.contextLine == "Luz · Casa Coyoacán")
    #expect(sheet.headerAccessibilityLabel.hasPrefix("Luz, Casa Coyoacán"))

    let attemptId = try await api.pagarPush(token: roberto.token, chargeId: extraId)
    try await api.simulatePayment(token: roberto.token, attemptId: attemptId)
    #expect(await eventually { vm.dueExtras.isEmpty })
    let receipt = try await firstValue(api.receipt(token: roberto.token, chargeId: extraId))
    #expect(receipt.title == "Recibo de pago" && receipt.subtitle == "Casa Coyoacán · Luz")

    let after = try await firstValue(api.myScore(token: roberto.token))
    #expect(after.monthsCounted == before.monthsCounted && after.score == before.score)
  }

  @Test func rentalDetailListsExtrasApartFromPagos() async throws {
    let api = FakeAPI(seed: .both)
    let maria = makeSession(api, token: api.makeSession(phone: mariaPhone))
    let roberto = makeSession(api)
    let older = try await api.createExtraCharge(
      token: maria.token,
      charge: NewExtraCharge(
        leaseId: "leases_paying", category: .deposit, amountCentavos: 980_000, dueDate: MXDate.adding(days: -30, to: today)))
    let newer = try await api.createExtraCharge(
      token: maria.token,
      charge: NewExtraCharge(leaseId: "leases_paying", category: .gas, amountCentavos: 30_000, dueDate: today))
    api.markChargePaid(id: older)

    let vm = RentalDetailViewModel(session: roberto, leaseId: "leases_paying", isPaying: true)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.paidRental != nil })
    #expect(vm.extras.map(\.id) == [newer, older])
    #expect(vm.payments.allSatisfy { !$0.isExtra } && vm.payments.count == 6)
    #expect(vm.showsExtras && !vm.canAddExtra)
    #expect(vm.dueCharge?.isExtra == false)
    let due = try #require(vm.extras.first)
    #expect(vm.canRequest(due) && vm.paymentTarget(for: due)?.extraLabel == "Gas")
    #expect(RentalDetailViewModel.hasReceipt(vm.extras[1]))
  }
}
