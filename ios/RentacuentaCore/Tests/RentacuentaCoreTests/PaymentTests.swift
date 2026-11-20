import Foundation
import Testing

@testable import RentacuentaCore

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
  try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

@Suite struct PaymentWireTests {
  @Test func meCarriesFakePeyWhenSent() throws {
    let user = #""user":{"_id":"u1","phone":"5512345678","name":"Roberto"},"isLandlord":true,"isTenant":false"#
    #expect(try decode(MeInfo.self, "{\(user),\"pendingInvites\":[],\"fakePey\":true}").fakePey)
    // Older backends send neither field.
    let old = try decode(MeInfo.self, "{\(user)}")
    #expect(!old.fakePey && old.pendingInvites.isEmpty)
  }

  @Test func chargesCarryTheLatestAttempt() throws {
    let charges = try decode(
      [LeaseCharge].self,
      #"[{"_id":"c1","period":"2026-11","dueDate":"2026-11-05","amountCentavos":1250000,"status":"sent","latestAttempt":{"_id":"a1","kind":"push","status":"pending","expiresAt":1795000000000}},{"_id":"c0","period":"2026-10","dueDate":"2026-10-05","amountCentavos":1250000,"status":"paid","latestAttempt":null},{"_id":"c9","period":"2026-09","dueDate":"2026-09-05","amountCentavos":1250000,"status":"paid"}]"#
    )
    let attempt = try #require(charges[0].latestAttempt)
    #expect(attempt.id == "a1" && attempt.kind == "push" && attempt.status == "pending")
    #expect(attempt.expiresAt == Date(timeIntervalSince1970: 1_795_000_000))
    #expect(attempt.isOpen(at: Date(timeIntervalSince1970: 1_794_999_000)))
    #expect(!attempt.isOpen(at: Date(timeIntervalSince1970: 1_795_000_000)))
    #expect(charges[1].latestAttempt == nil && charges[2].latestAttempt == nil)

    let row = try decode(
      ChargeRow.self,
      #"{"_id":"c1","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana","period":"2026-11","dueDate":"2026-11-05","amountCentavos":1250000,"status":"sent","latestAttempt":{"_id":"a1","kind":"qr","status":"created"}}"#
    )
    #expect(row.latestAttempt?.kind == "qr" && row.latestAttempt?.expiresAt == nil)
  }

  @Test func attempt() throws {
    let qr = try decode(
      PaymentAttempt.self,
      #"{"_id":"a1","kind":"qr","status":"pending","qrString":"{\"TYP\":19}","expiresAt":1795000000000.0,"amountCentavos":1.0,"chargeId":"c1","chargeStatus":"sent","tenantName":"Ana López","unitLabel":"Depto 3"}"#
    )
    #expect(qr.kind == .qr && qr.status == .pending && qr.qrString == #"{"TYP":19}"#)
    #expect(qr.amountCentavos == 1 && qr.expiresAt == Date(timeIntervalSince1970: 1_795_000_000))
    #expect(!qr.isPaid)

    let failed = try decode(
      PaymentAttempt.self,
      #"{"_id":"a2","kind":"push","status":"failed","failureCode":"GUARD_ACCOUNT_NOT_ACTIVE","amountCentavos":1250000,"chargeId":"c1","chargeStatus":"late","tenantName":"Ana","unitLabel":"Depto 3"}"#
    )
    #expect(failed.status == .failed && failed.failureCode == "GUARD_ACCOUNT_NOT_ACTIVE")

    // The charge can turn paid before the attempt does.
    let paid = try decode(
      PaymentAttempt.self,
      #"{"_id":"a3","kind":"push","status":"pending","amountCentavos":1,"chargeId":"c1","chargeStatus":"paid","tenantName":"Ana","unitLabel":"Depto 3"}"#
    )
    #expect(paid.isPaid)

    let unknown = try decode(
      PaymentAttempt.self, #"{"_id":"a4","kind":"push","status":"queued","amountCentavos":1,"chargeId":"c1"}"#)
    #expect(unknown.status == .pending && unknown.chargeStatus == nil)
  }

  @Test func receipt() throws {
    let receipt = try decode(
      Receipt.self,
      #"{"folio":"RC-0042","landlordName":"Roberto Nevárez","tenantName":"Ana López","unitLabel":"Depto 3","period":"2026-11","periodLabel":"noviembre 2026","amountCentavos":1250000,"paidAt":1795000000000,"paidDate":"2026-11-20","paidVia":"codi","dueDate":"2026-11-05","daysLate":15,"trackingKey":"MBAN01002611200001","codiFolio":"F123"}"#
    )
    #expect(receipt.daysLate == 15 && receipt.paidAt == Date(timeIntervalSince1970: 1_795_000_000))
    #expect(receipt.lines.map(\.label) == [
      "Folio", "Pagó", "Recibió", "Propiedad", "Mes", "Monto", "Fecha de pago", "Forma de pago", "Clave de rastreo",
      "Folio CoDi",
    ])
    #expect(receipt.lines.map(\.value) == [
      "RC-0042", "Ana López", "Roberto Nevárez", "Depto 3", "Noviembre 2026", "$12,500.00", "20 de noviembre de 2026",
      "Pagado con CoDi", "MBAN01002611200001", "F123",
    ])
    #expect(receipt.fileName == "Recibo-RC-0042.pdf")

    let declared = try decode(
      Receipt.self,
      #"{"folio":"RC/7","landlordName":"R","tenantName":"A","unitLabel":"Casa","period":"2026-01","amountCentavos":980050,"paidDate":"2026-01-03","paidVia":"declared","dueDate":"2026-01-05"}"#
    )
    #expect(declared.methodText == "Pagado sin CoDi")
    #expect(declared.monthText == "Enero 2026")
    #expect(!declared.lines.contains { $0.label == "Clave de rastreo" || $0.label == "Folio CoDi" })
    #expect(declared.lines.first { $0.label == "Monto" }?.value == "$9,800.50")
    #expect(declared.fileName == "Recibo-RC-7.pdf")
  }

  @Test func paymentCallsUseTheContractNames() async throws {
    let transport = RecordingTransport(response: #"{"attemptId":"a1"}"#)
    let api = ConvexAPI(transport: transport)
    #expect(try await api.cobrarAhora(token: "tok", chargeId: "c1", kind: .qr) == "a1")
    #expect(try await api.pagarPush(token: "tok", chargeId: "c1") == "a1")
    _ = api.attempt(token: "tok", attemptId: "a1")
    _ = api.receipt(token: "tok", chargeId: "c1")
    #expect(transport.calls.map(\.name) == [
      "payments:cobrarAhora", "payments:pagarPush", "attempts:get", "receipts:get",
    ])
    #expect(transport.calls[0].args == ["sessionToken": .string("tok"), "chargeId": .string("c1"), "kind": .string("qr")])
    #expect(transport.calls[1].args == ["sessionToken": .string("tok"), "chargeId": .string("c1")])
    #expect(transport.calls[2].args == ["sessionToken": .string("tok"), "attemptId": .string("a1")])

    let null = RecordingTransport(response: "null")
    try await ConvexAPI(transport: null).simulatePayment(token: "tok", attemptId: "a1")
    #expect(null.calls == [.init(name: "devtools:simulatePayment", args: ["sessionToken": .string("tok"), "attemptId": .string("a1")])])
  }
}

@Suite struct PaymentCopyTests {
  @Test func errorCodes() {
    #expect(Messages.forCode("YA_PAGADO") == "Esta renta ya está pagada.")
    #expect(Messages.forCode("SOLICITUD_PENDIENTE") == "Ya hay una solicitud en camino. Espera a que venza.")
    #expect(Messages.forCode("CELULAR_NO_PERMITIDO") == "Por ahora solo se puede cobrar a celulares de prueba.")
    #expect(Messages.forCode("MONTO_NO_PERMITIDO") == "Por ahora solo se pueden cobrar montos de prueba.")
    #expect(Messages.forCode("RENTA_TERMINADA") == "Esta renta ya terminó.")
    #expect(Messages.forCode("CUENTA_NO_VALIDA") != Messages.generic)
    #expect(Messages.forCode("NO_ENCONTRADO") != Messages.generic)
  }

  @Test func attemptFailures() {
    #expect(Messages.attemptFailure("GUARD_ACCOUNT_NOT_ACTIVE") == "CoDi no aceptó esta CLABE.")
    #expect(Messages.attemptFailure("PEY_TIMEOUT") == "CoDi no está disponible. Intenta de nuevo.")
    #expect(Messages.attemptFailure(nil) == "CoDi no está disponible. Intenta de nuevo.")
    #expect(BankAccountStatus.error.explanation == Messages.clabeRejected)
  }

  @Test func longDatesAndClock() {
    #expect(MXDate.long("2026-11-20") == "20 de noviembre de 2026")
    #expect(MXDate.long("2027-01-01") == "1 de enero de 2027")
    #expect(MXDate.long("nope") == "nope")
    #expect(Money.format(centavos: 1_250_000) == "$12,500.00")
    #expect(PaymentSheetViewModel.clock(600) == "10:00")
    #expect(PaymentSheetViewModel.clock(582) == "9:42")
    #expect(PaymentSheetViewModel.clock(5) == "0:05")
  }
}

@MainActor
@Suite struct PaymentSheetViewModelTests {
  /// The seeded lease's current charge, from the landlord's side.
  private func currentCharge(_ session: SessionContext, leaseId: String = "leases_seed") async throws -> LeaseCharge {
    let detail = RentalDetailViewModel(session: session, leaseId: leaseId, isPaying: leaseId == "leases_paying")
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.dueCharge != nil })
    return try #require(detail.dueCharge)
  }

  @Test func collectByPushUntilPaid() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let charge = try await currentCharge(session)
    let vm = PaymentSheetViewModel(
      session: session, role: .collect, target: PaymentTarget(charge: charge, name: "Ana López"), fakePey: true)
    vm.start()
    defer { vm.stop() }
    #expect(vm.phase == .ready)
    #expect(vm.headline(for: .ready) == "¿Cómo quieres cobrar?")
    #expect(!vm.canSimulate(at: Date()))

    await vm.send(.push)
    #expect(vm.method == .push)
    #expect(vm.phase == .sending)
    #expect(vm.headline(for: .sending) == "Enviando la solicitud…")
    #expect(await eventually { vm.phase == .pending })
    #expect(vm.headline(for: .pending) == "Le enviamos la solicitud a Ana.")
    let seconds = try #require(vm.remainingSeconds(at: Date()))
    #expect((590...600).contains(seconds))
    #expect(vm.countdownText(at: Date())?.hasPrefix("Vence en ") == true)
    #expect(vm.canSimulate(at: Date()))
    #expect(vm.qrString == nil)

    await vm.simulate()
    #expect(await eventually { vm.phase == .paid })
    #expect(vm.headline(for: .paid) == "Pagado")
    #expect(vm.detail(for: .paid) == "Ana pagó $12,500.00.")
    #expect(!vm.canSimulate(at: Date()))
  }

  @Test func collectByQRShowsTheCodeAndTurnsPaidWithTheCharge() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let charge = try await currentCharge(session)
    let vm = PaymentSheetViewModel(
      session: session, role: .collect, target: PaymentTarget(charge: charge, name: "Ana López"))
    defer { vm.stop() }
    await vm.send(.qr)
    #expect(vm.headline(for: .sending) == "Preparando el código…")
    #expect(await eventually { vm.phase == .pending && vm.qrString != nil })
    #expect(vm.headline(for: .pending) == "Muéstrale este código. Lo escanea con la app de su banco.")
    // Without fake Pey there is no "Simular pago".
    #expect(!vm.canSimulate(at: Date()))

    // A second QR request reuses the open one.
    let again = try await api.cobrarAhora(token: session.token, chargeId: charge.id, kind: .qr)
    #expect(again == vm.attempt?.id)

    api.markChargePaid(id: charge.id)
    #expect(await eventually { vm.phase == .paid })
  }

  @Test func expiredAndFailedRequestsExplainThemselves() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let charge = try await currentCharge(session)
    let vm = PaymentSheetViewModel(
      session: session, role: .collect, target: PaymentTarget(charge: charge, name: "Ana López"))
    defer { vm.stop() }
    await vm.send(.push)
    #expect(await eventually { vm.phase == .pending })
    let first = try #require(vm.attempt?.id)

    // Past the deadline the sheet says it expired, even before the backend marks it.
    let deadline = try #require(vm.attempt?.expiresAt)
    #expect(vm.phase(at: deadline) == .expired)
    #expect(vm.remainingSeconds(at: deadline.addingTimeInterval(30)) == 0)

    api.endAttempt(id: first, status: .expired)
    #expect(await eventually { vm.phase == .expired })
    #expect(vm.headline(for: .expired) == "La solicitud venció.")
    #expect(vm.detail(for: .expired) == "Ana no la aprobó a tiempo.")
    #expect(vm.retryTitle == "Enviar de nuevo")

    await vm.retry()
    #expect(await eventually { vm.phase == .pending && vm.attempt?.id != first })
    let second = try #require(vm.attempt?.id)
    api.endAttempt(id: second, status: .failed, failureCode: "GUARD_ACCOUNT_NOT_ACTIVE")
    #expect(await eventually { vm.phase == .failed("CoDi no aceptó esta CLABE.") })

    vm.reset()
    #expect(vm.phase == .ready && vm.method == nil)
    await vm.send(.qr)
    #expect(await eventually { vm.phase == .pending })
    api.endAttempt(id: try #require(vm.attempt?.id), status: .failed, failureCode: "PEY_DOWN")
    #expect(await eventually { vm.phase == .failed("CoDi no está disponible. Intenta de nuevo.") })
    #expect(vm.retryTitle == "Mostrar otro código")
  }

  @Test func mutationErrorsStayOnTheChoice() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let charge = try await currentCharge(session)
    _ = try await api.cobrarAhora(token: session.token, chargeId: charge.id, kind: .push)

    // A sheet opened with stale data (no latest attempt) hits the open push.
    let vm = PaymentSheetViewModel(
      session: session, role: .collect, target: PaymentTarget(charge: charge, name: "Ana López"))
    defer { vm.stop() }
    await vm.send(.push)
    #expect(vm.errorMessage == "Ya hay una solicitud en camino. Espera a que venza.")
    #expect(vm.phase == .ready && vm.method == nil)

    api.markChargePaid(id: charge.id)
    await vm.send(.qr)
    #expect(vm.errorMessage == "Esta renta ya está pagada.")
  }

  @Test func reopeningResumesTheOpenRequest() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await api.cobrarAhora(token: session.token, chargeId: try await currentCharge(session).id, kind: .push)
    api.activateAttempt(id: id)
    let charge = try await currentCharge(session)
    #expect(charge.latestAttempt?.id == id)

    let vm = PaymentSheetViewModel(
      session: session, role: .collect, target: PaymentTarget(charge: charge, name: "Ana López"))
    vm.start()
    defer { vm.stop() }
    #expect(vm.method == .push && vm.phase == .sending)
    #expect(await eventually { vm.phase == .pending && vm.attempt?.id == id })

    // An expired one is not resumed.
    let stale = PaymentTarget(
      chargeId: charge.id, amountCentavos: 1, period: charge.period, name: "Ana",
      latestAttempt: AttemptSummary(id: id, kind: "push", status: "pending", expiresAt: Date().addingTimeInterval(-1)))
    let fresh = PaymentSheetViewModel(session: session, role: .collect, target: stale)
    fresh.start()
    #expect(fresh.phase == .ready)
  }

  @Test func tenantPaysWithAPushToTheirOwnCelular() async throws {
    let api = FakeAPI(seed: .both)
    let session = makeSession(api)
    let charge = try await currentCharge(session, leaseId: "leases_paying")
    let vm = PaymentSheetViewModel(
      session: session, role: .pay, target: PaymentTarget(charge: charge, name: "María Fernández", phone: "5512345678"),
      fakePey: true)
    defer { vm.stop() }
    #expect(vm.headline(for: .ready) == "¿Te enviamos la solicitud?")
    await vm.send(.qr)
    #expect(vm.method == .push)
    #expect(await eventually { vm.phase == .pending })
    #expect(vm.headline(for: .pending) == "Abre la app de tu banco para aprobar el pago.")
    #expect(vm.canSimulate(at: Date()))
    await vm.simulate()
    #expect(await eventually { vm.phase == .paid })
    #expect(vm.detail(for: .paid) == "Tu renta de $9,800.00 quedó pagada.")

    // A landlord can't use the tenant's mutation on their own lease, nor the reverse.
    let own = try await currentCharge(session)
    await #expect(throws: APIError.app(code: "NO_ENCONTRADO")) {
      _ = try await api.pagarPush(token: session.token, chargeId: own.id)
    }
  }

  @Test func tenantSheetIgnoresTheLandlordsQR() async throws {
    let api = FakeAPI(seed: .both)
    let session = makeSession(api)
    let charge = try await currentCharge(session, leaseId: "leases_paying")
    let target = PaymentTarget(
      chargeId: charge.id, amountCentavos: charge.amountCentavos, period: charge.period, name: "María",
      latestAttempt: AttemptSummary(id: "x", kind: "qr", status: "pending", expiresAt: Date().addingTimeInterval(60)))
    let vm = PaymentSheetViewModel(session: session, role: .pay, target: target)
    vm.start()
    #expect(vm.phase == .ready)
  }
}

@MainActor
@Suite struct RentalDetailPaymentTests {
  @Test func collectorSeesTheDueChargeAndReceipts() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let vm = RentalDetailViewModel(session: session, leaseId: "leases_seed")
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.lease != nil && vm.dueCharge != nil })
    let due = try #require(vm.dueCharge)
    #expect(vm.dueStatus?.amountCentavos == 1_250_000)
    #expect(vm.dueStatus?.text == "Vence hoy")
    let target = try #require(vm.paymentTarget(for: due))
    #expect(target.name == "Ana López" && target.phone == "5598765432")

    let paid = try #require(vm.charges?.first { $0.status == .paid })
    #expect(vm.paymentTarget(for: paid) == nil)
    let receipt = try #require(await vm.receipt(for: paid))
    #expect(receipt.tenantName == "Ana López" && receipt.landlordName == "Roberto Nevárez")
    #expect(receipt.unitLabel == "Depto 3" && receipt.amountCentavos == 1_250_000)
    #expect(receipt.paidDate == paid.paidDate && receipt.methodText == "Pagado con CoDi")
    #expect(vm.receiptLoadingId == nil)

    // An unpaid month has no receipt.
    #expect(await vm.receipt(for: due) == nil)
  }

  @Test func payerTargetsTheLandlordWithTheirOwnCelular() async throws {
    let api = FakeAPI(seed: .both)
    let session = makeSession(api)
    let vm = RentalDetailViewModel(session: session, leaseId: "leases_paying", isPaying: true)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.dueCharge != nil })
    let due = try #require(vm.dueCharge)
    let target = try #require(vm.paymentTarget(for: due, ownPhone: "5512345678"))
    #expect(target.name == "María Fernández" && target.phone == "5512345678")

    api.markChargePaid(id: target.chargeId)
    #expect(await eventually { vm.dueCharge == nil })
    let paid = try #require(vm.charges?.first)
    let receipt = try #require(await vm.receipt(for: paid))
    #expect(receipt.tenantName == "Roberto Nevárez" && receipt.landlordName == "María Fernández")
  }

  @Test func tuRentaLeadsWithTheEarliestUnpaidCharge() {
    let rental = TenantRental(
      leaseId: "l", unitLabel: "Casa", landlordName: "María", rentCentavos: 980_000, dueDay: 5, startDate: "2026-01-01",
      charges: [
        LeaseCharge(id: "nov", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 980_000, status: .scheduled),
        LeaseCharge(id: "oct", period: "2026-10", dueDate: "2026-10-05", amountCentavos: 980_000, status: .late),
      ])
    #expect(rental.dueCharge?.id == "oct")
    #expect(rental.status(today: "2026-11-02").text == "28 días tarde")
  }
}
