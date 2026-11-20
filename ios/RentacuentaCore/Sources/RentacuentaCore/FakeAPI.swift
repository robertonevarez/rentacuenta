import Foundation

/// In-memory backend with live subscriptions. Mirrors the rules of the Convex functions closely
/// enough for previews, unit tests and UI tests.
public final class FakeAPI: RentacuentaAPI, @unchecked Sendable {
  public enum Seed: String, Sendable {
    /// No users at all.
    case empty
    /// Roberto (5512345678) with nothing set up. Every phone signs in with `demoCode`.
    case landlord
    /// Roberto with an active CLABE, one unit, one tenant and a lease with this month's charge.
    case landlordWithLease
    /// Roberto pays María Fernández's rent and collects none.
    case tenant
    /// `landlordWithLease` plus the rent Roberto pays María.
    case both
  }

  public static let demoPhone = "5512345678"
  /// The fixed SMS code, as the backend's static SMS mode returns it.
  public static let demoCode = "123456"

  struct User {
    var id: String
    var phone: String
    var name: String
  }

  struct Lease {
    var id: String
    var landlordId: String
    var unitId: String
    var tenantId: String
    var bankAccountId: String
    var rentCentavos: Int
    var dueDay: Int
    var startDate: String
  }

  struct Charge {
    var id: String
    var leaseId: String
    var landlordId: String
    var period: String
    var dueDate: String
    var amountCentavos: Int
    var status: ChargeStatus
    var paidDate: String? = nil
    var paidVia: String? = nil
    var trackingKey: String? = nil
    var codiFolio: String? = nil
  }

  struct Attempt {
    var id: String
    var chargeId: String
    var kind: AttemptKind
    var status: AttemptStatus
    var qrString: String? = nil
    var expiresAt: Date? = nil
    var failureCode: String? = nil
    var paidAt: Date? = nil
  }

  struct State {
    var users: [User] = []
    var sessions: [String: String] = [:]
    /// Open SMS codes by phone, with wrong attempts so far.
    var codeAttempts: [String: Int] = [:]
    /// Sign-up tokens of verified new phones.
    var signupTokens: [String: String] = [:]
    var units: [(landlordId: String, item: UnitItem)] = []
    var tenants: [(landlordId: String, item: TenantItem)] = []
    var accounts: [(landlordId: String, item: BankAccount)] = []
    var leases: [Lease] = []
    var charges: [Charge] = []
    var attempts: [Attempt] = []
    var nextId = 1

    mutating func newId(_ prefix: String) -> String {
      defer { nextId += 1 }
      return "\(prefix)_\(nextId)"
    }
  }

  private let lock = NSLock()
  private var state = State()
  private var watchers: [UUID: @Sendable () -> Void] = [:]
  private let now: @Sendable () -> Date
  private let bankActivationDelay: Duration?
  private let latency: Duration
  private let fakePey: Bool
  private let attemptActivationDelay: Duration?
  /// How long a CoDi request stays open once pending, as Pey's 10 minutes.
  public static let attemptLifetime: TimeInterval = 600

  /// - Parameters:
  ///   - bankActivationDelay: how long a new CLABE stays PENDING before turning ACTIVE; nil keeps it PENDING.
  ///   - latency: artificial delay on every mutation, to show progress UI in previews.
  ///   - fakePey: what `me` reports as `fakePey`, which lets the payment sheets offer "Simular pago".
  ///   - attemptActivationDelay: how long a new CoDi request stays `created` before turning `pending`;
  ///     nil keeps it `created`.
  public init(
    seed: Seed = .landlord,
    now: @escaping @Sendable () -> Date = { Date() },
    bankActivationDelay: Duration? = .seconds(2),
    latency: Duration = .zero,
    fakePey: Bool = true,
    attemptActivationDelay: Duration? = .milliseconds(300)
  ) {
    self.now = now
    self.bankActivationDelay = bankActivationDelay
    self.latency = latency
    self.fakePey = fakePey
    self.attemptActivationDelay = attemptActivationDelay
    applySeed(seed)
  }

  // MARK: - Plumbing

  private func locked<T>(_ body: (inout State) throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body(&state)
  }

  private func notify() {
    let all = lock.withLock { Array(watchers.values) }
    all.forEach { $0() }
  }

  private func mutate<T>(_ body: (inout State) throws -> T) async throws -> T {
    if latency > .zero { try await Task.sleep(for: latency) }
    let result = try locked(body)
    notify()
    return result
  }

  private func stream<T: Sendable>(
    token: String, _ compute: @escaping @Sendable (State, User) throws -> T
  ) -> AsyncThrowingStream<T, Error> {
    AsyncThrowingStream { continuation in
      let id = UUID()
      let emit: @Sendable () -> Void = { [weak self] in
        guard let self else { return }
        let result: Result<T, Error> = self.locked { state in
          Result {
            guard let user = Self.user(for: token, in: state) else { throw APIError.app(code: APIError.unauthorizedCode) }
            return try compute(state, user)
          }
        }
        switch result {
        case .success(let value): continuation.yield(value)
        case .failure(let error): continuation.finish(throwing: error)
        }
      }
      lock.withLock { watchers[id] = emit }
      continuation.onTermination = { [weak self] _ in
        guard let self else { return }
        self.lock.withLock { _ = self.watchers.removeValue(forKey: id) }
      }
      emit()
    }
  }

  private static func user(for token: String, in state: State) -> User? {
    guard let userId = state.sessions[token] else { return nil }
    return state.users.first { $0.id == userId }
  }

  private static func requireUser(_ token: String, _ state: State) throws -> User {
    guard let user = user(for: token, in: state) else { throw APIError.app(code: APIError.unauthorizedCode) }
    return user
  }

  private func today() -> String { MXDate.string(from: now()) }

  private static func publicUser(_ u: User) -> UserSummary {
    UserSummary(id: u.id, phone: u.phone, name: u.name)
  }

  // MARK: - Auth

  public func requestCode(phone: String) async throws -> CodeRequest {
    try await mutate { state in
      guard Phone.isValid(phone), phone.count == Phone.length else { throw APIError.app(code: "TELEFONO_INVALIDO") }
      state.codeAttempts[phone] = 0
      return CodeRequest(isNewUser: !state.users.contains { $0.phone == phone }, demoCode: Self.demoCode)
    }
  }

  public func verifyCode(phone: String, code: String) async throws -> VerifyOutcome {
    try await mutate { state in
      guard let attempts = state.codeAttempts[phone] else { return .expired }
      guard code == Self.demoCode else {
        if attempts + 1 >= 5 {
          state.codeAttempts.removeValue(forKey: phone)
          return .expired
        }
        state.codeAttempts[phone] = attempts + 1
        return .wrongCode(attemptsLeft: 5 - (attempts + 1))
      }
      state.codeAttempts.removeValue(forKey: phone)
      if let user = state.users.first(where: { $0.phone == phone }) {
        let token = "fake_session_\(UUID().uuidString)"
        state.sessions[token] = user.id
        return .signedIn(AuthSuccess(sessionToken: token, user: Self.publicUser(user)))
      }
      let signupToken = "fake_signup_\(UUID().uuidString)"
      state.signupTokens[signupToken] = phone
      return .needsName(signupToken: signupToken)
    }
  }

  public func completeSignUp(signupToken: String, name: String) async throws -> AuthSuccess {
    try await mutate { state in
      let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard let phone = state.signupTokens.removeValue(forKey: signupToken) else {
        throw APIError.app(code: "CODIGO_VENCIDO")
      }
      guard !state.users.contains(where: { $0.phone == phone }) else { throw APIError.app(code: "TELEFONO_REGISTRADO") }
      let user = User(id: state.newId("users"), phone: phone, name: name)
      state.users.append(user)
      for i in state.tenants.indices where state.tenants[i].item.phone == phone {
        let t = state.tenants[i].item
        state.tenants[i].item = TenantItem(id: t.id, name: t.name, phone: t.phone, hasAccount: true, activeLeaseIds: t.activeLeaseIds)
      }
      let token = "fake_session_\(UUID().uuidString)"
      state.sessions[token] = user.id
      return AuthSuccess(sessionToken: token, user: Self.publicUser(user))
    }
  }

  public func logOut(token: String) async throws {
    try await mutate { state in _ = state.sessions.removeValue(forKey: token) }
  }

  public func me(token: String) -> AsyncThrowingStream<MeInfo, Error> {
    stream(token: token) { state, user in
      let isLandlord =
        state.units.contains { $0.landlordId == user.id } || state.accounts.contains { $0.landlordId == user.id }
        || state.leases.contains { $0.landlordId == user.id }
      let isTenant = state.tenants.contains { $0.item.phone == user.phone }
      return MeInfo(
        user: Self.publicUser(user), isLandlord: isLandlord, isTenant: isTenant, fakePey: self.fakePey)
    }
  }

  public func today(token: String) -> AsyncThrowingStream<String, Error> {
    let now = self.now
    return stream(token: token) { _, _ in MXDate.string(from: now()) }
  }

  // MARK: - Landlord

  public func charges(token: String, period: String?) -> AsyncThrowingStream<ChargesPage, Error> {
    let today = today()
    return stream(token: token) { state, user in
      let period = period ?? MXDate.period(of: today)
      func row(_ charge: Charge) -> ChargeRow? {
        guard let lease = state.leases.first(where: { $0.id == charge.leaseId }) else { return nil }
        let unit = state.units.first { $0.item.id == lease.unitId }?.item
        let tenant = state.tenants.first { $0.item.id == lease.tenantId }?.item
        let status = Self.effectiveStatus(charge, today: today)
        return ChargeRow(
          id: charge.id, leaseId: lease.id, unitLabel: unit?.label ?? "", tenantName: tenant?.name ?? "",
          period: charge.period, dueDate: charge.dueDate, amountCentavos: charge.amountCentavos, status: status,
          paidVia: status == .paid ? (charge.paidVia ?? "codi") : nil, paidDate: charge.paidDate,
          latestAttempt: Self.latestAttempt(of: charge.id, in: state))
      }
      let mine = state.charges.filter { $0.landlordId == user.id }
      let rows = mine.filter { $0.period == period }.compactMap(row)
        .sorted { ($0.dueDate, $0.unitLabel) < ($1.dueDate, $1.unitLabel) }
      // Every fake lease is active, so every earlier unpaid charge is overdue.
      let overdue = mine.filter { $0.period < period && $0.status != .paid }.compactMap(row)
        .sorted { ($0.dueDate, $0.unitLabel) < ($1.dueDate, $1.unitLabel) }
      return ChargesPage(today: today, period: period, rows: rows, overdue: overdue)
    }
  }

  public func leaseCharges(token: String, leaseId: String) -> AsyncThrowingStream<[LeaseCharge], Error> {
    let today = today()
    return stream(token: token) { state, user in
      guard state.leases.contains(where: { $0.id == leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      return Self.history(of: leaseId, in: state, today: today)
    }
  }

  public func tenantRentals(token: String) -> AsyncThrowingStream<[TenantRental], Error> {
    let today = today()
    return stream(token: token) { state, user in
      let mine = Set(state.tenants.filter { $0.item.phone == user.phone }.map(\.item.id))
      return state.leases.filter { mine.contains($0.tenantId) }
        .map { lease in
          TenantRental(
            leaseId: lease.id, unitLabel: state.units.first { $0.item.id == lease.unitId }?.item.label ?? "",
            landlordName: state.users.first { $0.id == lease.landlordId }?.name ?? "",
            rentCentavos: lease.rentCentavos, dueDay: lease.dueDay, startDate: lease.startDate,
            charges: Self.history(of: lease.id, in: state, today: today))
        }
        .sorted { $0.unitLabel.localizedStandardCompare($1.unitLabel) == .orderedAscending }
    }
  }

  /// A lease's last 12 charges, newest first.
  private static func history(of leaseId: String, in state: State, today: String) -> [LeaseCharge] {
    state.charges
      .filter { $0.leaseId == leaseId }
      .sorted { $0.period > $1.period }
      .prefix(12)
      .map { charge in
        LeaseCharge(
          id: charge.id, period: charge.period, dueDate: charge.dueDate, amountCentavos: charge.amountCentavos,
          status: effectiveStatus(charge, today: today),
          paidVia: charge.status == .paid ? (charge.paidVia ?? "codi") : nil, paidDate: charge.paidDate,
          latestAttempt: latestAttempt(of: charge.id, in: state))
      }
  }

  private static func latestAttempt(of chargeId: String, in state: State) -> AttemptSummary? {
    guard let a = state.attempts.last(where: { $0.chargeId == chargeId }) else { return nil }
    return AttemptSummary(id: a.id, kind: a.kind.rawValue, status: a.status.rawValue, expiresAt: a.expiresAt)
  }

  /// Unpaid charges past their grace days read as late, as the backend's midnight job marks them.
  private static func effectiveStatus(_ charge: Charge, today: String) -> ChargeStatus {
    charge.status != .paid && today > MXDate.adding(days: 3, to: charge.dueDate) ? .late : charge.status
  }

  public func leases(token: String) -> AsyncThrowingStream<[LeaseItem], Error> {
    stream(token: token) { state, user in
      state.leases.filter { $0.landlordId == user.id }.map { lease in
        let tenant = state.tenants.first { $0.item.id == lease.tenantId }?.item
        let account = state.accounts.first { $0.item.id == lease.bankAccountId }?.item
        return LeaseItem(
          id: lease.id, unitId: lease.unitId,
          unitLabel: state.units.first { $0.item.id == lease.unitId }?.item.label ?? "",
          tenantId: lease.tenantId, tenantName: tenant?.name ?? "", tenantPhone: tenant?.phone ?? "",
          bankAccountId: lease.bankAccountId, bankAccountAlias: account?.alias ?? "",
          bankAccountStatus: account?.status ?? .error,
          rentCentavos: lease.rentCentavos, dueDay: lease.dueDay, startDate: lease.startDate)
      }
    }
  }

  public func createLease(token: String, lease input: NewLease) async throws -> String {
    let today = today()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let unitIndex = state.units.firstIndex(where: { $0.item.id == input.unitId && $0.landlordId == user.id }),
        let tenantIndex = state.tenants.firstIndex(where: { $0.item.id == input.tenantId && $0.landlordId == user.id }),
        let account = state.accounts.first(where: { $0.item.id == input.bankAccountId && $0.landlordId == user.id })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      guard account.item.status.isUsable else { throw APIError.app(code: "CUENTA_NO_VALIDA") }
      guard input.rentCentavos > 0, (1...31).contains(input.dueDay), MXDate.date(from: input.startDate) != nil else {
        throw APIError.app(code: "DATOS_INVALIDOS")
      }
      guard state.units[unitIndex].item.activeLeaseId == nil else { throw APIError.app(code: "UNIDAD_OCUPADA") }
      let lease = Lease(
        id: state.newId("leases"), landlordId: user.id, unitId: input.unitId, tenantId: input.tenantId,
        bankAccountId: input.bankAccountId, rentCentavos: input.rentCentavos, dueDay: input.dueDay,
        startDate: input.startDate)
      state.leases.append(lease)
      let unit = state.units[unitIndex].item
      state.units[unitIndex].item = UnitItem(id: unit.id, label: unit.label, address: unit.address, activeLeaseId: lease.id)
      let tenant = state.tenants[tenantIndex].item
      state.tenants[tenantIndex].item = TenantItem(
        id: tenant.id, name: tenant.name, phone: tenant.phone, hasAccount: tenant.hasAccount,
        activeLeaseIds: tenant.activeLeaseIds + [lease.id])
      let period = MXDate.period(of: today)
      if MXDate.period(of: input.startDate) <= period {
        state.charges.append(
          Charge(
            id: state.newId("charges"), leaseId: lease.id, landlordId: user.id, period: period,
            dueDate: MXDate.dueDate(period: period, dueDay: input.dueDay), amountCentavos: input.rentCentavos,
            status: .scheduled))
      }
      return lease.id
    }
  }

  public func units(token: String) -> AsyncThrowingStream<[UnitItem], Error> {
    stream(token: token) { state, user in
      state.units.filter { $0.landlordId == user.id && !$0.item.archived }.map(\.item)
        .sorted { $0.label.localizedCompare($1.label) == .orderedAscending }
    }
  }

  public func createUnit(token: String, label: String, address: String?) async throws -> String {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !label.isEmpty, label.count <= 80 else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let address = address?.trimmingCharacters(in: .whitespacesAndNewlines)
      let unit = UnitItem(id: state.newId("units"), label: label, address: address?.isEmpty == true ? nil : address)
      state.units.append((user.id, unit))
      return unit.id
    }
  }

  public func tenants(token: String) -> AsyncThrowingStream<[TenantItem], Error> {
    stream(token: token) { state, user in
      state.tenants.filter { $0.landlordId == user.id }.map(\.item)
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }
  }

  public func createTenant(token: String, name: String, phone: String) async throws -> String {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
      let phone = Phone.normalize(phone)
      guard !name.isEmpty, name.count <= 120 else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard phone.count == Phone.length else { throw APIError.app(code: "TELEFONO_INVALIDO") }
      guard phone != user.phone else { throw APIError.app(code: "TELEFONO_PROPIO") }
      guard !state.tenants.contains(where: { $0.landlordId == user.id && $0.item.phone == phone }) else {
        throw APIError.app(code: "INQUILINO_EXISTE")
      }
      let tenant = TenantItem(
        id: state.newId("tenants"), name: name, phone: phone, hasAccount: state.users.contains { $0.phone == phone })
      state.tenants.append((user.id, tenant))
      return tenant.id
    }
  }

  public func bankAccounts(token: String) -> AsyncThrowingStream<[BankAccount], Error> {
    stream(token: token) { state, user in
      state.accounts.filter { $0.landlordId == user.id }.map(\.item).reversed()
    }
  }

  public func registerBankAccount(token: String, account input: NewBankAccount) async throws -> String {
    let id: String = try await mutate { state in
      let user = try Self.requireUser(token, state)
      let alias = input.alias.trimmingCharacters(in: .whitespacesAndNewlines)
      let holder = input.holderName.trimmingCharacters(in: .whitespacesAndNewlines)
      let clabe = input.clabe.filter { !$0.isWhitespace }
      guard !alias.isEmpty, !holder.isEmpty else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard CLABE.isValid(clabe) else { throw APIError.app(code: "CLABE_INVALIDA") }
      let account = BankAccount(
        id: state.newId("bank_accounts"), alias: alias, holderName: holder, entity: input.entity, clabe: clabe,
        status: .pending, isPeyTestAccount: clabe == CLABE.peyTestClabe)
      state.accounts.append((user.id, account))
      return account.id
    }
    if let delay = bankActivationDelay {
      Task { [weak self] in
        try? await Task.sleep(for: delay)
        self?.setAccountStatus(id: id, status: .active)
      }
    }
    return id
  }

  // MARK: - Payments

  private enum Party { case landlord, tenant }

  /// Who the user is to a charge; NO_ENCONTRADO when neither.
  private static func party(_ user: User, charge: Charge, in state: State) throws -> Party {
    if charge.landlordId == user.id { return .landlord }
    if let lease = state.leases.first(where: { $0.id == charge.leaseId }),
      state.tenants.contains(where: { $0.item.id == lease.tenantId && $0.item.phone == user.phone })
    {
      return .tenant
    }
    throw APIError.app(code: "NO_ENCONTRADO")
  }

  private func isOpen(_ attempt: Attempt) -> Bool {
    attempt.status.isOpen && (attempt.expiresAt.map { $0 > now() } ?? true)
  }

  private func createAttempt(token: String, chargeId: String, kind: AttemptKind, as role: Party) async throws -> String {
    let id: String = try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let charge = state.charges.first(where: { $0.id == chargeId }),
        try Self.party(user, charge: charge, in: state) == role
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      guard charge.status != .paid else { throw APIError.app(code: "YA_PAGADO") }
      let open = state.attempts.filter { $0.chargeId == chargeId && isOpen($0) }
      if kind == .qr, let existing = open.last(where: { $0.kind == .qr }) { return existing.id }
      if kind == .push, open.contains(where: { $0.kind == .push }) { throw APIError.app(code: "SOLICITUD_PENDIENTE") }
      let attempt = Attempt(id: state.newId("payment_attempts"), chargeId: chargeId, kind: kind, status: .created)
      state.attempts.append(attempt)
      return attempt.id
    }
    if let delay = attemptActivationDelay {
      Task { [weak self] in
        try? await Task.sleep(for: delay)
        self?.activateAttempt(id: id)
      }
    }
    return id
  }

  public func cobrarAhora(token: String, chargeId: String, kind: AttemptKind) async throws -> String {
    try await createAttempt(token: token, chargeId: chargeId, kind: kind, as: .landlord)
  }

  public func pagarPush(token: String, chargeId: String) async throws -> String {
    try await createAttempt(token: token, chargeId: chargeId, kind: .push, as: .tenant)
  }

  public func attempt(token: String, attemptId: String) -> AsyncThrowingStream<PaymentAttempt, Error> {
    stream(token: token) { state, user in
      guard let a = state.attempts.first(where: { $0.id == attemptId }),
        let charge = state.charges.first(where: { $0.id == a.chargeId })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      _ = try Self.party(user, charge: charge, in: state)
      let lease = state.leases.first { $0.id == charge.leaseId }
      return PaymentAttempt(
        id: a.id, kind: a.kind, status: a.status, qrString: a.qrString, expiresAt: a.expiresAt,
        failureCode: a.failureCode, amountCentavos: charge.amountCentavos, chargeId: charge.id,
        chargeStatus: charge.status,
        tenantName: state.tenants.first { $0.item.id == lease?.tenantId }?.item.name ?? "",
        unitLabel: state.units.first { $0.item.id == lease?.unitId }?.item.label ?? "", paidAt: a.paidAt)
    }
  }

  public func simulatePayment(token: String, attemptId: String) async throws {
    let today = today()
    let paidAt = now()
    let fakePey = self.fakePey
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard fakePey else { throw APIError.app(code: "NO_AUTORIZADO") }
      guard let i = state.attempts.firstIndex(where: { $0.id == attemptId }),
        let c = state.charges.firstIndex(where: { $0.id == state.attempts[i].chargeId })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      _ = try Self.party(user, charge: state.charges[c], in: state)
      state.attempts[i].status = .paid
      state.attempts[i].paidAt = paidAt
      state.charges[c].status = .paid
      state.charges[c].paidDate = today
      state.charges[c].paidVia = "codi"
      state.charges[c].trackingKey = "FAKE\(attemptId.filter(\.isNumber))"
      state.charges[c].codiFolio = "CODI-\(attemptId.filter(\.isNumber))"
    }
  }

  public func receipt(token: String, chargeId: String) -> AsyncThrowingStream<Receipt, Error> {
    stream(token: token) { state, user in
      guard let charge = state.charges.first(where: { $0.id == chargeId }), charge.status == .paid,
        let paidDate = charge.paidDate
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      _ = try Self.party(user, charge: charge, in: state)
      let lease = state.leases.first { $0.id == charge.leaseId }
      let late = MXDate.days(from: charge.dueDate, to: paidDate)
      return Receipt(
        folio: "RC-\(String(format: "%04d", Int(charge.id.filter(\.isNumber)) ?? 0))",
        landlordName: state.users.first { $0.id == charge.landlordId }?.name ?? "",
        tenantName: state.tenants.first { $0.item.id == lease?.tenantId }?.item.name ?? "",
        unitLabel: state.units.first { $0.item.id == lease?.unitId }?.item.label ?? "",
        period: charge.period, amountCentavos: charge.amountCentavos, paidDate: paidDate,
        paidVia: charge.paidVia ?? "codi", dueDate: charge.dueDate, daysLate: late > 0 ? late : nil,
        trackingKey: charge.trackingKey, codiFolio: charge.codiFolio)
    }
  }

  /// Test hook: Pey accepts a CoDi request, which becomes pending for ten minutes.
  public func activateAttempt(id: String) {
    let expiresAt = now().addingTimeInterval(Self.attemptLifetime)
    locked { state in
      guard let i = state.attempts.firstIndex(where: { $0.id == id }), state.attempts[i].status == .created else {
        return
      }
      state.attempts[i].status = .pending
      state.attempts[i].expiresAt = expiresAt
      if state.attempts[i].kind == .qr {
        state.attempts[i].qrString = "codi://fake/\(id)?amount=\(state.charges.first { $0.id == state.attempts[i].chargeId }?.amountCentavos ?? 0)"
      }
    }
    notify()
  }

  /// Test hook: a CoDi request ends without a payment, `expired` or `failed` with a Pey code.
  public func endAttempt(id: String, status: AttemptStatus, failureCode: String? = nil) {
    locked { state in
      guard let i = state.attempts.firstIndex(where: { $0.id == id }) else { return }
      state.attempts[i].status = status
      state.attempts[i].failureCode = failureCode
    }
    notify()
  }

  /// Test hook: move a bank account to another status, as the Pey poll or webhook would.
  public func setAccountStatus(id: String, status: BankAccountStatus) {
    locked { state in
      guard let i = state.accounts.firstIndex(where: { $0.item.id == id }) else { return }
      let a = state.accounts[i].item
      state.accounts[i].item = BankAccount(
        id: a.id, alias: a.alias, holderName: a.holderName, entity: a.entity, clabe: a.clabe, status: status,
        errorMessage: status == .error ? "Error de registro en CoDi" : nil, isPeyTestAccount: a.isPeyTestAccount)
    }
    notify()
  }

  /// Test hook: a CoDi payment arrives for a charge, as the Pey webhook would report it.
  public func markChargePaid(id: String) {
    let today = today()
    locked { state in
      guard let i = state.charges.firstIndex(where: { $0.id == id }) else { return }
      state.charges[i].status = .paid
      state.charges[i].paidDate = today
      state.charges[i].paidVia = "codi"
    }
    notify()
  }

  /// Test hook: an unpaid charge, for example last month's rent that never arrived.
  public func markChargeUnpaid(id: String) {
    locked { state in
      guard let i = state.charges.firstIndex(where: { $0.id == id }) else { return }
      state.charges[i].status = .scheduled
      state.charges[i].paidDate = nil
      state.charges[i].paidVia = nil
    }
    notify()
  }

  /// Test hook: a signed-in token for the seeded landlord.
  public func makeSession(phone: String = FakeAPI.demoPhone) -> String? {
    locked { state in
      guard let user = state.users.first(where: { $0.phone == phone }) else { return nil }
      let token = "fake_session_\(UUID().uuidString)"
      state.sessions[token] = user.id
      return token
    }
  }

  /// Test hook: drop every session, as if they all expired.
  public func expireAllSessions() {
    locked { $0.sessions.removeAll() }
    notify()
  }

  // MARK: - Seed

  private func applySeed(_ seed: Seed) {
    guard seed != .empty else { return }
    let today = today()
    let dueDay = MXDate.day(of: now())
    locked { state in
      let roberto = User(id: state.newId("users"), phone: Self.demoPhone, name: "Roberto Nevárez")
      state.users.append(roberto)
      if seed == .landlordWithLease || seed == .both {
        Self.seedRental(
          in: &state, landlord: roberto, accountAlias: "Cuenta de rentas", leaseId: "leases_seed", unitLabel: "Depto 3",
          address: "Av. Juárez 120", tenantName: "Ana López", tenantPhone: "5598765432", rentCentavos: 1_250_000,
          dueDay: dueDay, today: today)
      }
      if seed == .tenant || seed == .both {
        let maria = User(id: state.newId("users"), phone: "5587654321", name: "María Fernández")
        state.users.append(maria)
        Self.seedRental(
          in: &state, landlord: maria, accountAlias: "Rentas", leaseId: "leases_paying", unitLabel: "Casa Coyoacán",
          address: nil, tenantName: roberto.name, tenantPhone: roberto.phone, rentCentavos: 980_000,
          dueDay: min(dueDay + 3, 28), today: today)
      }
    }
  }

  /// An active CLABE, a unit, a tenant and a year-old lease: five months paid on the due date, so
  /// the rental detail has history, and this month's charge still scheduled.
  private static func seedRental(
    in state: inout State, landlord: User, accountAlias: String, leaseId: String, unitLabel: String, address: String?,
    tenantName: String, tenantPhone: String, rentCentavos: Int, dueDay: Int, today: String
  ) {
    let account = BankAccount(
      id: state.newId("bank_accounts"), alias: accountAlias, holderName: landlord.name, entity: .person,
      clabe: CLABE.peyTestClabe, status: .active, isPeyTestAccount: true)
    state.accounts.append((landlord.id, account))
    let unit = UnitItem(id: state.newId("units"), label: unitLabel, address: address, activeLeaseId: leaseId)
    state.units.append((landlord.id, unit))
    let tenant = TenantItem(
      id: state.newId("tenants"), name: tenantName, phone: tenantPhone,
      hasAccount: state.users.contains { $0.phone == tenantPhone }, activeLeaseIds: [leaseId])
    state.tenants.append((landlord.id, tenant))
    state.leases.append(
      Lease(
        id: leaseId, landlordId: landlord.id, unitId: unit.id, tenantId: tenant.id, bankAccountId: account.id,
        rentCentavos: rentCentavos, dueDay: dueDay, startDate: MXDate.adding(days: -365, to: today)))
    let period = MXDate.period(of: today)
    for back in (1...5).reversed() {
      let past = MXDate.addingMonths(-back, to: period)
      let due = MXDate.dueDate(period: past, dueDay: dueDay)
      state.charges.append(
        Charge(
          id: state.newId("charges"), leaseId: leaseId, landlordId: landlord.id, period: past, dueDate: due,
          amountCentavos: rentCentavos, status: .paid, paidDate: due, paidVia: "codi",
          trackingKey: "MBAN0100\(past.filter(\.isNumber))\(leaseId.count)", codiFolio: nil))
    }
    state.charges.append(
      Charge(
        id: state.newId("charges"), leaseId: leaseId, landlordId: landlord.id, period: period,
        dueDate: MXDate.dueDate(period: period, dueDay: dueDay), amountCentavos: rentCentavos, status: .scheduled))
  }
}
