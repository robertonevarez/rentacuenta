import Foundation

/// Everything the app asks of the backend. `ConvexAPI` is the live implementation and `FakeAPI`
/// backs previews, unit tests and UI tests.
public protocol RentacuentaAPI: Sendable {
  /// Sends (or, in the backend's static demo mode, pretends to send) a 6-digit SMS code.
  func requestCode(phone: String) async throws -> CodeRequest
  func verifyCode(phone: String, code: String) async throws -> VerifyOutcome
  func completeSignUp(signupToken: String, name: String) async throws -> AuthSuccess
  /// The seeded demo accounts to sign in with in one tap; empty unless the backend runs static SMS.
  /// Needs no session.
  func demoAccounts() -> AsyncThrowingStream<[DemoAccount], Error>
  func logOut(token: String) async throws
  /// Extends the session; queries can't, so the app calls it on launch and on returning to the
  /// foreground. Returns when the session now expires.
  func renewSession(token: String) async throws -> Date
  func me(token: String) -> AsyncThrowingStream<MeInfo, Error>
  /// The backend's Mexico City date, "YYYY-MM-DD" (the demo can move it).
  func today(token: String) -> AsyncThrowingStream<String, Error>

  func charges(token: String, period: String?) -> AsyncThrowingStream<ChargesPage, Error>
  /// Historial: the landlord's months with charges through the current one, newest first, and the
  /// totals per year.
  func chargeHistory(token: String) -> AsyncThrowingStream<ChargeHistory, Error>
  /// Historial, one month: every charge due that month (rent and extras), without Cobros' earlier
  /// unpaid months (`overdue` is empty).
  func monthCharges(token: String, period: String) -> AsyncThrowingStream<ChargesPage, Error>
  /// The lease's last 12 rent charges, newest first, then its extras, newest first.
  func leaseCharges(token: String, leaseId: String) -> AsyncThrowingStream<[LeaseCharge], Error>
  func leases(token: String) -> AsyncThrowingStream<[LeaseItem], Error>
  /// Rentals the signed-in person pays.
  func tenantRentals(token: String) -> AsyncThrowingStream<[TenantRental], Error>
  func createLease(token: String, lease: NewLease) async throws -> String

  func units(token: String) -> AsyncThrowingStream<[UnitItem], Error>
  func createUnit(token: String, label: String, address: String?) async throws -> String

  func tenants(token: String) -> AsyncThrowingStream<[TenantItem], Error>
  func createTenant(token: String, name: String, phone: String) async throws -> String

  func bankAccounts(token: String) -> AsyncThrowingStream<[BankAccount], Error>
  func registerBankAccount(token: String, account: NewBankAccount) async throws -> String

  /// Landlord: sends a CoDi® request for a charge to the tenant's celular (`push`) or makes a code to
  /// show (`qr`). Returns the attempt id; for a QR it may be an open one.
  func cobrarAhora(token: String, chargeId: String, kind: AttemptKind) async throws -> String
  /// Tenant: sends a CoDi® request for a charge to the caller's own celular. Returns the attempt id.
  func pagarPush(token: String, chargeId: String) async throws -> String
  func attempt(token: String, attemptId: String) -> AsyncThrowingStream<PaymentAttempt, Error>
  /// Only works while the backend runs fake Pey (`MeInfo.fakePey`).
  func simulatePayment(token: String, attemptId: String) async throws
  func receipt(token: String, chargeId: String) -> AsyncThrowingStream<Receipt, Error>

  // MARK: Milestone 3

  /// The signed-in person's rent score across every rental they pay.
  func myScore(token: String) -> AsyncThrowingStream<MyScore, Error>
  /// The fixed sample lender report (Ana López, 83.0 Excelente). Needs no session.
  func sampleReport() -> AsyncThrowingStream<LenderReport, Error>
  /// The consent text to show before creating a lender link. Needs no session.
  func shareConsent() -> AsyncThrowingStream<ShareConsent, Error>
  /// Creates a lender link; only call after the person accepted `shareConsent`.
  func createShareLink(token: String, label: String?) async throws -> ShareLinkCreated
  func shareLinks(token: String) -> AsyncThrowingStream<[ShareLinkItem], Error>
  func revokeShareLink(token: String, shareLinkId: String) async throws

  /// Tenant: invites their landlord to collect the rent in the app.
  func createInvite(token: String, invite: NewInvite) async throws -> InviteCreated
  func sentInvites(token: String) -> AsyncThrowingStream<[SentInvite], Error>
  func revokeInvite(token: String, inviteId: String) async throws
  /// Landlord: pending invites to the signed-in person's celular.
  func receivedInvites(token: String) -> AsyncThrowingStream<[ReceivedInvite], Error>
  /// Returns the new lease id.
  func acceptInvite(token: String, inviteId: String, bankAccountId: String) async throws -> String
  func declineInvite(token: String, inviteId: String) async throws

  func chargeDetail(token: String, chargeId: String) -> AsyncThrowingStream<ChargeDetail, Error>
  /// Marks an unpaid charge "Pagado sin CoDi®". Returns the declaration id.
  func declarePayment(token: String, chargeId: String, paidDate: String, method: DeclaredMethod, note: String?)
    async throws -> String
  /// Undoes the declaration and returns the charge's restored status.
  func undoDeclaredPayment(token: String, chargeId: String) async throws -> ChargeStatus

  /// The lease's tenant page link; nil once the lease has no open link (for example after it ended).
  func tenantLink(token: String, leaseId: String) -> AsyncThrowingStream<TenantLink?, Error>
  /// Revokes the open tenant link and makes a new one.
  func regenerateTenantLink(token: String, leaseId: String) async throws -> TenantLink
  /// Changes the name and/or celular of a tenant; nil leaves the field as it is.
  func updateTenant(token: String, tenantId: String, name: String?, phone: String?) async throws

  /// "Editar renta": changes an active lease's rent, pay day or account. This month's charge follows
  /// while it is unpaid, not late and has no CoDi® request in progress.
  func updateLease(token: String, leaseId: String, changes: LeaseChanges) async throws
  /// "Terminar renta": a date today or earlier ends the lease now; a later one keeps it running until then.
  func endLease(token: String, leaseId: String, endDate: String) async throws

  /// "Nuevo cobro": a one-off charge on an active lease. Returns the charge id.
  func createExtraCharge(token: String, charge: NewExtraCharge) async throws -> String
  /// "Eliminar cobro": only an unpaid extra with no CoDi® request in flight.
  func deleteExtraCharge(token: String, chargeId: String) async throws

  /// "Avisos": saves this device's APNs token (hex) for the signed-in person.
  func registerPush(token: String, deviceToken: String, environment: PushEnvironment) async throws
  /// Forgets this device's APNs token for the signed-in person; called on logout.
  func unregisterPush(token: String, deviceToken: String) async throws
}

/// Convex function names, from docs/architecture.md section 8.
public enum ConvexFunction {
  public static let requestCode = "auth:requestCode"
  public static let verifyCode = "auth:verifyCode"
  public static let completeSignUp = "auth:completeSignUp"
  public static let demoAccounts = "auth:demoAccounts"
  public static let logOut = "auth:logOut"
  public static let renewSession = "auth:renewSession"
  public static let me = "auth:me"
  public static let today = "appState:today"
  public static let chargesForLandlord = "charges:listForLandlord"
  public static let chargesForLandlordMonth = "charges:listForLandlordMonth"
  public static let chargesHistoryForLandlord = "charges:historyForLandlord"
  public static let chargesForLease = "charges:listForLease"
  public static let chargesForTenant = "charges:listForTenant"
  public static let leasesList = "leases:list"
  public static let leasesCreate = "leases:create"
  public static let unitsList = "units:list"
  public static let unitsCreate = "units:create"
  public static let tenantsList = "tenants:list"
  public static let tenantsCreate = "tenants:create"
  public static let bankAccountsListMine = "bankAccounts:listMine"
  public static let bankAccountsRegister = "bankAccounts:register"
  public static let cobrarAhora = "payments:cobrarAhora"
  public static let pagarPush = "payments:pagarPush"
  public static let attemptsGet = "attempts:get"
  public static let simulatePayment = "devtools:simulatePayment"
  public static let receiptsGet = "receipts:get"
  public static let scoreMine = "score:mine"
  public static let reportsSample = "reports:sample"
  public static let shareLinksConsent = "shareLinks:consent"
  public static let shareLinksCreate = "shareLinks:create"
  public static let shareLinksListMine = "shareLinks:listMine"
  public static let shareLinksRevoke = "shareLinks:revoke"
  public static let invitesCreate = "invites:create"
  public static let invitesListMine = "invites:listMine"
  public static let invitesRevoke = "invites:revoke"
  public static let invitesListForMe = "invites:listForMe"
  public static let invitesAccept = "invites:accept"
  public static let invitesDecline = "invites:decline"
  public static let chargesGetForLandlord = "charges:getForLandlord"
  public static let declaredDeclare = "declared:declare"
  public static let declaredUndo = "declared:undo"
  public static let tenantLinksGetForLease = "tenantLinks:getForLease"
  public static let tenantLinksRegenerate = "tenantLinks:regenerate"
  public static let tenantsUpdate = "tenants:update"
  public static let leasesUpdate = "leases:update"
  public static let leasesEnd = "leases:end"
  public static let chargesCreateExtra = "charges:createExtra"
  public static let chargesDeleteExtra = "charges:deleteExtra"
  public static let pushRegister = "push:register"
  public static let pushUnregister = "push:unregister"
}

public struct ConvexAPI: RentacuentaAPI {
  let transport: any BackendTransport
  let deviceLabel: String?

  public init(transport: any BackendTransport, deviceLabel: String? = nil) {
    self.transport = transport
    self.deviceLabel = deviceLabel
  }

  private func withDevice(_ args: WireArgs) -> WireArgs {
    var args = args
    if let deviceLabel { args["deviceLabel"] = .string(deviceLabel) }
    return args
  }

  public func requestCode(phone: String) async throws -> CodeRequest {
    try await transport.mutation(ConvexFunction.requestCode, args: ["phone": .string(phone)])
  }

  public func verifyCode(phone: String, code: String) async throws -> VerifyOutcome {
    try await transport.mutation(
      ConvexFunction.verifyCode, args: withDevice(["phone": .string(phone), "code": .string(code)]))
  }

  public func completeSignUp(signupToken: String, name: String) async throws -> AuthSuccess {
    try await transport.mutation(
      ConvexFunction.completeSignUp, args: withDevice(["signupToken": .string(signupToken), "name": .string(name)]))
  }

  public func demoAccounts() -> AsyncThrowingStream<[DemoAccount], Error> {
    transport.subscribe(ConvexFunction.demoAccounts, args: [:])
  }

  public func logOut(token: String) async throws {
    let _: WireNull? = try await transport.mutation(ConvexFunction.logOut, args: ["sessionToken": .string(token)])
  }

  public func renewSession(token: String) async throws -> Date {
    let renewal: SessionRenewal = try await transport.mutation(
      ConvexFunction.renewSession, args: ["sessionToken": .string(token)])
    return renewal.expiresAt
  }

  public func me(token: String) -> AsyncThrowingStream<MeInfo, Error> {
    transport.subscribe(ConvexFunction.me, args: ["sessionToken": .string(token)])
  }

  public func today(token: String) -> AsyncThrowingStream<String, Error> {
    transport.subscribe(ConvexFunction.today, args: ["sessionToken": .string(token)])
  }

  public func charges(token: String, period: String?) -> AsyncThrowingStream<ChargesPage, Error> {
    var args: WireArgs = ["sessionToken": .string(token)]
    if let period { args["period"] = .string(period) }
    return transport.subscribe(ConvexFunction.chargesForLandlord, args: args)
  }

  public func chargeHistory(token: String) -> AsyncThrowingStream<ChargeHistory, Error> {
    transport.subscribe(ConvexFunction.chargesHistoryForLandlord, args: ["sessionToken": .string(token)])
  }

  public func monthCharges(token: String, period: String) -> AsyncThrowingStream<ChargesPage, Error> {
    transport.subscribe(
      ConvexFunction.chargesForLandlordMonth, args: ["sessionToken": .string(token), "period": .string(period)])
  }

  public func leaseCharges(token: String, leaseId: String) -> AsyncThrowingStream<[LeaseCharge], Error> {
    transport.subscribe(
      ConvexFunction.chargesForLease, args: ["sessionToken": .string(token), "leaseId": .string(leaseId)])
  }

  public func leases(token: String) -> AsyncThrowingStream<[LeaseItem], Error> {
    transport.subscribe(ConvexFunction.leasesList, args: ["sessionToken": .string(token)])
  }

  public func tenantRentals(token: String) -> AsyncThrowingStream<[TenantRental], Error> {
    transport.subscribe(ConvexFunction.chargesForTenant, args: ["sessionToken": .string(token)])
  }

  public func createLease(token: String, lease: NewLease) async throws -> String {
    try await transport.mutation(
      ConvexFunction.leasesCreate,
      args: [
        "sessionToken": .string(token),
        "unitId": .string(lease.unitId),
        "tenantId": .string(lease.tenantId),
        "bankAccountId": .string(lease.bankAccountId),
        "rentCentavos": .number(Double(lease.rentCentavos)),
        "dueDay": .number(Double(lease.dueDay)),
        "startDate": .string(lease.startDate),
      ])
  }

  public func units(token: String) -> AsyncThrowingStream<[UnitItem], Error> {
    transport.subscribe(ConvexFunction.unitsList, args: ["sessionToken": .string(token)])
  }

  public func createUnit(token: String, label: String, address: String?) async throws -> String {
    var args: WireArgs = ["sessionToken": .string(token), "label": .string(label)]
    if let address, !address.isEmpty { args["address"] = .string(address) }
    return try await transport.mutation(ConvexFunction.unitsCreate, args: args)
  }

  public func tenants(token: String) -> AsyncThrowingStream<[TenantItem], Error> {
    transport.subscribe(ConvexFunction.tenantsList, args: ["sessionToken": .string(token)])
  }

  public func createTenant(token: String, name: String, phone: String) async throws -> String {
    try await transport.mutation(
      ConvexFunction.tenantsCreate, args: ["sessionToken": .string(token), "name": .string(name), "phone": .string(phone)])
  }

  public func bankAccounts(token: String) -> AsyncThrowingStream<[BankAccount], Error> {
    transport.subscribe(ConvexFunction.bankAccountsListMine, args: ["sessionToken": .string(token)])
  }

  public func registerBankAccount(token: String, account: NewBankAccount) async throws -> String {
    try await transport.mutation(
      ConvexFunction.bankAccountsRegister,
      args: [
        "sessionToken": .string(token),
        "alias": .string(account.alias),
        "holderName": .string(account.holderName),
        "clabe": .string(account.clabe),
        "entity": .string(account.entity.rawValue),
      ])
  }

  public func cobrarAhora(token: String, chargeId: String, kind: AttemptKind) async throws -> String {
    let created: AttemptCreated = try await transport.mutation(
      ConvexFunction.cobrarAhora,
      args: ["sessionToken": .string(token), "chargeId": .string(chargeId), "kind": .string(kind.rawValue)])
    return created.attemptId
  }

  public func pagarPush(token: String, chargeId: String) async throws -> String {
    let created: AttemptCreated = try await transport.mutation(
      ConvexFunction.pagarPush, args: ["sessionToken": .string(token), "chargeId": .string(chargeId)])
    return created.attemptId
  }

  public func attempt(token: String, attemptId: String) -> AsyncThrowingStream<PaymentAttempt, Error> {
    transport.subscribe(
      ConvexFunction.attemptsGet, args: ["sessionToken": .string(token), "attemptId": .string(attemptId)])
  }

  public func simulatePayment(token: String, attemptId: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.simulatePayment, args: ["sessionToken": .string(token), "attemptId": .string(attemptId)])
  }

  public func receipt(token: String, chargeId: String) -> AsyncThrowingStream<Receipt, Error> {
    transport.subscribe(
      ConvexFunction.receiptsGet, args: ["sessionToken": .string(token), "chargeId": .string(chargeId)])
  }

  // MARK: Milestone 3

  public func myScore(token: String) -> AsyncThrowingStream<MyScore, Error> {
    transport.subscribe(ConvexFunction.scoreMine, args: ["sessionToken": .string(token)])
  }

  public func sampleReport() -> AsyncThrowingStream<LenderReport, Error> {
    transport.subscribe(ConvexFunction.reportsSample, args: [:])
  }

  public func shareConsent() -> AsyncThrowingStream<ShareConsent, Error> {
    transport.subscribe(ConvexFunction.shareLinksConsent, args: [:])
  }

  public func createShareLink(token: String, label: String?) async throws -> ShareLinkCreated {
    var args: WireArgs = ["sessionToken": .string(token), "consent": .bool(true)]
    if let label, !label.isEmpty { args["label"] = .string(label) }
    return try await transport.mutation(ConvexFunction.shareLinksCreate, args: args)
  }

  public func shareLinks(token: String) -> AsyncThrowingStream<[ShareLinkItem], Error> {
    transport.subscribe(ConvexFunction.shareLinksListMine, args: ["sessionToken": .string(token)])
  }

  public func revokeShareLink(token: String, shareLinkId: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.shareLinksRevoke, args: ["sessionToken": .string(token), "shareLinkId": .string(shareLinkId)])
  }

  public func createInvite(token: String, invite: NewInvite) async throws -> InviteCreated {
    var args: WireArgs = [
      "sessionToken": .string(token),
      "landlordPhone": .string(invite.landlordPhone),
      "unitLabel": .string(invite.unitLabel),
      "rentCentavos": .number(Double(invite.rentCentavos)),
      "dueDay": .number(Double(invite.dueDay)),
      "startDate": .string(invite.startDate),
    ]
    if let name = invite.landlordName, !name.isEmpty { args["landlordName"] = .string(name) }
    return try await transport.mutation(ConvexFunction.invitesCreate, args: args)
  }

  public func sentInvites(token: String) -> AsyncThrowingStream<[SentInvite], Error> {
    transport.subscribe(ConvexFunction.invitesListMine, args: ["sessionToken": .string(token)])
  }

  public func revokeInvite(token: String, inviteId: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.invitesRevoke, args: ["sessionToken": .string(token), "inviteId": .string(inviteId)])
  }

  public func receivedInvites(token: String) -> AsyncThrowingStream<[ReceivedInvite], Error> {
    transport.subscribe(ConvexFunction.invitesListForMe, args: ["sessionToken": .string(token)])
  }

  public func acceptInvite(token: String, inviteId: String, bankAccountId: String) async throws -> String {
    let accepted: InviteAccepted = try await transport.mutation(
      ConvexFunction.invitesAccept,
      args: ["sessionToken": .string(token), "inviteId": .string(inviteId), "bankAccountId": .string(bankAccountId)])
    return accepted.leaseId
  }

  public func declineInvite(token: String, inviteId: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.invitesDecline, args: ["sessionToken": .string(token), "inviteId": .string(inviteId)])
  }

  public func chargeDetail(token: String, chargeId: String) -> AsyncThrowingStream<ChargeDetail, Error> {
    transport.subscribe(
      ConvexFunction.chargesGetForLandlord, args: ["sessionToken": .string(token), "chargeId": .string(chargeId)])
  }

  public func declarePayment(
    token: String, chargeId: String, paidDate: String, method: DeclaredMethod, note: String?
  ) async throws -> String {
    var args: WireArgs = [
      "sessionToken": .string(token), "chargeId": .string(chargeId), "paidDate": .string(paidDate),
      "method": .string(method.rawValue),
    ]
    if let note, !note.isEmpty { args["note"] = .string(note) }
    let created: DeclaredCreated = try await transport.mutation(ConvexFunction.declaredDeclare, args: args)
    return created.declaredPaymentId
  }

  public func undoDeclaredPayment(token: String, chargeId: String) async throws -> ChargeStatus {
    let result: UndoResult = try await transport.mutation(
      ConvexFunction.declaredUndo, args: ["sessionToken": .string(token), "chargeId": .string(chargeId)])
    return result.status
  }

  public func tenantLink(token: String, leaseId: String) -> AsyncThrowingStream<TenantLink?, Error> {
    transport.subscribe(
      ConvexFunction.tenantLinksGetForLease, args: ["sessionToken": .string(token), "leaseId": .string(leaseId)])
  }

  public func regenerateTenantLink(token: String, leaseId: String) async throws -> TenantLink {
    try await transport.mutation(
      ConvexFunction.tenantLinksRegenerate, args: ["sessionToken": .string(token), "leaseId": .string(leaseId)])
  }

  public func updateTenant(token: String, tenantId: String, name: String?, phone: String?) async throws {
    var args: WireArgs = ["sessionToken": .string(token), "tenantId": .string(tenantId)]
    if let name { args["name"] = .string(name) }
    if let phone { args["phone"] = .string(phone) }
    let _: WireNull? = try await transport.mutation(ConvexFunction.tenantsUpdate, args: args)
  }

  public func updateLease(token: String, leaseId: String, changes: LeaseChanges) async throws {
    var args: WireArgs = ["sessionToken": .string(token), "leaseId": .string(leaseId)]
    if let rent = changes.rentCentavos { args["rentCentavos"] = .number(Double(rent)) }
    if let dueDay = changes.dueDay { args["dueDay"] = .number(Double(dueDay)) }
    if let accountId = changes.bankAccountId { args["bankAccountId"] = .string(accountId) }
    let _: WireNull? = try await transport.mutation(ConvexFunction.leasesUpdate, args: args)
  }

  public func endLease(token: String, leaseId: String, endDate: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.leasesEnd,
      args: ["sessionToken": .string(token), "leaseId": .string(leaseId), "endDate": .string(endDate)])
  }

  public func createExtraCharge(token: String, charge: NewExtraCharge) async throws -> String {
    var args: WireArgs = [
      "sessionToken": .string(token),
      "leaseId": .string(charge.leaseId),
      "category": .string(charge.category.rawValue),
      "amountCentavos": .number(Double(charge.amountCentavos)),
      "dueDate": .string(charge.dueDate),
    ]
    if let label = charge.label { args["label"] = .string(label) }
    return try await transport.mutation(ConvexFunction.chargesCreateExtra, args: args)
  }

  public func deleteExtraCharge(token: String, chargeId: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.chargesDeleteExtra, args: ["sessionToken": .string(token), "chargeId": .string(chargeId)])
  }

  public func registerPush(token: String, deviceToken: String, environment: PushEnvironment) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.pushRegister,
      args: [
        "sessionToken": .string(token), "token": .string(deviceToken), "environment": .string(environment.rawValue),
      ])
  }

  public func unregisterPush(token: String, deviceToken: String) async throws {
    let _: WireNull? = try await transport.mutation(
      ConvexFunction.pushUnregister, args: ["sessionToken": .string(token), "token": .string(deviceToken)])
  }
}
