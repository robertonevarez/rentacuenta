import Foundation

/// Everything the app asks of the backend. `ConvexAPI` is the live implementation and `FakeAPI`
/// backs previews, unit tests and UI tests.
public protocol RentacuentaAPI: Sendable {
  /// Sends (or, in the backend's static demo mode, pretends to send) a 6-digit SMS code.
  func requestCode(phone: String) async throws -> CodeRequest
  func verifyCode(phone: String, code: String) async throws -> VerifyOutcome
  func completeSignUp(signupToken: String, name: String) async throws -> AuthSuccess
  func logOut(token: String) async throws
  func me(token: String) -> AsyncThrowingStream<MeInfo, Error>
  /// The backend's Mexico City date, "YYYY-MM-DD" (the demo can move it).
  func today(token: String) -> AsyncThrowingStream<String, Error>

  func charges(token: String, period: String?) -> AsyncThrowingStream<ChargesPage, Error>
  /// The lease's last 12 charges, newest first.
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

  /// Landlord: sends a CoDi request for a charge to the tenant's celular (`push`) or makes a code to
  /// show (`qr`). Returns the attempt id; for a QR it may be an open one.
  func cobrarAhora(token: String, chargeId: String, kind: AttemptKind) async throws -> String
  /// Tenant: sends a CoDi request for a charge to the caller's own celular. Returns the attempt id.
  func pagarPush(token: String, chargeId: String) async throws -> String
  func attempt(token: String, attemptId: String) -> AsyncThrowingStream<PaymentAttempt, Error>
  /// Only works while the backend runs fake Pey (`MeInfo.fakePey`).
  func simulatePayment(token: String, attemptId: String) async throws
  func receipt(token: String, chargeId: String) -> AsyncThrowingStream<Receipt, Error>
}

/// Convex function names, from docs/architecture.md section 8.
public enum ConvexFunction {
  public static let requestCode = "auth:requestCode"
  public static let verifyCode = "auth:verifyCode"
  public static let completeSignUp = "auth:completeSignUp"
  public static let logOut = "auth:logOut"
  public static let me = "auth:me"
  public static let today = "appState:today"
  public static let chargesForLandlord = "charges:listForLandlord"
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
}

public struct ConvexAPI: RentacuentaAPI {
  let transport: any ConvexTransport
  let deviceLabel: String?

  public init(transport: any ConvexTransport, deviceLabel: String? = nil) {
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

  public func logOut(token: String) async throws {
    let _: WireNull? = try await transport.mutation(ConvexFunction.logOut, args: ["sessionToken": .string(token)])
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
}
