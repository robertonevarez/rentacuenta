import Foundation
import Testing

@testable import RentacuentaCore

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
  try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

@Suite struct DecodingTests {
  @Test func codeRequest() throws {
    #expect(
      try decode(CodeRequest.self, #"{"isNewUser":true,"resendAfterMs":30000.0,"demoCode":"123456"}"#)
        == CodeRequest(isNewUser: true, resendAfterSeconds: 30, demoCode: "123456"))
    #expect(
      try decode(CodeRequest.self, #"{"isNewUser":false,"resendAfterMs":30000.0}"#)
        == CodeRequest(isNewUser: false, resendAfterSeconds: 30, demoCode: nil))
  }

  @Test func verifySuccesses() throws {
    let outcome = try decode(
      VerifyOutcome.self,
      #"{"ok":true,"status":"signedIn","sessionToken":"abc","user":{"_id":"u1","phone":"5512345678","name":"Roberto"}}"#)
    #expect(
      outcome
        == .signedIn(AuthSuccess(sessionToken: "abc", user: UserSummary(id: "u1", phone: "5512345678", name: "Roberto"))))
    #expect(
      try decode(VerifyOutcome.self, #"{"ok":true,"status":"needsName","signupToken":"tok"}"#) == .needsName(signupToken: "tok"))
  }

  @Test func verifyFailures() throws {
    #expect(
      try decode(VerifyOutcome.self, #"{"ok":false,"reason":"CODIGO_INCORRECTO","attemptsLeft":4.0}"#) == .wrongCode(attemptsLeft: 4))
    #expect(try decode(VerifyOutcome.self, #"{"ok":false,"reason":"CODIGO_VENCIDO"}"#) == .expired)
    #expect(try decode(VerifyOutcome.self, #"{"ok":false,"reason":"OTRA"}"#) == .unknown(reason: "OTRA"))
  }

  @Test func chargesPage() throws {
    let page = try decode(
      ChargesPage.self,
      #"""
      {"today":"2026-11-17","period":"2026-11","rows":[{"_id":"c1","leaseId":"l1","unitLabel":"Depto 3","tenantName":"Ana López",
      "period":"2026-11","dueDate":"2026-11-05","amountCentavos":1250000.0,"status":"late","badge":"Atrasado",
      "latestAttempt":{"_id":"a1","kind":"push","status":"expired"}}]}
      """#)
    #expect(page.rows.count == 1)
    #expect(page.rows[0].amountCentavos == 1_250_000)
    #expect(page.rows[0].badgeKind == .late)
    #expect(page.rows[0].latestAttempt?.status == "expired")
    #expect(page.rows[0].paidVia == nil)
    #expect(page.overdue.isEmpty)

    let withOverdue = try decode(
      ChargesPage.self,
      #"""
      {"today":"2026-11-17","period":"2026-11","rows":[],"overdue":[{"_id":"c0","leaseId":"l1","unitLabel":"Depto 3",
      "tenantName":"Ana López","period":"2026-10","dueDate":"2026-10-05","amountCentavos":1250000,"status":"late"}]}
      """#)
    #expect(withOverdue.overdue.map(\.period) == ["2026-10"])
  }

  @Test func listItems() throws {
    let units = try decode(
      [UnitItem].self,
      #"[{"_id":"u1","label":"Depto 3","activeLeaseId":null,"createdAt":1},{"_id":"u2","label":"Casa","archivedAt":5,"activeLeaseId":"l1","createdAt":2}]"#
    )
    #expect(units[0].activeLeaseId == nil && !units[0].archived)
    #expect(units[1].archived && units[1].activeLeaseId == "l1")

    let tenants = try decode(
      [TenantItem].self, #"[{"_id":"t1","name":"Ana","phone":"5598765432","hasAccount":false,"activeLeaseIds":[],"createdAt":1}]"#)
    #expect(tenants[0].name == "Ana")

    let accounts = try decode(
      [BankAccount].self,
      #"[{"_id":"b1","alias":"Rentas","holderName":"Roberto","entity":"PERSON","clabe":"012180015826225713","status":"PROCESSING","isPeyTestAccount":true,"mode":"fake","createdAt":1}]"#
    )
    #expect(accounts[0].status == .processing && accounts[0].entity == .person)

    let leases = try decode(
      [LeaseItem].self,
      #"[{"_id":"l1","unitId":"u1","unitLabel":"Depto 3","tenantId":"t1","tenantName":"Ana","tenantPhone":"5598765432","bankAccountId":"b1","bankAccountAlias":"Rentas","bankAccountStatus":"ACTIVE","rentCentavos":1250000,"dueDay":5.0,"startDate":"2026-11-01","status":"active","createdFrom":"landlord"}]"#
    )
    #expect(leases[0].dueDay == 5 && leases[0].rentCentavos == 1_250_000)
    #expect(leases[0].bankAccountStatus == .active && leases[0].endDate == nil)
  }

  @Test func me() throws {
    let me = try decode(
      MeInfo.self,
      #"{"user":{"_id":"u1","phone":"5512345678","name":"Roberto"},"isLandlord":true,"isTenant":false,"pendingInvites":[{"_id":"i1","fromName":"Ana","unitLabel":"Depto 3","rentCentavos":1250000,"dueDay":5,"startDate":"2026-12-01","expiresAt":1}]}"#
    )
    #expect(me.isLandlord && me.user.name == "Roberto")
    #expect(me.pendingInvites.first?.rentCentavos == 1_250_000)
  }

  @Test func tenantRentals() throws {
    let rentals = try decode(
      [TenantRental].self,
      #"[{"leaseId":"l1","unitLabel":"Casa Coyoacán","landlordName":"María","rentCentavos":980000.0,"dueDay":5.0,"startDate":"2026-01-01","charges":[{"_id":"c1","period":"2026-11","dueDate":"2026-11-05","amountCentavos":980000.0,"status":"paid","paidVia":"codi","paidDate":"2026-11-03","badge":"Pagado"}]}]"#
    )
    #expect(rentals[0].rentCentavos == 980_000 && rentals[0].dueDay == 5)
    #expect(rentals[0].charges[0].status == .paid && rentals[0].charges[0].paidDate == "2026-11-03")
  }
}

final class RecordingTransport: BackendTransport, @unchecked Sendable {
  struct Call: Equatable {
    let name: String
    let args: WireArgs
  }
  private let lock = NSLock()
  private var _calls: [Call] = []
  var calls: [Call] { lock.withLock { _calls } }
  let response: String

  init(response: String) { self.response = response }

  func mutation<T: Decodable & Sendable>(_ name: String, args: WireArgs) async throws -> T {
    lock.withLock { _calls.append(Call(name: name, args: args)) }
    return try JSONDecoder().decode(T.self, from: Data(response.utf8))
  }

  func subscribe<T: Decodable & Sendable>(_ name: String, args: WireArgs) -> AsyncThrowingStream<T, Error> {
    lock.withLock { _calls.append(Call(name: name, args: args)) }
    return AsyncThrowingStream { $0.finish() }
  }
}

@Suite struct ConvexAPITests {
  @Test func createLeaseSendsDoubles() async throws {
    let transport = RecordingTransport(response: #""l1""#)
    let api = ConvexAPI(transport: transport)
    let id = try await api.createLease(
      token: "tok",
      lease: NewLease(unitId: "u", tenantId: "t", bankAccountId: "b", rentCentavos: 1_250_000, dueDay: 5, startDate: "2026-11-01"))
    #expect(id == "l1")
    let call = try #require(transport.calls.first)
    #expect(call.name == "leases:create")
    #expect(call.args["rentCentavos"] == .number(1_250_000))
    #expect(call.args["dueDay"] == .number(5))
    #expect(call.args["sessionToken"] == .string("tok"))
  }

  @Test func optionalArgsAreOmitted() async throws {
    let transport = RecordingTransport(response: #""u1""#)
    let api = ConvexAPI(transport: transport)
    _ = try await api.createUnit(token: "tok", label: "Depto 3", address: "")
    #expect(transport.calls[0].args["address"] == nil)
    _ = api.charges(token: "tok", period: nil)
    #expect(transport.calls[1].name == "charges:listForLandlord")
    #expect(transport.calls[1].args["period"] == nil)
  }

  @Test func voidMutationsAcceptNull() async throws {
    let transport = RecordingTransport(response: "null")
    let api = ConvexAPI(transport: transport, deviceLabel: "iPhone")
    try await api.logOut(token: "tok")
    #expect(transport.calls.map(\.name) == ["auth:logOut"])
    _ = api.tenantRentals(token: "tok")
    #expect(transport.calls[1].name == "charges:listForTenant")
    #expect(transport.calls[1].args == ["sessionToken": .string("tok")])
  }

  @Test func verifyCodeAddsDeviceLabel() async throws {
    let transport = RecordingTransport(response: #"{"ok":false,"reason":"CODIGO_VENCIDO"}"#)
    let api = ConvexAPI(transport: transport, deviceLabel: "iPhone")
    let outcome = try await api.verifyCode(phone: "5512345678", code: "123456")
    #expect(outcome == .expired)
    #expect(transport.calls[0].name == "auth:verifyCode")
    #expect(transport.calls[0].args["code"] == .string("123456"))
    #expect(transport.calls[0].args["deviceLabel"] == .string("iPhone"))
  }
}
