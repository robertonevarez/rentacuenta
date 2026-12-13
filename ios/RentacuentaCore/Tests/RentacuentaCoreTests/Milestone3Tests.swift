import Foundation
import Testing

@testable import RentacuentaCore

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
  try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

/// The shapes of docs/architecture.md section 8, "Milestone 3 API shapes (as built)".
@Suite struct Milestone3DecodingTests {
  @Test func scoreMine() throws {
    let score = try decode(
      MyScore.self,
      #"""
      {"today":"2026-11-21","hasRentals":true,"score":79.8,"tier":"Bueno","monthsCounted":12.0,"onTimeMonths":11,
      "streakMonths":11,"totalDaysLate":4,"components":[
      {"key":"onTime","label":"Pagos a tiempo","points":36.7,"maxPoints":40,"explanation":"11 de 12 meses pagados a tiempo, a más tardar 3 días después de la fecha de pago."},
      {"key":"history","label":"Historial","points":15,"maxPoints":30,"explanation":"12 meses de historial; cuentan hasta 24."},
      {"key":"streak","label":"Racha actual","points":18.3,"maxPoints":20,"explanation":"11 meses seguidos a tiempo; cuentan hasta 12."},
      {"key":"avgLate","label":"Días de atraso","points":9.8,"maxPoints":10,"explanation":"En promedio, 0.3 días de atraso por mes. Con 0 días son 10 puntos; con 15 o más, 0."}],
      "months":[
      {"period":"2026-11","periodLabel":"noviembre 2026","dueDate":"2026-11-01","paidDate":"2026-11-01","paid":true,"onTime":true,"daysLate":0,"amountCentavos":1250000},
      {"period":"2025-12","periodLabel":"diciembre 2025","dueDate":"2025-12-01","paidDate":"2025-12-05","paid":true,"onTime":false,"daysLate":4.0,"amountCentavos":1250000.0},
      {"period":"2025-11","periodLabel":"noviembre 2025","dueDate":"2025-11-01","paid":false,"onTime":false,"daysLate":15,"amountCentavos":1250000}]}
      """#)
    #expect(score.scoreText == "79.8")
    #expect(score.tier == "Bueno")
    #expect(score.monthsCounted == 12 && score.onTimeMonths == 11 && score.streakMonths == 11 && score.totalDaysLate == 4)
    #expect(score.components.map(\.key) == ["onTime", "history", "streak", "avgLate"])
    #expect(score.components.map(\.pointsText) == ["36.7 de 40", "15 de 30", "18.3 de 20", "9.8 de 10"])
    #expect(score.months[0].title == "Noviembre 2026")
    #expect(score.months[0].statusText == "Pagado el 1 nov · a tiempo")
    #expect(score.months[1].statusText == "Pagado el 5 dic · 4 días tarde")
    #expect(score.months[2].paidDate == nil)
    #expect(score.months[2].statusText == "Sin pagar · cuenta como 15 días tarde")
    #expect(score.monthsText == "12 meses contados")

    let empty = try decode(
      MyScore.self,
      #"{"today":"2026-11-21","hasRentals":false,"score":null,"tier":"En construcción","monthsCounted":0,"onTimeMonths":0,"streakMonths":0,"totalDaysLate":0,"components":[],"months":[]}"#
    )
    #expect(empty.score == nil && empty.scoreText == nil && !empty.hasRentals && empty.components.isEmpty)
  }

  @Test func shareLinks() throws {
    let consent = try decode(ShareConsent.self, #"{"version":"2026-11-21","text":"Autorizo que quien tenga este enlace…"}"#)
    #expect(consent.version == "2026-11-21")

    let created = try decode(
      ShareLinkCreated.self,
      #"{"shareLinkId":"s1","token":"abcdefghijklmnopqrstuv","url":"https://rentacuenta.com/r/abcdefghijklmnopqrstuv","expiresAt":1766448000000}"#
    )
    #expect(created.url.hasSuffix("/r/abcdefghijklmnopqrstuv"))
    #expect(created.expiresAt == Date(timeIntervalSince1970: 1_766_448_000))

    let links = try decode(
      [ShareLinkItem].self,
      #"""
      [{"_id":"s2","label":"Banco Azteca","token":"t2","url":"https://rentacuenta.com/r/t2","status":"active","createdAt":1763704800000,"expiresAt":1766296800000,"viewCount":3,"lastViewedAt":1763791200000},
       {"_id":"s1","token":"t1","url":"https://rentacuenta.com/r/t1","status":"revoked","createdAt":1763704800000,"expiresAt":1766296800000,"revokedAt":1763708400000,"viewCount":1.0},
       {"_id":"s0","token":"t0","url":"https://rentacuenta.com/r/t0","status":"expired","createdAt":1761026400000,"expiresAt":1763618400000,"viewCount":0}]
      """#)
    #expect(links.map(\.status) == [.active, .revoked, .expired])
    #expect(links[0].title == "Banco Azteca")
    #expect(links[0].detail == "Vence el 21 dic · 3 vistas")
    #expect(links[1].title == "Enlace del 21 nov")
    #expect(links[1].detail == "Desactivado · 1 vista")
    #expect(links[2].detail == "Venció el 20 nov · Sin vistas")
    #expect(links.map(\.status.label) == ["Activo", "Desactivado", "Vencido"])
    #expect(links[0].lastViewedAt != nil && links[1].revokedAt != nil)
  }

  @Test func invites() throws {
    let created = try decode(
      InviteCreated.self,
      #"{"inviteId":"i1","token":"tok","url":"https://rentacuenta.com/i/tok","expiresAt":1764914400000}"#)
    #expect(created.inviteId == "i1" && created.url.hasSuffix("/i/tok"))

    let mine = try decode(
      [SentInvite].self,
      #"""
      [{"_id":"i2","landlordPhone":"5511110001","landlordName":"Carlos","unitLabel":"Depto 3","rentCentavos":1250000,"dueDay":5,
        "startDate":"2026-12-01","status":"pending","token":"tok2","url":"https://rentacuenta.com/i/tok2","createdAt":1763704800000,"expiresAt":1764914400000},
       {"_id":"i1","landlordPhone":"5511110001","unitLabel":"Depto 3","rentCentavos":1250000.0,"dueDay":5.0,"startDate":"2026-12-01",
        "status":"declined","token":"tok1","url":"https://rentacuenta.com/i/tok1","createdAt":1763704800000,"expiresAt":1764914400000,"respondedAt":1763708400000}]
      """#)
    #expect(mine.map(\.status) == [.pending, .declined])
    #expect(mine[0].title == "Carlos" && mine[1].title == "55 1111 0001")
    #expect(mine[0].detail == "Depto 3 · día 5")
    #expect(mine.map(\.status.label) == ["Pendiente", "Rechazada"])

    let forMe = try decode(
      [ReceivedInvite].self,
      #"[{"_id":"i2","fromName":"Ana López","fromPhone":"5522220002","unitLabel":"Depto 3","rentCentavos":1250000,"dueDay":5,"startDate":"2026-12-01","createdAt":1763704800000,"expiresAt":1764914400000}]"#
    )
    #expect(forMe[0].fromPhone == "5522220002" && forMe[0].rentCentavos == 1_250_000 && forMe[0].dueDay == 5)

    let accepted = try decode(InviteAccepted.self, #"{"leaseId":"l1","unitId":"u1","tenantId":"t1"}"#)
    #expect(accepted.leaseId == "l1")
  }

  @Test func chargeForLandlord() throws {
    let declared = try decode(
      ChargeDetail.self,
      #"""
      {"_id":"c1","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana López","period":"2026-11","dueDate":"2026-11-05",
       "amountCentavos":1250000,"status":"paid","paidVia":"declared","paidDate":"2026-11-06","badge":"Pagado · sin CoDi®",
       "latestAttempt":null,"leaseActive":true,"graceEndDate":"2026-11-08","daysLate":1,
       "declared":{"paidDate":"2026-11-06","method":"efectivo","note":"Me pagó en la oficina","declaredAt":1763704800000}}
      """#)
    #expect(declared.isDeclared && declared.row.badge == "Pagado · sin CoDi®")
    #expect(declared.row.badgeKind == .paidDeclared)
    #expect(declared.declared?.method == .efectivo && declared.declared?.note == "Me pagó en la oficina")
    #expect(declared.graceEndDate == "2026-11-08" && declared.daysLate == 1)

    let unpaid = try decode(
      ChargeDetail.self,
      #"""
      {"_id":"c2","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana López","period":"2026-12","dueDate":"2026-12-05",
       "amountCentavos":1250000,"status":"scheduled","badge":"Pendiente",
       "latestAttempt":{"_id":"a1","kind":"push","status":"pending","expiresAt":1765000000000},
       "leaseActive":false,"graceEndDate":"2026-12-08","declared":null}
      """#)
    #expect(!unpaid.isPaid && !unpaid.leaseActive && unpaid.declared == nil && unpaid.daysLate == nil)
    #expect(unpaid.row.latestAttempt?.status == "pending")
  }

  @Test func tenantLinksAndUndo() throws {
    let link = try decode(
      TenantLink.self, #"{"token":"abc","url":"https://rentacuenta.com/t/abc","createdAt":1763704800000}"#)
    #expect(link.url == "https://rentacuenta.com/t/abc")
    #expect(try decode(TenantLink?.self, "null") == nil)
    #expect(try decode(UndoResult.self, #"{"status":"late"}"#).status == .late)
    #expect(try decode(DeclaredCreated.self, #"{"declaredPaymentId":"d1"}"#).declaredPaymentId == "d1")
  }

  @Test func milestone3Messages() {
    #expect(Messages.forCode("SIN_HISTORIAL") == Messages.noHistory)
    #expect(Messages.forCode("CONSENTIMIENTO_REQUERIDO") != Messages.generic)
    #expect(Messages.forCode("INVITACION_NO_DISPONIBLE") == "Esta invitación ya no está disponible.")
    #expect(Messages.forCode("NO_DECLARADO") != Messages.generic)
  }
}

@Suite struct Milestone3ConvexAPITests {
  @Test func shareLinkCreateSendsConsentAndTrimsEmptyLabel() async throws {
    let transport = RecordingTransport(
      response: #"{"shareLinkId":"s1","token":"t","url":"https://rentacuenta.com/r/t","expiresAt":1}"#)
    let api = ConvexAPI(transport: transport)
    _ = try await api.createShareLink(token: "tok", label: "Banco")
    _ = try await api.createShareLink(token: "tok", label: "")
    #expect(transport.calls[0].name == "shareLinks:create")
    #expect(transport.calls[0].args == ["sessionToken": .string("tok"), "consent": .bool(true), "label": .string("Banco")])
    #expect(transport.calls[1].args["label"] == nil)
    _ = api.shareConsent()
    #expect(transport.calls[2].name == "shareLinks:consent" && transport.calls[2].args.isEmpty)
  }

  @Test func inviteCreateSendsDoubles() async throws {
    let transport = RecordingTransport(response: #"{"inviteId":"i1","token":"t","url":"u","expiresAt":1}"#)
    let api = ConvexAPI(transport: transport)
    _ = try await api.createInvite(
      token: "tok",
      invite: NewInvite(
        landlordPhone: "5511110001", unitLabel: "Depto 3", rentCentavos: 1_250_000, dueDay: 5, startDate: "2026-12-01"))
    let call = try #require(transport.calls.first)
    #expect(call.name == "invites:create")
    #expect(call.args["rentCentavos"] == .number(1_250_000) && call.args["dueDay"] == .number(5))
    #expect(call.args["landlordName"] == nil)
  }

  @Test func functionNames() async throws {
    let transport = RecordingTransport(response: "null")
    let api = ConvexAPI(transport: transport)
    _ = api.myScore(token: "t")
    _ = api.shareLinks(token: "t")
    try await api.revokeShareLink(token: "t", shareLinkId: "s")
    _ = api.sentInvites(token: "t")
    try await api.revokeInvite(token: "t", inviteId: "i")
    _ = api.receivedInvites(token: "t")
    try await api.declineInvite(token: "t", inviteId: "i")
    _ = api.chargeDetail(token: "t", chargeId: "c")
    _ = api.tenantLink(token: "t", leaseId: "l")
    try await api.updateTenant(token: "t", tenantId: "x", name: nil, phone: "5511110001")
    #expect(
      transport.calls.map(\.name) == [
        "score:mine", "shareLinks:listMine", "shareLinks:revoke", "invites:listMine", "invites:revoke",
        "invites:listForMe", "invites:decline", "charges:getForLandlord", "tenantLinks:getForLease", "tenants:update",
      ])
    #expect(transport.calls[9].args == ["sessionToken": .string("t"), "tenantId": .string("x"), "phone": .string("5511110001")])
  }

  @Test func declareAndUndo() async throws {
    let declare = RecordingTransport(response: #"{"declaredPaymentId":"d1"}"#)
    let id = try await ConvexAPI(transport: declare).declarePayment(
      token: "t", chargeId: "c", paidDate: "2026-11-06", method: .transferencia, note: "")
    #expect(id == "d1")
    #expect(
      declare.calls[0].args == [
        "sessionToken": .string("t"), "chargeId": .string("c"), "paidDate": .string("2026-11-06"),
        "method": .string("transferencia"),
      ])
    let undo = RecordingTransport(response: #"{"status":"scheduled"}"#)
    #expect(try await ConvexAPI(transport: undo).undoDeclaredPayment(token: "t", chargeId: "c") == .scheduled)
    #expect(undo.calls[0].name == "declared:undo")

    let accept = RecordingTransport(response: #"{"leaseId":"l9","unitId":"u","tenantId":"t"}"#)
    #expect(try await ConvexAPI(transport: accept).acceptInvite(token: "t", inviteId: "i", bankAccountId: "b") == "l9")
    #expect(accept.calls[0].args["bankAccountId"] == .string("b"))

    let regen = RecordingTransport(response: #"{"token":"n","url":"https://rentacuenta.com/t/n","createdAt":1}"#)
    #expect(try await ConvexAPI(transport: regen).regenerateTenantLink(token: "t", leaseId: "l").token == "n")
    #expect(regen.calls[0].name == "tenantLinks:regenerate")
  }
}

@Suite struct FakeScoreTests {
  private func charge(_ period: String, due: String, paid: String?, via: String = "codi") -> FakeAPI.Charge {
    FakeAPI.Charge(
      id: period, leaseId: "l", landlordId: "u", period: period, dueDate: due, amountCentavos: 1_250_000,
      status: paid == nil ? .scheduled : .paid, paidDate: paid, paidVia: paid == nil ? nil : via)
  }

  /// `reports.sample`: 13 months, the oldest 4 days late, the rest on the due date: 83.0 Excelente.
  @Test func sampleReportNumbers() {
    let periods = (0..<13).map { MXDate.addingMonths(-$0, to: "2026-11") }
    let charges = periods.enumerated().map { index, period in
      let due = "\(period)-01"
      return charge(period, due: due, paid: index == 12 ? MXDate.adding(days: 4, to: due) : due)
    }
    let score = FakeAPI.computeScore(charges, today: "2026-11-21", hasRentals: true)
    #expect(score.scoreText == "83.0")
    #expect(score.tier == "Excelente")
    let counts: [Int] = [score.monthsCounted, score.onTimeMonths, score.streakMonths, score.totalDaysLate]
    #expect(counts == [13, 12, 12, 4])
    #expect(score.components.map(\.label) == ["Pagos a tiempo", "Historial", "Racha actual", "Días de atraso"])
  }

  @Test func declaredAndInGraceMonthsDontCount() {
    let charges = [
      charge("2026-11", due: "2026-11-20", paid: nil),
      charge("2026-10", due: "2026-10-20", paid: "2026-10-20", via: "declared"),
      charge("2026-09", due: "2026-09-20", paid: nil),
    ]
    let score = FakeAPI.computeScore(charges, today: "2026-11-21", hasRentals: true)
    #expect(score.monthsCounted == 1)
    #expect(score.months.first?.daysLate == 15)
    #expect(score.tier == "En construcción")
    #expect(FakeAPI.computeScore([], today: "2026-11-21", hasRentals: true).score == nil)
  }
}

@MainActor
@Suite struct ScoreAndShareViewModelTests {
  @Test func scoreContentStates() async {
    let tenant = ScoreViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    tenant.start()
    defer { tenant.stop() }
    #expect(await eventually { tenant.content == .score })
    #expect(tenant.score?.monthsCounted == 5)
    #expect(tenant.score?.scoreText == "64.6")
    #expect(tenant.canShare)

    let landlord = ScoreViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    landlord.start()
    defer { landlord.stop() }
    #expect(await eventually { landlord.content == .noRentals })
    #expect(!landlord.canShare)

    landlord.score = MyScore(today: "2026-11-21", hasRentals: true, score: nil, tier: "En construcción")
    #expect(landlord.content == .noMonths)
  }

  @Test func createShareLinkNeedsConsentAndShortLabel() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let vm = NewShareLinkViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.consent != nil })
    #expect(vm.consent?.version == "2026-11-21")
    #expect(!vm.canCreate)
    vm.label = String(repeating: "a", count: 61)
    #expect(!vm.canContinue(.label))
    #expect(vm.labelHint == "Máximo 60 caracteres. Llevas 61.")
    vm.label = "  Banco Azteca "
    #expect(vm.canContinue(.label))
    #expect(!vm.canContinue(.consent))
    vm.accepted = true
    let link = try #require(await vm.create())
    #expect(link.url.hasPrefix("https://rentacuenta.com/r/"))

    let list = ShareLinksViewModel(session: session)
    list.start()
    defer { list.stop() }
    #expect(await eventually { list.activeLinks.count == 1 })
    #expect(list.activeLinks[0].title == "Banco Azteca")
    #expect(list.hasHistory)
    #expect(await list.revoke(link.shareLinkId))
    #expect(await eventually { list.pastLinks.first?.status == .revoked })
    #expect(list.activeLinks.isEmpty)
  }

  @Test func noHistoryRefusesShareLink() async {
    let vm = NewShareLinkViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.consent != nil })
    vm.accepted = true
    #expect(await vm.create() == nil)
    #expect(vm.errorMessage == Messages.noHistory)
    #expect(vm.footerError(for: .consent) == Messages.noHistory)
  }
}

@MainActor
@Suite struct InviteViewModelTests {
  @Test func inviteFlowValidatesEachStep() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let today = MXDate.date(from: "2026-11-21")!
    let vm = InviteLandlordViewModel(session: session, ownPhone: FakeAPI.demoPhone, today: today)
    #expect(vm.dueDay == 21)
    #expect(vm.startDate == "2026-11-21")
    vm.phone = FakeAPI.demoPhone
    #expect(vm.phoneHint == Messages.ownPhoneLandlord)
    #expect(!vm.canContinue(.phone))
    vm.phone = "55 1111 0001"
    #expect(vm.phone == "5511110001" && vm.canContinue(.phone))
    #expect(vm.canContinue(.name))
    #expect(!vm.canContinue(.unit))
    vm.unitLabel = "Depto 3"
    vm.rentText = "abc"
    #expect(vm.rentHint != nil && !vm.canContinue(.rent))
    vm.rentText = "12,500"
    #expect(vm.rentCentavos == 1_250_000)
    vm.dueDay = 5
    // This month's pay day passed, so the earliest start is the 1st of next month.
    #expect(vm.earliestStart == "2026-12-01")
    #expect(vm.startDate == "2026-12-01")
    #expect(vm.firstChargeText == "El primer pago vence el 5 dic.")
    vm.startDate = "2026-11-25"
    #expect(!vm.isStartValid)
    vm.startDate = "2027-01-01"
    #expect(vm.canSave)
  }

  @Test func createListAndRevoke() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let vm = InviteLandlordViewModel(session: session, ownPhone: FakeAPI.demoPhone)
    vm.phone = "5511110001"
    vm.landlordName = "Carlos"
    vm.unitLabel = "Depto 3"
    vm.rentText = "12500"
    let created = try #require(await vm.save())
    #expect(created.url.hasPrefix("https://rentacuenta.com/i/"))
    #expect(InviteLandlordViewModel.shareText(url: created.url).hasSuffix(created.url))

    let list = SentInvitesViewModel(session: session)
    list.start()
    defer { list.stop() }
    #expect(await eventually { list.invites?.first?.status == .pending })
    #expect(list.invites?.first?.title == "Carlos")
    #expect(await list.revoke(created.inviteId))
    #expect(await eventually { list.invites?.first?.status == .revoked })
    #expect(await list.revoke(created.inviteId))
  }

  @Test func ownPhoneFromServerGoesBackToThePhoneStep() async {
    let api = FakeAPI(seed: .tenant)
    let vm = InviteLandlordViewModel(session: makeSession(api))
    vm.phone = FakeAPI.demoPhone
    vm.unitLabel = "Depto 3"
    vm.rentText = "100"
    #expect(await vm.save() == nil)
    #expect(vm.errorStep == .phone)
    #expect(vm.footerError(for: .phone) == Messages.ownPhoneLandlord)
    #expect(vm.footerError(for: .startDate) == "\(Messages.ownPhoneLandlord) Regresa al celular de tu arrendador.")
    vm.phone = "5511110001"
    #expect(vm.errorMessage == nil)
  }

  @Test func landlordAcceptsInvite() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let inviteId = api.addInvite(fromPhone: "5522220002", unitLabel: "Depto 4", rentCentavos: 1_100_000, dueDay: 5)

    let inicio = InicioViewModel(session: session)
    inicio.start()
    defer { inicio.stop() }
    #expect(await eventually { inicio.pendingInvites.count == 1 })
    #expect(inicio.pendingInvites[0].fromName == "Ana López")

    let vm = ReceivedInviteViewModel(session: session, inviteId: inviteId)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.invite != nil && vm.account != nil })
    #expect(vm.invite?.fromPhone == "5522220002")
    let leaseId = try #require(await vm.accept())
    #expect(vm.acceptedLeaseId == leaseId)
    #expect(await eventually { inicio.pendingInvites.isEmpty })

    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.rentals.contains { $0.id == leaseId && $0.unitLabel == "Depto 4" } })
    #expect(await vm.accept() == nil)
  }

  @Test func acceptNeedsAUsableAccountAndDeclineCloses() async throws {
    let api = FakeAPI(seed: .landlord)
    let session = makeSession(api)
    let inviteId = api.addInvite(fromPhone: "5522220002")
    let vm = ReceivedInviteViewModel(session: session, inviteId: inviteId)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.invite != nil && vm.accounts != nil })
    #expect(vm.needsAccount && !vm.canAccept)
    #expect(await vm.decline())
    #expect(vm.didDecline)
    #expect(await eventually { vm.isGone })
    #expect(await vm.decline() == false)
  }

  @Test func unavailableInviteMessage() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let inviteId = api.addInvite(fromPhone: "5522220002")
    let vm = ReceivedInviteViewModel(session: session, inviteId: inviteId)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.canAccept })
    let ana = try #require(api.makeSession(phone: "5522220002"))
    try await api.revokeInvite(token: ana, inviteId: inviteId)
    // The screen may still hold the invite for a moment; the server refuses it.
    do {
      _ = try await api.acceptInvite(token: session.token, inviteId: inviteId, bankAccountId: vm.account!.id)
      Issue.record("expected INVITACION_NO_DISPONIBLE")
    } catch {
      #expect(Messages.forError(error) == "Esta invitación ya no está disponible.")
    }
    #expect(await eventually { vm.isGone })
  }
}

@MainActor
@Suite struct ChargeDetailViewModelTests {
  private func chargeId(_ api: FakeAPI, _ session: SessionContext) async throws -> String {
    for try await page in api.charges(token: session.token, period: nil) { return try #require(page.rows.first).id }
    throw APIError.app(code: "NO_ENCONTRADO")
  }

  @Test func declareThenUndo() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await chargeId(api, session)
    let vm = ChargeDetailViewModel(session: session, chargeId: id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail != nil })
    #expect(vm.canDeclare && vm.canCollect && !vm.isPaidWithCoDi)
    #expect(await eventually { vm.paymentTarget != nil })
    #expect(vm.paymentTarget?.phone == "5598765432" && vm.paymentTarget?.name == "Ana López")
    #expect(vm.paidDate == vm.today)
    vm.paidDate = MXDate.adding(days: 1, to: vm.today)
    #expect(!vm.canContinue(.date))
    vm.paidDate = vm.today
    vm.method = .transferencia
    vm.note = String(repeating: "x", count: 201)
    #expect(!vm.canContinue(.note) && vm.noteHint == "Máximo 200 caracteres. Llevas 201.")
    vm.note = "SPEI de Ana"
    #expect(await vm.declare())
    #expect(await eventually { vm.detail?.isDeclared == true })
    #expect(vm.row?.badge == "Pagado · sin CoDi®")
    #expect(vm.detail?.declared?.method == .transferencia)
    #expect(vm.detail?.declared?.note == "SPEI de Ana")
    #expect(!vm.canDeclare && !vm.canCollect && !vm.isPaidWithCoDi)
    #expect(vm.statusText == "Pagado el \(MXDate.short(vm.today))")

    #expect(await vm.undo())
    #expect(await eventually { vm.detail?.isPaid == false })
    #expect(vm.canDeclare)
  }

  @Test func openRequestBlocksDeclaring() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await chargeId(api, session)
    api.addAttempt(chargeId: id)
    let vm = ChargeDetailViewModel(session: session, chargeId: id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail?.row.latestAttempt != nil })
    #expect(vm.hasOpenRequest && !vm.canDeclare)
    do {
      _ = try await api.declarePayment(token: session.token, chargeId: id, paidDate: vm.today, method: .efectivo, note: nil)
      Issue.record("expected SOLICITUD_PENDIENTE")
    } catch {
      #expect((error as? APIError)?.code == "SOLICITUD_PENDIENTE")
    }
  }

  @Test func codiPaidChargeCantBeDeclaredOrUndone() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await chargeId(api, session)
    api.markChargePaid(id: id)
    let vm = ChargeDetailViewModel(session: session, chargeId: id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail?.isPaid == true })
    #expect(vm.isPaidWithCoDi && !vm.canDeclare)
    #expect(await vm.undo() == false)
    do {
      _ = try await api.undoDeclaredPayment(token: session.token, chargeId: id)
      Issue.record("expected NO_DECLARADO")
    } catch {
      #expect((error as? APIError)?.code == "NO_DECLARADO")
    }
    do {
      _ = try await api.declarePayment(token: session.token, chargeId: id, paidDate: vm.today, method: .otro, note: nil)
      Issue.record("expected YA_PAGADO")
    } catch {
      #expect(Messages.forError(error) == "Esta renta ya está pagada.")
    }
  }

  @Test func declaredMonthLeavesTheTenantScore() async throws {
    let api = FakeAPI(seed: .both)
    let roberto = makeSession(api)
    let maria = try #require(api.makeSession(phone: "5587654321"))
    var paidId: String?
    for try await history in api.leaseCharges(token: maria, leaseId: "leases_paying") {
      paidId = history.first { $0.status == .paid }?.id
      break
    }
    let score = ScoreViewModel(session: roberto)
    score.start()
    defer { score.stop() }
    #expect(await eventually { score.score?.monthsCounted == 5 })
    // A declared month never counts, so turning a CoDi® month into a declared one isn't possible;
    // undo the CoDi® payment first, as if it had never arrived, then declare it.
    api.markChargeUnpaid(id: try #require(paidId))
    _ = try await api.declarePayment(
      token: maria, chargeId: paidId!, paidDate: MXDate.string(from: Date()), method: .efectivo, note: nil)
    #expect(await eventually { score.score?.monthsCounted == 4 })
  }
}

@MainActor
@Suite struct EditTenantAndLinkTests {
  @Test func editTenantSendsOnlyWhatChanged() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.rentals.count == 1 })
    let lease = rentas.rentals[0]
    let vm = EditTenantViewModel(
      session: session, tenantId: lease.tenantId, name: lease.tenantName, phone: lease.tenantPhone,
      ownPhone: FakeAPI.demoPhone)
    #expect(!vm.canSave)
    #expect(vm.phoneChangeNote == nil)
    vm.name = " "
    #expect(!vm.canContinue(.name))
    vm.name = "Ana López Ruiz"
    #expect(vm.canSave)
    vm.phone = FakeAPI.demoPhone
    #expect(vm.phoneHint == Messages.ownPhone && !vm.canSave)
    vm.phone = "5522220002"
    #expect(vm.phoneChangeNote != nil)
    #expect(await vm.save())
    #expect(await eventually { rentas.rentals.first?.tenantName == "Ana López Ruiz" })
    #expect(rentas.rentals.first?.tenantPhone == "5522220002")
  }

  @Test func duplicateTenantPhoneGoesToThePhoneStep() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let otherId = try await api.createTenant(token: session.token, name: "Luis", phone: "5533334444")
    let vm = EditTenantViewModel(session: session, tenantId: otherId, name: "Luis", phone: "5533334444")
    vm.phone = "5598765432"
    #expect(await vm.save() == false)
    #expect(vm.errorStep == .phone)
    #expect(vm.footerError(for: .phone) == "Ya tienes un inquilino con ese celular.")
  }

  @Test func tenantLinkRegenerates() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let vm = RentalDetailViewModel(session: makeSession(api), leaseId: "leases_seed")
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.tenantLink != nil })
    let old = try #require(vm.tenantLink)
    #expect(old.url == "https://rentacuenta.com/t/\(old.token)")
    #expect(old.token.count == 22)
    #expect(await vm.regenerateTenantLink())
    #expect(await eventually { vm.tenantLink?.token != old.token })
  }
}
