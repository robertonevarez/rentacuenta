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
    /// `landlordWithLease` plus thirteen months of history for Historial: Luis's rental in Depto 5
    /// (a deposit, a water bill, a month paid without CoDi®, one paid late and last month unpaid) and
    /// Sofía's Estudio 2, which ended half a year ago. It spans two calendar years.
    case landlordHistory
  }

  public static let demoPhone = "5512345678"
  /// The fixed SMS code, as the backend's static SMS mode returns it.
  public static let demoCode = "123456"

  struct User {
    var id: String
    var phone: String
    var name: String
    /// Created by the seed, like the backend's `seeded` users: listed by `demoAccounts`.
    var seeded = false
    /// For the role word in `demoAccounts` ("Arrendadora", "Inquilina").
    var feminine = false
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
    var endDate: String? = nil
    var status = "active"

    /// `leaseAllowsPayment`: an ended lease still takes the charges due by its end date.
    func allowsPayment(of charge: Charge) -> Bool {
      if status == "active" { return true }
      return endDate.map { charge.dueDate <= $0 } ?? false
    }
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
    var kind: ChargeKind = .rent
    var category: ExtraCategory? = nil
    var label: String? = nil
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

  struct ShareLinkRow {
    var id: String
    var userId: String
    var label: String?
    var token: String
    var createdAt: Date
    var expiresAt: Date
    var revokedAt: Date? = nil
    var viewCount = 0
  }

  struct InviteRow {
    var id: String
    var fromUserId: String
    var landlordPhone: String
    var landlordName: String?
    var unitLabel: String
    var rentCentavos: Int
    var dueDay: Int
    var startDate: String
    var token: String
    var status: InviteStatus
    var createdAt: Date
    var expiresAt: Date
    var respondedAt: Date? = nil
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
    var shareLinks: [ShareLinkRow] = []
    var invites: [InviteRow] = []
    var declarations: [String: Declaration] = [:]
    var tenantLinks: [String: TenantLink] = [:]
    /// Tokens `renewSession` was called with, in order.
    var renewedTokens: [String] = []
    /// APNs device tokens by token: who they belong to and their environment, as `push_tokens`.
    var pushTokens: [String: (userId: String, environment: PushEnvironment)] = [:]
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
  private let staticSMS: Bool
  /// How long a CoDi® request stays open once pending, as Pey's 10 minutes.
  public static let attemptLifetime: TimeInterval = 600

  /// - Parameters:
  ///   - bankActivationDelay: how long a new CLABE stays PENDING before turning ACTIVE; nil keeps it PENDING.
  ///   - latency: artificial delay on every mutation, to show progress UI in previews.
  ///   - fakePey: what `me` reports as `fakePey`, which lets the payment sheets offer "Simular pago".
  ///   - attemptActivationDelay: how long a new CoDi® request stays `created` before turning `pending`;
  ///     nil keeps it `created`.
  ///   - staticSMS: the backend's static SMS mode: `requestCode` returns `demoCode` and
  ///     `demoAccounts` lists the seeded users. Off, it acts like live SMS (no code returned, no accounts).
  public init(
    seed: Seed = .landlord,
    now: @escaping @Sendable () -> Date = { Date() },
    bankActivationDelay: Duration? = .seconds(2),
    latency: Duration = .zero,
    fakePey: Bool = true,
    attemptActivationDelay: Duration? = .milliseconds(300),
    staticSMS: Bool = true
  ) {
    self.now = now
    self.bankActivationDelay = bankActivationDelay
    self.latency = latency
    self.fakePey = fakePey
    self.attemptActivationDelay = attemptActivationDelay
    self.staticSMS = staticSMS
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
    let phone = Phone.normalize(phone)
    return try await mutate { state in
      guard Phone.isValid(phone) else { throw APIError.app(code: "TELEFONO_INVALIDO") }
      state.codeAttempts[phone] = 0
      return CodeRequest(isNewUser: !state.users.contains { $0.phone == phone }, demoCode: staticSMS ? Self.demoCode : nil)
    }
  }

  public func verifyCode(phone: String, code: String) async throws -> VerifyOutcome {
    let phone = Phone.normalize(phone)
    return try await mutate { state in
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
      guard !name.isEmpty, TextLimit.fits(name, TextLimit.personName) else { throw APIError.app(code: "DATOS_INVALIDOS") }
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

  /// \`auth.demoAccounts\`: the seeded users while SMS is static (\`staticSMS\`), collectors first.
  public func demoAccounts() -> AsyncThrowingStream<[DemoAccount], Error> {
    let accounts: [DemoAccount] = staticSMS ? locked { Self.demoAccounts(in: $0) } : []
    return AsyncThrowingStream { continuation in
      continuation.yield(accounts)
      continuation.finish()
    }
  }

  private static func demoAccounts(in state: State) -> [DemoAccount] {
    let accounts = state.users.filter(\.seeded).map { user -> (rank: Int, account: DemoAccount) in
      let collected = state.leases.filter { $0.landlordId == user.id && $0.status == "active" }.count
      let paidUnits = state.leases.filter { lease in
        lease.status == "active"
          && state.tenants.contains { $0.item.id == lease.tenantId && $0.item.phone == user.phone }
      }.compactMap { lease in state.units.first { $0.item.id == lease.unitId }?.item.label }
      let (rank, role, detail): (Int, String, String) =
        if collected > 0 {
          (0, "arrendador", "\(user.feminine ? "Arrendadora" : "Arrendador") · \(collected) \(collected == 1 ? "renta" : "rentas")")
        } else if !paidUnits.isEmpty {
          (1, "inquilino", "\(user.feminine ? "Inquilina" : "Inquilino") · \(paidUnits.joined(separator: ", "))")
        } else {
          (2, "sin_rentas", "Sin rentas")
        }
      return (rank, DemoAccount(name: user.name, phone: user.phone, role: role, detail: detail))
    }
    return accounts.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.account)
  }
  public func logOut(token: String) async throws {
    try await mutate { state in _ = state.sessions.removeValue(forKey: token) }
  }

  /// Sessions last 30 days from the last renewal, as the backend's `SESSION_TTL_MS`.
  public func renewSession(token: String) async throws -> Date {
    let expiresAt = now().addingTimeInterval(30 * 86_400)
    locked { $0.renewedTokens.append(token) }
    return try await mutate { state in
      _ = try Self.requireUser(token, state)
      return expiresAt
    }
  }

  /// Test hook: the tokens `renewSession` was called with, in order.
  public var renewedTokens: [String] { locked { $0.renewedTokens } }

  public func me(token: String) -> AsyncThrowingStream<MeInfo, Error> {
    stream(token: token) { state, user in
      let isLandlord =
        state.units.contains { $0.landlordId == user.id } || state.accounts.contains { $0.landlordId == user.id }
        || state.leases.contains { $0.landlordId == user.id }
      let isTenant = state.tenants.contains { $0.item.phone == user.phone }
      let now = self.now()
      let invites = state.invites
        .filter { $0.landlordPhone == user.phone && Self.status(of: $0, now: now) == .pending }
        .reversed()
        .map { invite in
          PendingInvite(
            id: invite.id, fromName: state.users.first { $0.id == invite.fromUserId }?.name ?? "",
            unitLabel: invite.unitLabel, rentCentavos: invite.rentCentavos, dueDay: invite.dueDay,
            startDate: invite.startDate)
        }
      let sent = state.invites.filter { $0.fromUserId == user.id }
      return MeInfo(
        user: Self.publicUser(user), isLandlord: isLandlord, isTenant: isTenant, pendingInvites: Array(invites),
        sentInvitesTotal: sent.count, sentInvitesPending: sent.filter { Self.status(of: $0, now: now) == .pending }.count,
        fakePey: self.fakePey, today: MXDate.string(from: now))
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
      let mine = state.charges.filter { $0.landlordId == user.id }
      let rows = Self.monthRows(mine, period: period, in: state, today: today)
      // As the backend: every earlier unpaid month the tenant can still pay, ended rentals included.
      let overdue = mine.filter { charge in
        charge.period < period && charge.status != .paid
          && state.leases.first { $0.id == charge.leaseId }?.allowsPayment(of: charge) == true
      }
        .compactMap { Self.chargeRow($0, in: state, today: today) }
        .sorted { ($0.dueDate, $0.unitLabel) < ($1.dueDate, $1.unitLabel) }
      let hasHistory = mine.contains { $0.period < MXDate.period(of: today) }
      return ChargesPage(today: today, period: period, rows: rows, overdue: overdue, hasHistory: hasHistory)
    }
  }

  /// `charges.listForLandlordMonth`: the month's charges only, never Cobros' earlier unpaid months.
  public func monthCharges(token: String, period: String) -> AsyncThrowingStream<ChargesPage, Error> {
    let today = today()
    return stream(token: token) { state, user in
      guard period.count == 7, MXDate.monthTitle(period) != period else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let mine = state.charges.filter { $0.landlordId == user.id }
      return ChargesPage(today: today, period: period, rows: Self.monthRows(mine, period: period, in: state, today: today))
    }
  }

  /// `charges.historyForLandlord`: each month with charges through the current one, newest first,
  /// by the month the charge was due.
  public func chargeHistory(token: String) -> AsyncThrowingStream<ChargeHistory, Error> {
    let today = today()
    return stream(token: token) { state, user in
      let current = MXDate.period(of: today)
      let mine = state.charges.filter { $0.landlordId == user.id && $0.period <= current }
      let months = Dictionary(grouping: mine, by: \.period).map { period, charges in
        let statuses = charges.map { Self.effectiveStatus($0, today: today) }
        let paid = zip(charges, statuses).filter { $0.1 == .paid }.map(\.0)
        return HistoryMonth(
          period: period, collectedCentavos: paid.reduce(0) { $0 + $1.amountCentavos },
          dueCentavos: charges.reduce(0) { $0 + $1.amountCentavos }, chargeCount: charges.count,
          paidCount: paid.count, lateCount: statuses.filter { $0 == .late }.count)
      }
      .sorted { $0.period > $1.period }
      return ChargeHistory(today: today, period: current, months: months)
    }
  }

  private static func monthRows(_ charges: [Charge], period: String, in state: State, today: String) -> [ChargeRow] {
    charges.filter { $0.period == period }.compactMap { chargeRow($0, in: state, today: today) }
      .sorted { ($0.dueDate, $0.unitLabel) < ($1.dueDate, $1.unitLabel) }
  }

  private static func chargeRow(_ charge: Charge, in state: State, today: String) -> ChargeRow? {
    guard let lease = state.leases.first(where: { $0.id == charge.leaseId }) else { return nil }
    let unit = state.units.first { $0.item.id == lease.unitId }?.item
    let tenant = state.tenants.first { $0.item.id == lease.tenantId }?.item
    let status = effectiveStatus(charge, today: today)
    return ChargeRow(
      id: charge.id, leaseId: lease.id, unitLabel: unit?.label ?? "", tenantName: tenant?.name ?? "",
      period: charge.period, dueDate: charge.dueDate, amountCentavos: charge.amountCentavos, status: status,
      paidVia: status == .paid ? (charge.paidVia ?? "codi") : nil, paidDate: charge.paidDate,
      latestAttempt: latestAttempt(of: charge.id, in: state), leaseEnded: lease.status == "ended",
      kind: charge.kind, label: charge.label)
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
            endDate: lease.endDate, status: lease.status,
            charges: Self.history(of: lease.id, in: state, today: today, payableUnder: lease))
        }
        .sorted {
          guard $0.isActive == $1.isActive else { return $0.isActive }
          return $0.unitLabel.localizedStandardCompare($1.unitLabel) == .orderedAscending
        }
    }
  }

  /// A lease's last 12 rent charges, newest first, then its extras, newest due first. With
  /// `payableUnder`, each says whether its tenant may pay it.
  private static func history(
    of leaseId: String, in state: State, today: String, payableUnder lease: Lease? = nil
  ) -> [LeaseCharge] {
    let all = state.charges.filter { $0.leaseId == leaseId }
    let rent = all.filter { $0.kind == .rent }.sorted { $0.period > $1.period }.prefix(12)
    // A stable sort keeps the newest created first among extras due the same day.
    let extras = all.filter { $0.kind == .extra }.reversed().sorted { $0.dueDate > $1.dueDate }
    return (Array(rent) + extras).map { charge in
      LeaseCharge(
        id: charge.id, period: charge.period, dueDate: charge.dueDate, amountCentavos: charge.amountCentavos,
        status: effectiveStatus(charge, today: today),
        paidVia: charge.status == .paid ? (charge.paidVia ?? "codi") : nil, paidDate: charge.paidDate,
        latestAttempt: latestAttempt(of: charge.id, in: state),
        payable: lease.map { charge.status != .paid && $0.allowsPayment(of: charge) }, kind: charge.kind,
        label: charge.label)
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
          rentCentavos: lease.rentCentavos, dueDay: lease.dueDay, startDate: lease.startDate, endDate: lease.endDate,
          status: lease.status)
      }
    }
  }

  public func createLease(token: String, lease input: NewLease) async throws -> String {
    let today = today()
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let unitIndex = state.units.firstIndex(where: { $0.item.id == input.unitId && $0.landlordId == user.id }),
        let tenantIndex = state.tenants.firstIndex(where: { $0.item.id == input.tenantId && $0.landlordId == user.id }),
        let account = state.accounts.first(where: { $0.item.id == input.bankAccountId && $0.landlordId == user.id })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      try self.checkAccount(account.item, rentCentavos: input.rentCentavos)
      guard !state.units[unitIndex].item.archived else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard input.rentCentavos > 0, (1...31).contains(input.dueDay), MXDate.date(from: input.startDate) != nil else {
        throw APIError.app(code: "DATOS_INVALIDOS")
      }
      guard state.units[unitIndex].item.activeLeaseId == nil else { throw APIError.app(code: "UNIDAD_OCUPADA") }
      let lease = Lease(
        id: state.newId("leases"), landlordId: user.id, unitId: input.unitId, tenantId: input.tenantId,
        bankAccountId: input.bankAccountId, rentCentavos: input.rentCentavos, dueDay: input.dueDay,
        startDate: input.startDate)
      state.leases.append(lease)
      state.tenantLinks[lease.id] = Self.newTenantLink(now: now)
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

  /// `usableAccount`: Pey's test CLABE only moves $0.01 for real, so outside fake Pey it backs no other rent.
  private func checkAccount(_ account: BankAccount, rentCentavos: Int) throws {
    guard account.status.isUsable else { throw APIError.app(code: "CUENTA_NO_VALIDA") }
    if !fakePey, account.isPeyTestAccount, rentCentavos != 1 { throw APIError.app(code: "CLABE_DE_PRUEBA") }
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
      guard !label.isEmpty, TextLimit.fits(label, TextLimit.unitLabel) else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let address = address?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard TextLimit.fits(address ?? "", TextLimit.address) else { throw APIError.app(code: "DATOS_INVALIDOS") }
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
      guard !name.isEmpty, TextLimit.fits(name, TextLimit.personName) else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard Phone.isValid(phone) else { throw APIError.app(code: "TELEFONO_INVALIDO") }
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
      let leases = state.leases.filter { $0.status == "active" }
      return state.accounts.filter { $0.landlordId == user.id }.map(\.item).reversed().map { a in
        BankAccount(
          id: a.id, alias: a.alias, holderName: a.holderName, entity: a.entity, clabe: a.clabe, status: a.status,
          failure: a.failure, activeLeaseCount: leases.filter { $0.bankAccountId == a.id }.count,
          isPeyTestAccount: a.isPeyTestAccount)
      }
    }
  }

  public func registerBankAccount(token: String, account input: NewBankAccount) async throws -> String {
    let id: String = try await mutate { state in
      let user = try Self.requireUser(token, state)
      let alias = input.alias.trimmingCharacters(in: .whitespacesAndNewlines)
      let holder = input.holderName.trimmingCharacters(in: .whitespacesAndNewlines)
      let clabe = input.clabe.filter { !$0.isWhitespace }
      guard !alias.isEmpty, TextLimit.fits(alias, TextLimit.accountAlias), !holder.isEmpty,
        TextLimit.fits(holder, TextLimit.holderName)
      else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard CLABE.isValid(clabe) else { throw APIError.app(code: "CLABE_INVALIDA") }
      // A failed copy can be added again; that is how the landlord retries.
      guard !state.accounts.contains(where: { $0.landlordId == user.id && $0.item.clabe == clabe && $0.item.status.isUsable })
      else { throw APIError.app(code: "CLABE_REPETIDA") }
      let account = BankAccount(
        id: state.newId("bank_accounts"), alias: alias, holderName: holder, entity: input.entity, clabe: clabe,
        status: .registering, isPeyTestAccount: clabe == CLABE.peyTestClabe)
      state.accounts.append((user.id, account))
      return account.id
    }
    // As the backend: "Registrando" until the scheduled Pey call returns, then "En validación", then
    // (after `bankActivationDelay`) "Activa". A status set meanwhile, for example by a test, wins.
    let delay = bankActivationDelay
    Task { [weak self] in
      await Task.yield()
      self?.advanceAccount(id: id, from: [.registering], to: .pending)
      guard let delay else { return }
      try? await Task.sleep(for: delay)
      self?.advanceAccount(id: id, from: [.registering, .pending, .processing], to: .active)
    }
    return id
  }

  private func advanceAccount(id: String, from: Set<BankAccountStatus>, to status: BankAccountStatus) {
    let current = locked { state in state.accounts.first { $0.item.id == id }?.item.status }
    if let current, from.contains(current) { setAccountStatus(id: id, status: status) }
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
      if let lease = state.leases.first(where: { $0.id == charge.leaseId }),
        role == .landlord ? lease.status != "active" : !lease.allowsPayment(of: charge)
      {
        throw APIError.app(code: "RENTA_TERMINADA")
      }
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
        trackingKey: charge.trackingKey, codiFolio: charge.codiFolio, kind: charge.kind,
        concept: charge.kind == .extra ? (charge.category == .deposit ? "Depósito en garantía" : charge.label) : nil)
    }
  }

  /// Test hook: Pey accepts a CoDi® request, which becomes pending for ten minutes.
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

  /// Test hook: a CoDi® request ends without a payment, `expired` or `failed` with a Pey code.
  public func endAttempt(id: String, status: AttemptStatus, failureCode: String? = nil) {
    locked { state in
      guard let i = state.attempts.firstIndex(where: { $0.id == id }) else { return }
      state.attempts[i].status = status
      state.attempts[i].failureCode = failureCode
    }
    notify()
  }

  /// Test hook: move a bank account to another status, as the Pey poll or webhook would. An account
  /// that can't be used fails with `failure` (CoDi® rejected it, unless the test says otherwise).
  public func setAccountStatus(id: String, status: BankAccountStatus, failure: BankAccountFailure = .rejected) {
    locked { state in
      guard let i = state.accounts.firstIndex(where: { $0.item.id == id }) else { return }
      let a = state.accounts[i].item
      state.accounts[i].item = BankAccount(
        id: a.id, alias: a.alias, holderName: a.holderName, entity: a.entity, clabe: a.clabe, status: status,
        failure: status.isUsable ? nil : failure, isPeyTestAccount: a.isPeyTestAccount)
    }
    notify()
  }

  /// Test hook: the landlord ends a lease on `endDate`; the unit is free again and the tenant keeps
  /// it as history.
  public func endLease(id: String, endDate: String) {
    locked { state in
      guard let i = state.leases.firstIndex(where: { $0.id == id && $0.status == "active" }) else { return }
      state.leases[i].endDate = endDate
      Self.markEnded(index: i, in: &state)
    }
    notify()
  }

  /// Test hook: the landlord archives a unit with no active rental; `units` stops listing it, as
  /// `units:list` does without `includeArchived`.
  public func archiveUnit(id: String) {
    locked { state in
      guard let i = state.units.firstIndex(where: { $0.item.id == id && $0.item.activeLeaseId == nil }) else { return }
      let u = state.units[i].item
      state.units[i].item = UnitItem(id: u.id, label: u.label, address: u.address, archived: true)
    }
    notify()
  }

  /// Test hook: a CoDi® payment arrives for a charge, as the Pey webhook would report it.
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

  /// Test hook: sign-up tokens outlive their time, so `completeSignUp` says CODIGO_VENCIDO.
  public func expireSignupTokens() {
    locked { $0.signupTokens.removeAll() }
  }

  // MARK: - Milestone 3

  private static let webBase = "https://rentacuenta.com"

  /// 22 base64url characters, like the backend's 128-bit link tokens.
  private static func linkToken() -> String {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
    return String((0..<22).map { _ in alphabet.randomElement()! })
  }

  private static func newTenantLink(now: Date) -> TenantLink {
    let token = linkToken()
    return TenantLink(token: token, url: "\(webBase)/t/\(token)", createdAt: now)
  }

  /// The charges of every rental the user pays, with every landlord.
  private static func paidCharges(of user: User, in state: State) -> (hasRentals: Bool, charges: [Charge]) {
    let tenantIds = Set(state.tenants.filter { $0.item.phone == user.phone }.map(\.item.id))
    let leaseIds = Set(state.leases.filter { tenantIds.contains($0.tenantId) }.map(\.id))
    return (!tenantIds.isEmpty, state.charges.filter { leaseIds.contains($0.leaseId) && $0.kind == .rent })
  }

  /// `computeScore` from convex/lib/score.ts.
  static func computeScore(_ charges: [Charge], today: String, hasRentals: Bool) -> MyScore {
    let months: [ScoreMonth] = charges.compactMap { charge in
      let grace = MXDate.adding(days: 3, to: charge.dueDate)
      if charge.status == .paid {
        guard (charge.paidVia ?? "codi") == "codi", let paidDate = charge.paidDate else { return nil }
        let late = min(15, max(0, MXDate.days(from: charge.dueDate, to: paidDate)))
        return ScoreMonth(
          period: charge.period, dueDate: charge.dueDate, paidDate: paidDate, paid: true, onTime: paidDate <= grace,
          daysLate: late, amountCentavos: charge.amountCentavos)
      }
      guard today > grace else { return nil }
      return ScoreMonth(
        period: charge.period, dueDate: charge.dueDate, paid: false, onTime: false, daysLate: 15,
        amountCentavos: charge.amountCentavos)
    }
    .sorted { ($0.dueDate, $0.period) > ($1.dueDate, $1.period) }
    let n = months.count
    let o = months.filter(\.onTime).count
    let s = months.firstIndex { !$0.onTime } ?? n
    let l = months.reduce(0) { $0 + $1.daysLate }
    guard n > 0 else {
      return MyScore(
        today: today, hasRentals: hasRentals, score: nil, tier: "En construcción", streakMonths: s, totalDaysLate: l,
        months: months)
    }
    func round(_ num: Int, _ den: Int) -> Double { Double((20 * num + den) / (2 * den)) / 10 }
    let den = 360 * n
    let onTime = 40 * o * 360
    let history = 30 * min(n, 24) * 15 * n
    let streak = 20 * min(s, 12) * 30 * n
    let avgLate = 10 * (15 * n - l) * 24
    let score = round(onTime + history + streak + avgLate, den)
    let tier = n < 3 || score < 60 ? "En construcción" : score >= 80 ? "Excelente" : "Bueno"
    func plural(_ k: Int, _ one: String, _ many: String) -> String { "\(k) \(k == 1 ? one : many)" }
    let average = Double(l) / Double(n)
    let averageText = ScoreFormat.points(average)
    let components = [
      ScoreComponent(
        key: "onTime", label: "Pagos a tiempo", points: round(onTime, den), maxPoints: 40,
        explanation:
          "\(o) de \(plural(n, "mes pagado", "meses pagados")) a tiempo, a más tardar 3 días después de la fecha de pago."),
      ScoreComponent(
        key: "history", label: "Historial", points: round(history, den), maxPoints: 30,
        explanation: "\(plural(n, "mes", "meses")) de historial; cuentan hasta 24."),
      ScoreComponent(
        key: "streak", label: "Racha actual", points: round(streak, den), maxPoints: 20,
        explanation: "\(plural(s, "mes seguido", "meses seguidos")) a tiempo; cuentan hasta 12."),
      ScoreComponent(
        key: "avgLate", label: "Días de atraso", points: round(avgLate, den), maxPoints: 10,
        explanation:
          "En promedio, \(averageText) \(average == 1 ? "día" : "días") de atraso por mes. Con 0 días son 10 puntos; con 15 o más, 0."),
    ]
    return MyScore(
      today: today, hasRentals: hasRentals, score: score, tier: tier, monthsCounted: n, onTimeMonths: o,
      streakMonths: s, totalDaysLate: l, components: components, months: months)
  }

  /// The rentals the user pays (every lease of a tenant row with their celular) with their rent charges.
  private static func rentals(of user: User, in state: State) -> [(lease: Lease, charges: [Charge])] {
    let tenantIds = Set(state.tenants.filter { $0.item.phone == user.phone }.map(\.item.id))
    return state.leases.filter { tenantIds.contains($0.tenantId) }.map { lease in
      (lease, state.charges.filter { $0.leaseId == lease.id && $0.kind == .rent })
    }
  }

  /// `countedMonth(...) !== null` from convex/lib/score.ts.
  static func counts(_ charge: Charge, today: String) -> Bool {
    if charge.status == .paid { return (charge.paidVia ?? "codi") == "codi" && charge.paidDate != nil }
    return today > MXDate.adding(days: 3, to: charge.dueDate)
  }

  /// `scoreHistory` from convex/lib/score.ts.
  static func scoreHistory(_ charges: [Charge], today: String) -> [ScoreHistoryPoint] {
    let counted = charges.filter { counts($0, today: today) }
    return Set(counted.map(\.period)).sorted().map { period in
      let result = computeScore(counted.filter { $0.period <= period }, today: today, hasRentals: true)
      return ScoreHistoryPoint(period: period, score: result.score ?? 0, tier: result.tier)
    }
  }

  /// `nextChargeFor` from convex/lib/tenantScore.ts: the soonest-due month that does not count yet,
  /// or an active lease's next month. `replaces` is the id of the existing charge it stands for.
  static func nextCharge(_ rentals: [(lease: Lease, charges: [Charge])], today: String) -> (
    charge: Charge, replaces: String?
  )? {
    var candidates: [(charge: Charge, replaces: String?)] = []
    for (lease, charges) in rentals {
      let open = charges.filter {
        $0.status != .paid && today <= MXDate.adding(days: 3, to: $0.dueDate) && lease.allowsPayment(of: $0)
      }
      .sorted { $0.dueDate < $1.dueDate }
      if let first = open.first {
        candidates.append((first, first.id))
        continue
      }
      guard lease.status == "active" else { continue }
      var period: String
      if let newest = charges.map(\.period).max() {
        period = MXDate.addingMonths(1, to: newest)
      } else {
        period = MXDate.period(of: max(lease.startDate, today))
      }
      if MXDate.dueDate(period: period, dueDay: lease.dueDay) < lease.startDate {
        period = MXDate.addingMonths(1, to: period)
      }
      let dueDate = MXDate.dueDate(period: period, dueDay: lease.dueDay)
      if let end = lease.endDate, dueDate > end { continue }
      guard MXDate.adding(days: 3, to: dueDate) >= today else { continue }
      let upcoming = Charge(
        id: "next_\(lease.id)", leaseId: lease.id, landlordId: lease.landlordId, period: period, dueDate: dueDate,
        amountCentavos: lease.rentCentavos, status: .scheduled)
      candidates.append((upcoming, nil))
    }
    return candidates.min { ($0.charge.dueDate, $0.charge.period) < ($1.charge.dueDate, $1.charge.period) }
  }

  /// `scoreOutlook` from convex/lib/score.ts.
  static func nextStep(others: [Charge], next: Charge, today: String) -> ScoreNextStep {
    func paid(on date: String) -> MyScore {
      var month = next
      month.status = .paid
      month.paidVia = "codi"
      month.paidDate = date
      return computeScore(others + [month], today: today, hasRentals: true)
    }
    let onTime = paid(on: max(today, next.dueDate))
    let late = paid(on: MXDate.adding(days: 15, to: next.dueDate))
    return ScoreNextStep(
      period: next.period, dueDate: next.dueDate, amountCentavos: next.amountCentavos,
      scoreIfOnTime: onTime.score ?? 0, tierIfOnTime: onTime.tier, scoreIfLate: late.score ?? 0, tierIfLate: late.tier)
  }

  /// `score.mine`: the score with its history and next step.
  static func scoreDetails(of user: User, in state: State, today: String) -> MyScore {
    let rentals = rentals(of: user, in: state)
    let charges = rentals.flatMap(\.charges)
    let hasRentals = state.tenants.contains { $0.item.phone == user.phone }
    let base = computeScore(charges, today: today, hasRentals: hasRentals)
    let next = nextCharge(rentals, today: today).map { next in
      nextStep(others: charges.filter { $0.id != next.replaces }, next: next.charge, today: today)
    }
    return MyScore(
      today: base.today, hasRentals: base.hasRentals, score: base.score, tier: base.tier,
      monthsCounted: base.monthsCounted, onTimeMonths: base.onTimeMonths, streakMonths: base.streakMonths,
      totalDaysLate: base.totalDaysLate, components: base.components, months: base.months,
      history: scoreHistory(charges, today: today), nextStep: next)
  }

  /// `reports.sample`: Ana's thirteen months through CoDi®, the oldest 4 days late, due on the 1st.
  static func sampleReport(today: String) -> LenderReport {
    let current = MXDate.period(of: today)
    let charges = (0..<13).map { i -> Charge in
      let period = MXDate.addingMonths(i - 12, to: current)
      let due = MXDate.dueDate(period: period, dueDay: 1)
      return Charge(
        id: "sample_\(i)", leaseId: "sample", landlordId: "sample", period: period, dueDate: due,
        amountCentavos: 1_250_000, status: .paid, paidDate: MXDate.adding(days: i == 0 ? 4 : 0, to: due), paidVia: "codi")
    }
    var report = LenderReport(preview: computeScore(charges, today: today, hasRentals: true), tenantName: "Ana López")
    report.isSample = true
    return report
  }

  public func sampleReport() -> AsyncThrowingStream<LenderReport, Error> {
    let today = today()
    return AsyncThrowingStream { continuation in
      continuation.yield(Self.sampleReport(today: today))
      continuation.finish()
    }
  }

  public func myScore(token: String) -> AsyncThrowingStream<MyScore, Error> {
    let today = today()
    return stream(token: token) { state, user in
      Self.scoreDetails(of: user, in: state, today: today)
    }
  }

  public static let consentText =
    "Autorizo que quien tenga este enlace vea mi nombre, mi puntaje de renta y mis pagos verificados con CoDi® durante 30 días. No se comparten mi celular, mi dirección ni los datos de mi arrendador. Puedo desactivar el enlace cuando quiera."

  public func shareConsent() -> AsyncThrowingStream<ShareConsent, Error> {
    AsyncThrowingStream { continuation in
      continuation.yield(ShareConsent(version: "2026-11-21", text: Self.consentText))
      continuation.finish()
    }
  }

  public func createShareLink(token: String, label: String?) async throws -> ShareLinkCreated {
    let today = today()
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      let (hasRentals, charges) = Self.paidCharges(of: user, in: state)
      guard Self.computeScore(charges, today: today, hasRentals: hasRentals).score != nil else {
        throw APIError.app(code: "SIN_HISTORIAL")
      }
      let label = label?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard TextLimit.fits(label ?? "", TextLimit.shareLabel) else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let link = ShareLinkRow(
        id: state.newId("share_links"), userId: user.id, label: label?.isEmpty == false ? label : nil,
        token: Self.linkToken(), createdAt: now, expiresAt: now.addingTimeInterval(30 * 86_400))
      state.shareLinks.append(link)
      return ShareLinkCreated(
        shareLinkId: link.id, token: link.token, url: "\(Self.webBase)/r/\(link.token)", expiresAt: link.expiresAt)
    }
  }

  public func shareLinks(token: String) -> AsyncThrowingStream<[ShareLinkItem], Error> {
    stream(token: token) { [now] state, user in
      let now = now()
      return state.shareLinks.filter { $0.userId == user.id }.reversed().map { link in
        let status: ShareLinkStatus = link.revokedAt != nil ? .revoked : link.expiresAt <= now ? .expired : .active
        return ShareLinkItem(
          id: link.id, label: link.label, token: link.token, url: "\(Self.webBase)/r/\(link.token)", status: status,
          createdAt: link.createdAt, expiresAt: link.expiresAt, revokedAt: link.revokedAt, viewCount: link.viewCount)
      }
    }
  }

  public func revokeShareLink(token: String, shareLinkId: String) async throws {
    let now = now()
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let i = state.shareLinks.firstIndex(where: { $0.id == shareLinkId && $0.userId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      if state.shareLinks[i].revokedAt == nil { state.shareLinks[i].revokedAt = now }
    }
  }

  static func status(of invite: InviteRow, now: Date) -> InviteStatus {
    invite.status == .pending && invite.expiresAt <= now ? .expired : invite.status
  }

  public func createInvite(token: String, invite input: NewInvite) async throws -> InviteCreated {
    let today = today()
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      let phone = Phone.normalize(input.landlordPhone)
      guard phone.count == Phone.length, Phone.isValid(phone) else { throw APIError.app(code: "TELEFONO_INVALIDO") }
      guard phone != user.phone else { throw APIError.app(code: "TELEFONO_PROPIO") }
      let unitLabel = input.unitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
      let name = input.landlordName?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !unitLabel.isEmpty, TextLimit.fits(unitLabel, TextLimit.unitLabel),
        TextLimit.fits(name ?? "", TextLimit.personName), input.rentCentavos > 0, (1...31).contains(input.dueDay), MXDate.date(from: input.startDate) != nil,
        input.startDate >= MXDate.earliestStart(today: today, dueDay: input.dueDay),
        input.startDate <= MXDate.adding(days: 366, to: today)
      else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let invite = InviteRow(
        id: state.newId("invites"), fromUserId: user.id, landlordPhone: phone,
        landlordName: name?.isEmpty == false ? name : nil, unitLabel: unitLabel, rentCentavos: input.rentCentavos,
        dueDay: input.dueDay, startDate: input.startDate, token: Self.linkToken(), status: .pending, createdAt: now,
        expiresAt: now.addingTimeInterval(14 * 86_400))
      state.invites.append(invite)
      return InviteCreated(
        inviteId: invite.id, token: invite.token, url: "\(Self.webBase)/i/\(invite.token)", expiresAt: invite.expiresAt)
    }
  }

  public func sentInvites(token: String) -> AsyncThrowingStream<[SentInvite], Error> {
    stream(token: token) { [now] state, user in
      let now = now()
      return state.invites.filter { $0.fromUserId == user.id }.reversed().map { i in
        SentInvite(
          id: i.id, landlordPhone: i.landlordPhone, landlordName: i.landlordName, unitLabel: i.unitLabel,
          rentCentavos: i.rentCentavos, dueDay: i.dueDay, startDate: i.startDate, status: Self.status(of: i, now: now),
          token: i.token, url: "\(Self.webBase)/i/\(i.token)", createdAt: i.createdAt, expiresAt: i.expiresAt,
          respondedAt: i.respondedAt)
      }
    }
  }

  public func revokeInvite(token: String, inviteId: String) async throws {
    let now = now()
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let i = state.invites.firstIndex(where: { $0.id == inviteId && $0.fromUserId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      let status = Self.status(of: state.invites[i], now: now)
      if status == .revoked { return }
      guard status == .pending else { throw APIError.app(code: "INVITACION_NO_DISPONIBLE") }
      state.invites[i].status = .revoked
      state.invites[i].respondedAt = now
    }
  }

  public func receivedInvites(token: String) -> AsyncThrowingStream<[ReceivedInvite], Error> {
    stream(token: token) { [now] state, user in
      let now = now()
      return state.invites
        .filter { $0.landlordPhone == user.phone && Self.status(of: $0, now: now) == .pending }
        .reversed()
        .map { i in
          let from = state.users.first { $0.id == i.fromUserId }
          return ReceivedInvite(
            id: i.id, fromName: from?.name ?? "", fromPhone: from?.phone ?? "", unitLabel: i.unitLabel,
            rentCentavos: i.rentCentavos, dueDay: i.dueDay, startDate: i.startDate, createdAt: i.createdAt,
            expiresAt: i.expiresAt)
        }
    }
  }

  /// The invite addressed to the user, still pending.
  private static func openInvite(_ inviteId: String, for user: User, in state: State, now: Date) throws -> Int {
    guard let i = state.invites.firstIndex(where: { $0.id == inviteId && $0.landlordPhone == user.phone }) else {
      throw APIError.app(code: "NO_ENCONTRADO")
    }
    guard status(of: state.invites[i], now: now) == .pending else {
      throw APIError.app(code: "INVITACION_NO_DISPONIBLE")
    }
    return i
  }

  public func acceptInvite(token: String, inviteId: String, bankAccountId: String) async throws -> String {
    let today = today()
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      let i = try Self.openInvite(inviteId, for: user, in: state, now: now)
      guard let account = state.accounts.first(where: { $0.item.id == bankAccountId && $0.landlordId == user.id })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      let invite = state.invites[i]
      try self.checkAccount(account.item, rentCentavos: invite.rentCentavos)
      guard let from = state.users.first(where: { $0.id == invite.fromUserId }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      guard from.phone != user.phone else { throw APIError.app(code: "TELEFONO_PROPIO") }
      let leaseId = state.newId("leases")
      let unit = UnitItem(id: state.newId("units"), label: invite.unitLabel, activeLeaseId: leaseId)
      state.units.append((user.id, unit))
      let tenantId: String
      if let t = state.tenants.firstIndex(where: { $0.landlordId == user.id && $0.item.phone == from.phone }) {
        let item = state.tenants[t].item
        tenantId = item.id
        state.tenants[t].item = TenantItem(
          id: item.id, name: item.name, phone: item.phone, hasAccount: true, activeLeaseIds: item.activeLeaseIds + [leaseId])
      } else {
        tenantId = state.newId("tenants")
        state.tenants.append(
          (user.id, TenantItem(id: tenantId, name: from.name, phone: from.phone, hasAccount: true, activeLeaseIds: [leaseId])))
      }
      let startDate = max(invite.startDate, MXDate.earliestStart(today: today, dueDay: invite.dueDay))
      state.leases.append(
        Lease(
          id: leaseId, landlordId: user.id, unitId: unit.id, tenantId: tenantId, bankAccountId: bankAccountId,
          rentCentavos: invite.rentCentavos, dueDay: invite.dueDay, startDate: startDate))
      state.tenantLinks[leaseId] = Self.newTenantLink(now: now)
      let period = MXDate.period(of: today)
      if MXDate.period(of: startDate) <= period {
        state.charges.append(
          Charge(
            id: state.newId("charges"), leaseId: leaseId, landlordId: user.id, period: period,
            dueDate: MXDate.dueDate(period: period, dueDay: invite.dueDay), amountCentavos: invite.rentCentavos,
            status: .scheduled))
      }
      state.invites[i].status = .accepted
      state.invites[i].respondedAt = now
      return leaseId
    }
  }

  public func declineInvite(token: String, inviteId: String) async throws {
    let now = now()
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      let i = try Self.openInvite(inviteId, for: user, in: state, now: now)
      state.invites[i].status = .declined
      state.invites[i].respondedAt = now
    }
  }

  public func chargeDetail(token: String, chargeId: String) -> AsyncThrowingStream<ChargeDetail, Error> {
    let today = today()
    return stream(token: token) { state, user in
      guard let charge = state.charges.first(where: { $0.id == chargeId && $0.landlordId == user.id }),
        let lease = state.leases.first(where: { $0.id == charge.leaseId })
      else { throw APIError.app(code: "NO_ENCONTRADO") }
      let status = Self.effectiveStatus(charge, today: today)
      let row = ChargeRow(
        id: charge.id, leaseId: lease.id,
        unitLabel: state.units.first { $0.item.id == lease.unitId }?.item.label ?? "",
        tenantName: state.tenants.first { $0.item.id == lease.tenantId }?.item.name ?? "", period: charge.period,
        dueDate: charge.dueDate, amountCentavos: charge.amountCentavos, status: status,
        paidVia: status == .paid ? (charge.paidVia ?? "codi") : nil, paidDate: charge.paidDate,
        latestAttempt: Self.latestAttempt(of: charge.id, in: state), leaseEnded: lease.status == "ended",
        kind: charge.kind, label: charge.label)
      let late = MXDate.days(from: charge.dueDate, to: charge.paidDate ?? today)
      return ChargeDetail(
        row: row, leaseActive: lease.status == "active", graceEndDate: MXDate.adding(days: 3, to: charge.dueDate),
        daysLate: late > 0 ? late : nil,
        declared: charge.paidVia == "declared" ? state.declarations[charge.id] : nil)
    }
  }

  public func declarePayment(
    token: String, chargeId: String, paidDate: String, method: DeclaredMethod, note: String?
  ) async throws -> String {
    let today = today()
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let c = state.charges.firstIndex(where: { $0.id == chargeId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      let note = note?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard MXDate.date(from: paidDate) != nil, paidDate <= today, TextLimit.fits(note ?? "", TextLimit.note) else {
        throw APIError.app(code: "DATOS_INVALIDOS")
      }
      guard state.charges[c].status != .paid else { throw APIError.app(code: "YA_PAGADO") }
      guard !state.attempts.contains(where: { $0.chargeId == chargeId && isOpen($0) }) else {
        throw APIError.app(code: "SOLICITUD_PENDIENTE")
      }
      state.charges[c].status = .paid
      state.charges[c].paidVia = "declared"
      state.charges[c].paidDate = paidDate
      state.declarations[chargeId] = Declaration(
        paidDate: paidDate, method: method, note: note?.isEmpty == false ? note : nil, declaredAt: now)
      return state.newId("declared_payments")
    }
  }

  public func undoDeclaredPayment(token: String, chargeId: String) async throws -> ChargeStatus {
    let today = today()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let c = state.charges.firstIndex(where: { $0.id == chargeId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      guard state.charges[c].status == .paid, state.charges[c].paidVia == "declared" else {
        throw APIError.app(code: "NO_DECLARADO")
      }
      state.charges[c].status = .scheduled
      state.charges[c].paidVia = nil
      state.charges[c].paidDate = nil
      state.declarations.removeValue(forKey: chargeId)
      return Self.effectiveStatus(state.charges[c], today: today)
    }
  }

  public func tenantLink(token: String, leaseId: String) -> AsyncThrowingStream<TenantLink?, Error> {
    stream(token: token) { state, user in
      guard state.leases.contains(where: { $0.id == leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      return state.tenantLinks[leaseId]
    }
  }

  public func regenerateTenantLink(token: String, leaseId: String) async throws -> TenantLink {
    let now = now()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard state.leases.contains(where: { $0.id == leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      let link = Self.newTenantLink(now: now)
      state.tenantLinks[leaseId] = link
      return link
    }
  }

  public func updateTenant(token: String, tenantId: String, name: String?, phone: String?) async throws {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let t = state.tenants.firstIndex(where: { $0.item.id == tenantId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      let current = state.tenants[t].item
      var newName = current.name
      if let name {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, TextLimit.fits(trimmed, TextLimit.personName) else { throw APIError.app(code: "DATOS_INVALIDOS") }
        newName = trimmed
      }
      var newPhone = current.phone
      if let phone {
        let normalized = Phone.normalize(phone)
        guard normalized.count == Phone.length, Phone.isValid(normalized) else {
          throw APIError.app(code: "TELEFONO_INVALIDO")
        }
        guard normalized != user.phone else { throw APIError.app(code: "TELEFONO_PROPIO") }
        guard
          !state.tenants.contains(where: {
            $0.landlordId == user.id && $0.item.id != tenantId && $0.item.phone == normalized
          })
        else { throw APIError.app(code: "INQUILINO_EXISTE") }
        newPhone = normalized
      }
      state.tenants[t].item = TenantItem(
        id: current.id, name: newName, phone: newPhone, hasAccount: state.users.contains { $0.phone == newPhone },
        activeLeaseIds: current.activeLeaseIds)
    }
  }

  public func updateLease(token: String, leaseId: String, changes: LeaseChanges) async throws {
    let today = today()
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let i = state.leases.firstIndex(where: { $0.id == leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      var lease = state.leases[i]
      guard lease.status == "active" else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let rent = changes.rentCentavos ?? lease.rentCentavos
      let dueDay = changes.dueDay ?? lease.dueDay
      guard rent > 0, (1...31).contains(dueDay) else { throw APIError.app(code: "DATOS_INVALIDOS") }
      if let accountId = changes.bankAccountId {
        guard let account = state.accounts.first(where: { $0.item.id == accountId && $0.landlordId == user.id }) else {
          throw APIError.app(code: "NO_ENCONTRADO")
        }
        try self.checkAccount(account.item, rentCentavos: rent)
      } else if rent != lease.rentCentavos, !fakePey,
        state.accounts.first(where: { $0.item.id == lease.bankAccountId })?.item.isPeyTestAccount == true, rent != 1
      {
        // As the backend: the current account may have failed since, but the test-CLABE rule still holds.
        throw APIError.app(code: "CLABE_DE_PRUEBA")
      }
      lease.rentCentavos = rent
      lease.dueDay = dueDay
      lease.bankAccountId = changes.bankAccountId ?? lease.bankAccountId
      state.leases[i] = lease
      Self.syncCurrentCharge(lease, in: &state, today: today)
    }
  }

  public func endLease(token: String, leaseId: String, endDate: String) async throws {
    let today = today()
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let i = state.leases.firstIndex(where: { $0.id == leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      guard MXDate.date(from: endDate) != nil, endDate >= state.leases[i].startDate else {
        throw APIError.app(code: "DATOS_INVALIDOS")
      }
      state.leases[i].endDate = endDate
      if endDate <= today {
        Self.markEnded(index: i, in: &state)
        state.tenantLinks.removeValue(forKey: leaseId)
      }
      let after = state.charges.filter { $0.leaseId == leaseId && $0.dueDate > endDate }
      for charge in after where Self.isUntouched(charge, in: state, today: today) {
        Self.removeCharge(charge.id, in: &state)
      }
    }
  }

  public func createExtraCharge(token: String, charge input: NewExtraCharge) async throws -> String {
    let today = today()
    return try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let lease = state.leases.first(where: { $0.id == input.leaseId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      guard lease.status == "active" else { throw APIError.app(code: "RENTA_TERMINADA") }
      guard let label = NewExtraChargeViewModel.name(category: input.category, label: input.label),
        input.amountCentavos > 0, input.amountCentavos <= NewExtraChargeViewModel.maxAmountCentavos,
        MXDate.date(from: input.dueDate) != nil,
        input.dueDate >= MXDate.adding(days: -366, to: today), input.dueDate <= MXDate.adding(days: 366, to: today),
        lease.endDate.map({ input.dueDate <= $0 }) ?? true
      else { throw APIError.app(code: "DATOS_INVALIDOS") }
      let charge = Charge(
        id: state.newId("charges"), leaseId: lease.id, landlordId: user.id, period: MXDate.period(of: input.dueDate),
        dueDate: input.dueDate, amountCentavos: input.amountCentavos, status: .scheduled, kind: .extra,
        category: input.category, label: label)
      state.charges.append(charge)
      return charge.id
    }
  }

  public func deleteExtraCharge(token: String, chargeId: String) async throws {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard let charge = state.charges.first(where: { $0.id == chargeId && $0.landlordId == user.id }) else {
        throw APIError.app(code: "NO_ENCONTRADO")
      }
      guard charge.kind == .extra else { throw APIError.app(code: "DATOS_INVALIDOS") }
      guard charge.status != .paid else { throw APIError.app(code: "YA_PAGADO") }
      guard !state.attempts.contains(where: { $0.chargeId == chargeId && isOpen($0) }) else {
        throw APIError.app(code: "SOLICITUD_PENDIENTE")
      }
      Self.removeCharge(chargeId, in: &state)
      state.declarations.removeValue(forKey: chargeId)
    }
  }

  // MARK: - Avisos

  public func registerPush(token: String, deviceToken: String, environment: PushEnvironment) async throws {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      guard deviceToken.count >= 64, deviceToken.allSatisfy(\.isHexDigit) else { throw APIError.app(code: "DATOS_INVALIDOS") }
      state.pushTokens[deviceToken.lowercased()] = (user.id, environment)
    }
  }

  public func unregisterPush(token: String, deviceToken: String) async throws {
    try await mutate { state in
      let user = try Self.requireUser(token, state)
      if state.pushTokens[deviceToken.lowercased()]?.userId == user.id {
        state.pushTokens.removeValue(forKey: deviceToken.lowercased())
      }
    }
  }

  /// Test hook: the registered device tokens with the phone of their owner and the environment.
  public var pushRegistrations: [String: (phone: String, environment: PushEnvironment)] {
    locked { state in
      state.pushTokens.reduce(into: [:]) { result, entry in
        let phone = state.users.first { $0.id == entry.value.userId }?.phone ?? ""
        result[entry.key] = (phone, entry.value.environment)
      }
    }
  }

  /// `isChargeEditable`: unpaid, not late, and no request created or pending.
  private static func isEditable(_ charge: Charge, in state: State, today: String) -> Bool {
    let status = effectiveStatus(charge, today: today)
    guard status == .scheduled || status == .expired else { return false }
    return !state.attempts.contains { $0.chargeId == charge.id && ($0.status == .created || $0.status == .pending) }
  }

  /// `removeChargeIfUntouched`: editable and never declared, so deleting it loses no history.
  private static func isUntouched(_ charge: Charge, in state: State, today: String) -> Bool {
    isEditable(charge, in: state, today: today) && state.declarations[charge.id] == nil
  }

  private static func removeCharge(_ id: String, in state: inout State) {
    state.charges.removeAll { $0.id == id }
    state.attempts.removeAll { $0.chargeId == id }
  }

  /// `syncCurrentCharge`: this month's charge follows the lease's terms while it is editable, goes
  /// when the lease no longer covers the month, and appears when it now does.
  private static func syncCurrentCharge(_ lease: Lease, in state: inout State, today: String) {
    let period = MXDate.period(of: today)
    let due = MXDate.dueDate(period: period, dueDay: lease.dueDay)
    let covers = lease.status == "active" && due >= lease.startDate && (lease.endDate.map { due <= $0 } ?? true)
    guard let c = state.charges.firstIndex(where: { $0.leaseId == lease.id && $0.period == period && $0.kind == .rent })
    else {
      if covers {
        state.charges.append(
          Charge(
            id: state.newId("charges"), leaseId: lease.id, landlordId: lease.landlordId, period: period, dueDate: due,
            amountCentavos: lease.rentCentavos, status: .scheduled))
      }
      return
    }
    let charge = state.charges[c]
    if !covers {
      if isUntouched(charge, in: state, today: today) { removeCharge(charge.id, in: &state) }
      return
    }
    guard isEditable(charge, in: state, today: today) else { return }
    state.charges[c].dueDate = due
    state.charges[c].amountCentavos = lease.rentCentavos
  }

  /// The lease ends now: its unit is free again and the tenant keeps it as history.
  private static func markEnded(index i: Int, in state: inout State) {
    state.leases[i].status = "ended"
    let lease = state.leases[i]
    if let u = state.units.firstIndex(where: { $0.item.id == lease.unitId }) {
      let unit = state.units[u].item
      state.units[u].item = UnitItem(id: unit.id, label: unit.label, address: unit.address, archived: unit.archived)
    }
    if let t = state.tenants.firstIndex(where: { $0.item.id == lease.tenantId }) {
      let tenant = state.tenants[t].item
      state.tenants[t].item = TenantItem(
        id: tenant.id, name: tenant.name, phone: tenant.phone, hasAccount: tenant.hasAccount,
        activeLeaseIds: tenant.activeLeaseIds.filter { $0 != lease.id })
    }
  }

  /// Test hook: someone with `fromPhone` (created when missing) invites `toPhone` to collect their rent.
  @discardableResult
  public func addInvite(
    fromPhone: String, fromName: String = "Ana López", toPhone: String = FakeAPI.demoPhone, unitLabel: String = "Depto 4",
    rentCentavos: Int = 1_100_000, dueDay: Int = 5, landlordName: String? = nil
  ) -> String {
    let now = now()
    let today = today()
    let id: String = locked { state in
      let from: User
      if let existing = state.users.first(where: { $0.phone == fromPhone }) {
        from = existing
      } else {
        from = User(id: state.newId("users"), phone: fromPhone, name: fromName)
        state.users.append(from)
      }
      let invite = InviteRow(
        id: state.newId("invites"), fromUserId: from.id, landlordPhone: toPhone, landlordName: landlordName,
        unitLabel: unitLabel, rentCentavos: rentCentavos, dueDay: dueDay,
        startDate: MXDate.earliestStart(today: today, dueDay: dueDay), token: Self.linkToken(), status: .pending,
        createdAt: now, expiresAt: now.addingTimeInterval(14 * 86_400))
      state.invites.append(invite)
      return invite.id
    }
    notify()
    return id
  }

  /// Test hook: an open CoDi® request on a charge, without the activation delay.
  @discardableResult
  public func addAttempt(chargeId: String, kind: AttemptKind = .push) -> String {
    let expiresAt = now().addingTimeInterval(Self.attemptLifetime)
    let id: String = locked { state in
      let attempt = Attempt(
        id: state.newId("payment_attempts"), chargeId: chargeId, kind: kind, status: .pending, expiresAt: expiresAt)
      state.attempts.append(attempt)
      return attempt.id
    }
    notify()
    return id
  }

  /// Test hook: a lender opened a share link.
  public func recordShareView(shareLinkId: String) {
    locked { state in
      guard let i = state.shareLinks.firstIndex(where: { $0.id == shareLinkId }) else { return }
      state.shareLinks[i].viewCount += 1
    }
    notify()
  }

  // MARK: - Seed

  private func applySeed(_ seed: Seed) {
    guard seed != .empty else { return }
    let today = today()
    let dueDay = MXDate.day(of: now())
    locked { state in
      let roberto = User(id: state.newId("users"), phone: Self.demoPhone, name: "Roberto Nevárez", seeded: true)
      state.users.append(roberto)
      if seed == .landlordWithLease || seed == .both || seed == .landlordHistory {
        Self.seedRental(
          in: &state, landlord: roberto, accountAlias: "Cuenta de rentas", leaseId: "leases_seed", unitLabel: "Depto 3",
          address: "Av. Juárez 120", tenantName: "Ana López", tenantPhone: "5598765432", rentCentavos: 1_250_000,
          dueDay: dueDay, today: today)
      }
      if seed == .tenant || seed == .both {
        let maria = User(id: state.newId("users"), phone: "5587654321", name: "María Fernández", seeded: true, feminine: true)
        state.users.append(maria)
        Self.seedRental(
          in: &state, landlord: maria, accountAlias: "Rentas", leaseId: "leases_paying", unitLabel: "Casa Coyoacán",
          address: nil, tenantName: roberto.name, tenantPhone: roberto.phone, rentCentavos: 980_000,
          dueDay: min(dueDay + 3, 28), today: today)
      }
      if seed == .landlordHistory { Self.seedHistory(in: &state, landlord: roberto, today: today) }
    }
  }

  /// Historial's past for `landlordHistory`, on the CLABE `seedRental` made.
  private static func seedHistory(in state: inout State, landlord: User, today: String) {
    guard let accountId = state.accounts.first(where: { $0.landlordId == landlord.id })?.item.id else { return }
    let period = MXDate.period(of: today)
    func addRental(
      leaseId: String, unitLabel: String, tenantName: String, tenantPhone: String, rentCentavos: Int, dueDay: Int,
      monthsBack: ClosedRange<Int>, ended: Bool
    ) {
      let start = MXDate.addingMonths(-monthsBack.upperBound, to: period) + "-01"
      let lastPeriod = MXDate.addingMonths(-monthsBack.lowerBound, to: period)
      let endDate = ended ? MXDate.adding(days: -1, to: MXDate.addingMonths(1, to: lastPeriod) + "-01") : nil
      let unit = UnitItem(
        id: state.newId("units"), label: unitLabel, address: nil, activeLeaseId: ended ? nil : leaseId)
      state.units.append((landlord.id, unit))
      let tenant = TenantItem(
        id: state.newId("tenants"), name: tenantName, phone: tenantPhone, hasAccount: false,
        activeLeaseIds: ended ? [] : [leaseId])
      state.tenants.append((landlord.id, tenant))
      state.leases.append(
        Lease(
          id: leaseId, landlordId: landlord.id, unitId: unit.id, tenantId: tenant.id, bankAccountId: accountId,
          rentCentavos: rentCentavos, dueDay: dueDay, startDate: start, endDate: endDate,
          status: ended ? "ended" : "active"))
    }
    func addCharge(
      leaseId: String, back: Int, dueDay: Int, amount: Int, paidAfter: Int?, via: String = "codi",
      kind: ChargeKind = .rent, category: ExtraCategory? = nil, label: String? = nil
    ) {
      let past = MXDate.addingMonths(-back, to: period)
      let due = MXDate.dueDate(period: past, dueDay: dueDay)
      let paid = paidAfter.map { MXDate.adding(days: $0, to: due) }
      state.charges.append(
        Charge(
          id: state.newId("charges"), leaseId: leaseId, landlordId: landlord.id, period: past, dueDate: due,
          amountCentavos: amount, status: paid == nil ? .scheduled : .paid, paidDate: paid,
          paidVia: paid == nil ? nil : via, kind: kind, category: category, label: label))
    }

    addRental(
      leaseId: "leases_history", unitLabel: "Depto 5", tenantName: "Luis Ortega", tenantPhone: "5523456789",
      rentCentavos: 980_000, dueDay: 10, monthsBack: 0...13, ended: false)
    addCharge(
      leaseId: "leases_history", back: 13, dueDay: 1, amount: 980_000, paidAfter: 0, kind: .extra,
      category: .deposit, label: "Depósito")
    for back in (0...13).reversed() {
      let paidAfter: Int? =
        switch back {
        case 0, 1: nil
        case 7: 6
        default: 0
        }
      addCharge(
        leaseId: "leases_history", back: back, dueDay: 10, amount: 980_000, paidAfter: paidAfter,
        via: back == 4 ? "declared" : "codi")
    }
    addCharge(
      leaseId: "leases_history", back: 2, dueDay: 20, amount: 42_000, paidAfter: 2, kind: .extra, category: .water,
      label: "Agua")

    addRental(
      leaseId: "leases_ended", unitLabel: "Estudio 2", tenantName: "Sofía Reyes", tenantPhone: "5534567890",
      rentCentavos: 650_000, dueDay: 1, monthsBack: 7...12, ended: true)
    for back in (7...12).reversed() {
      addCharge(leaseId: "leases_ended", back: back, dueDay: 1, amount: 650_000, paidAfter: 0)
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
    state.tenantLinks[leaseId] = newTenantLink(now: MXDate.date(from: today) ?? Date())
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
