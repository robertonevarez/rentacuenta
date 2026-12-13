import Foundation

public struct UserSummary: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let phone: String
  public let name: String

  public init(id: String, phone: String, name: String) {
    self.id = id
    self.phone = phone
    self.name = name
  }

  enum CodingKeys: String, CodingKey { case id = "_id", phone, name }
}

public struct AuthSuccess: Decodable, Sendable, Equatable {
  public let sessionToken: String
  public let user: UserSummary

  public init(sessionToken: String, user: UserSummary) {
    self.sessionToken = sessionToken
    self.user = user
  }
}

/// Result of `auth.requestCode`. `demoCode` is present only while the backend runs in static SMS
/// mode, where no SMS is sent and one fixed code works.
public struct CodeRequest: Decodable, Sendable, Equatable {
  public let isNewUser: Bool
  public let resendAfterSeconds: Int
  public let demoCode: String?

  public init(isNewUser: Bool, resendAfterSeconds: Int = 30, demoCode: String? = nil) {
    self.isNewUser = isNewUser
    self.resendAfterSeconds = resendAfterSeconds
    self.demoCode = demoCode
  }

  enum CodingKeys: String, CodingKey { case isNewUser, resendAfterMs, demoCode }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    isNewUser = try c.decode(Bool.self, forKey: .isNewUser)
    resendAfterSeconds = (try c.wireIntIfPresent(.resendAfterMs) ?? 30_000) / 1000
    demoCode = try c.decodeIfPresent(String.self, forKey: .demoCode)
  }
}

/// A seeded demo account from `auth.demoAccounts`, listed only while the backend runs static SMS
/// (never in prod). `role` is "arrendador", "inquilino" or "sin_rentas"; `detail` is ready to show
/// ("Arrendador · 5 rentas", "Inquilina · Depto 3").
public struct DemoAccount: Decodable, Sendable, Equatable, Identifiable {
  public let name: String
  public let phone: String
  public let role: String
  public let detail: String

  public var id: String { phone }

  public init(name: String, phone: String, role: String, detail: String) {
    self.name = name
    self.phone = phone
    self.role = role
    self.detail = detail
  }
}

/// `auth.verifyCode` returns wrong codes as values so the backend can persist the attempt counter.
public enum VerifyOutcome: Decodable, Sendable, Equatable {
  case signedIn(AuthSuccess)
  case needsName(signupToken: String)
  case wrongCode(attemptsLeft: Int)
  case expired
  case unknown(reason: String)

  enum CodingKeys: String, CodingKey { case ok, status, signupToken, reason, attemptsLeft }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    if try c.decode(Bool.self, forKey: .ok) {
      let status = try c.decode(String.self, forKey: .status)
      switch status {
      case "signedIn": self = .signedIn(try AuthSuccess(from: decoder))
      case "needsName": self = .needsName(signupToken: try c.decode(String.self, forKey: .signupToken))
      default: self = .unknown(reason: status)
      }
      return
    }
    let reason = try c.decode(String.self, forKey: .reason)
    switch reason {
    case "CODIGO_INCORRECTO": self = .wrongCode(attemptsLeft: try c.wireIntIfPresent(.attemptsLeft) ?? 0)
    case "CODIGO_VENCIDO": self = .expired
    default: self = .unknown(reason: reason)
    }
  }
}

public struct PendingInvite: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let fromName: String
  public let unitLabel: String
  public let rentCentavos: Int
  public let dueDay: Int
  public let startDate: String

  public init(id: String, fromName: String, unitLabel: String, rentCentavos: Int, dueDay: Int, startDate: String) {
    self.id = id
    self.fromName = fromName
    self.unitLabel = unitLabel
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
  }

  enum CodingKeys: String, CodingKey { case id = "_id", fromName, unitLabel, rentCentavos, dueDay, startDate }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    fromName = try c.decode(String.self, forKey: .fromName)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    rentCentavos = try c.wireInt(.rentCentavos)
    dueDay = try c.wireInt(.dueDay)
    startDate = try c.decode(String.self, forKey: .startDate)
  }
}

public struct MeInfo: Decodable, Sendable, Equatable {
  public let user: UserSummary
  public let isLandlord: Bool
  public let isTenant: Bool
  public let pendingInvites: [PendingInvite]
  /// Invites this person sent to a landlord, in any status; any keeps "Invitaciones enviadas" in Cuenta.
  public let sentInvitesTotal: Int
  /// Sent invites still waiting for the landlord (not answered, cancelled or expired).
  public let sentInvitesPending: Int
  /// True while the backend talks to fake Pey: the payment sheets offer "Simular pago".
  public let fakePey: Bool
  /// The backend's date, "YYYY-MM-DD" (the demo can move it); nil from older backends.
  public let today: String?

  public init(
    user: UserSummary, isLandlord: Bool, isTenant: Bool, pendingInvites: [PendingInvite] = [],
    sentInvitesTotal: Int = 0, sentInvitesPending: Int = 0, fakePey: Bool = false, today: String? = nil
  ) {
    self.user = user
    self.isLandlord = isLandlord
    self.isTenant = isTenant
    self.pendingInvites = pendingInvites
    self.sentInvitesTotal = sentInvitesTotal
    self.sentInvitesPending = sentInvitesPending
    self.fakePey = fakePey
    self.today = today
  }

  enum CodingKeys: String, CodingKey {
    case user, isLandlord, isTenant, pendingInvites, sentInvitesTotal, sentInvitesPending, fakePey, today
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    user = try c.decode(UserSummary.self, forKey: .user)
    isLandlord = try c.decode(Bool.self, forKey: .isLandlord)
    isTenant = try c.decode(Bool.self, forKey: .isTenant)
    pendingInvites = try c.decodeIfPresent([PendingInvite].self, forKey: .pendingInvites) ?? []
    sentInvitesTotal = try c.wireIntIfPresent(.sentInvitesTotal) ?? 0
    sentInvitesPending = try c.wireIntIfPresent(.sentInvitesPending) ?? 0
    // Older backends don't send it.
    fakePey = try c.decodeIfPresent(Bool.self, forKey: .fakePey) ?? false
    today = try c.decodeIfPresent(String.self, forKey: .today)
  }
}

public enum ChargeStatus: String, Decodable, Sendable {
  case scheduled, sent, paid, late, expired
}

/// A month of rent, or a one-off "otro cobro" (deposit, water bill...). Extras never count toward
/// the score, the twelve-month strip or the automatic reminders.
public enum ChargeKind: String, Decodable, Sendable {
  case rent, extra

  /// Older backends don't send a kind; everything they list is rent.
  static func decode<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> ChargeKind {
    try c.decodeIfPresent(String.self, forKey: key).flatMap(ChargeKind.init) ?? .rent
  }
}

/// What an extra charge is for, as `charges.createExtra` takes it. `other` carries its own label.
public enum ExtraCategory: String, Decodable, Sendable, CaseIterable, Identifiable {
  case deposit, maintenance, water, electricity, gas, other

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .deposit: return "Depósito"
    case .maintenance: return "Mantenimiento"
    case .water: return "Agua"
    case .electricity: return "Luz"
    case .gas: return "Gas"
    case .other: return "Otro"
    }
  }
}

/// The newest CoDi® request of a charge, as the charge lists carry it.
public struct AttemptSummary: Decodable, Sendable, Equatable {
  public let id: String
  public let kind: String
  public let status: String
  public let expiresAt: Date?

  public init(id: String, kind: String, status: String, expiresAt: Date? = nil) {
    self.id = id
    self.kind = kind
    self.status = status
    self.expiresAt = expiresAt
  }

  enum CodingKeys: String, CodingKey { case id = "_id", kind, status, expiresAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    kind = try c.decode(String.self, forKey: .kind)
    status = try c.decode(String.self, forKey: .status)
    expiresAt = try c.wireDateIfPresent(.expiresAt)
  }

  /// Still waiting for the payer at `now`: a sheet opened now resumes it instead of sending another.
  public func isOpen(at now: Date) -> Bool {
    guard AttemptStatus(rawValue: status)?.isOpen == true else { return false }
    return expiresAt.map { $0 > now } ?? true
  }
}

public struct ChargeRow: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let leaseId: String
  public let unitLabel: String
  public let tenantName: String
  public let period: String
  public let dueDate: String
  public let amountCentavos: Int
  public let status: ChargeStatus
  public let paidVia: String?
  public let paidDate: String?
  public let badge: String
  public let latestAttempt: AttemptSummary?
  /// The rental ended; Cobros still lists its unpaid months due by the end date, which the tenant can pay.
  public let leaseEnded: Bool
  public let kind: ChargeKind
  /// An extra's name ("Agua", "Depósito", "Pintura"); nil for rent.
  public let label: String?

  public init(
    id: String, leaseId: String, unitLabel: String, tenantName: String, period: String, dueDate: String,
    amountCentavos: Int, status: ChargeStatus, paidVia: String? = nil, paidDate: String? = nil,
    badge: String? = nil, latestAttempt: AttemptSummary? = nil, leaseEnded: Bool = false, kind: ChargeKind = .rent,
    label: String? = nil
  ) {
    self.id = id
    self.leaseId = leaseId
    self.unitLabel = unitLabel
    self.tenantName = tenantName
    self.period = period
    self.dueDate = dueDate
    self.amountCentavos = amountCentavos
    self.status = status
    self.paidVia = paidVia
    self.paidDate = paidDate
    self.badge = badge ?? Badge(status: status, paidVia: paidVia).label
    self.latestAttempt = latestAttempt
    self.leaseEnded = leaseEnded
    self.kind = kind
    self.label = label
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", leaseId, unitLabel, tenantName, period, dueDate, amountCentavos, status, paidVia, paidDate,
      badge, latestAttempt, leaseEnded, kind, label
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    leaseId = try c.decode(String.self, forKey: .leaseId)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    tenantName = try c.decode(String.self, forKey: .tenantName)
    period = try c.decode(String.self, forKey: .period)
    dueDate = try c.decode(String.self, forKey: .dueDate)
    amountCentavos = try c.wireInt(.amountCentavos)
    status = try c.decode(ChargeStatus.self, forKey: .status)
    paidVia = try c.decodeIfPresent(String.self, forKey: .paidVia)
    paidDate = try c.decodeIfPresent(String.self, forKey: .paidDate)
    badge = try c.decodeIfPresent(String.self, forKey: .badge) ?? Badge(status: status, paidVia: paidVia).label
    latestAttempt = try c.decodeIfPresent(AttemptSummary.self, forKey: .latestAttempt)
    leaseEnded = try c.decodeIfPresent(Bool.self, forKey: .leaseEnded) ?? false
    kind = try ChargeKind.decode(c, .kind)
    label = try c.decodeIfPresent(String.self, forKey: .label)
  }

  public var badgeKind: Badge { Badge(status: status, paidVia: paidVia) }
  public var isExtra: Bool { kind == .extra }
  /// "Noviembre 2026" for rent, the extra's name otherwise.
  public var title: String { ChargeTitle.of(kind: kind, label: label, period: period) }
}

/// How a charge is named on screen: its month for rent, its label for an extra.
enum ChargeTitle {
  static func of(kind: ChargeKind, label: String?, period: String) -> String {
    if kind == .extra { return label ?? "Otro cobro" }
    return MXDate.monthTitle(period).capitalized(with: Money.locale)
  }
}

public struct ChargesPage: Decodable, Sendable, Equatable {
  public let today: String
  public let period: String
  public let rows: [ChargeRow]
  /// Unpaid charges from earlier months the tenant can still pay (active leases, or ended ones with
  /// the charge due by the end date), earliest due date first. Cobros only; a Historial month has none.
  public let overdue: [ChargeRow]
  /// The landlord has a charge in a month before the current one, so Cobros offers "Historial".
  public let hasHistory: Bool

  public init(today: String, period: String, rows: [ChargeRow], overdue: [ChargeRow] = [], hasHistory: Bool = false) {
    self.today = today
    self.period = period
    self.rows = rows
    self.overdue = overdue
    self.hasHistory = hasHistory
  }

  enum CodingKeys: String, CodingKey { case today, period, rows, overdue, hasHistory }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    today = try c.decode(String.self, forKey: .today)
    period = try c.decode(String.self, forKey: .period)
    rows = try c.decode([ChargeRow].self, forKey: .rows)
    // Older backends don't send them, and a Historial month never has overdue rows.
    overdue = try c.decodeIfPresent([ChargeRow].self, forKey: .overdue) ?? []
    hasHistory = try c.decodeIfPresent(Bool.self, forKey: .hasHistory) ?? false
  }
}

/// Historial (`charges:historyForLandlord`): the landlord's months with charges, newest first,
/// through the current one, and the totals per year.
public struct ChargeHistory: Decodable, Sendable, Equatable {
  public let today: String
  /// The current month, "2026-11".
  public let period: String
  public let months: [HistoryMonth]
  public let years: [HistoryYear]

  public init(today: String, period: String, months: [HistoryMonth], years: [HistoryYear]? = nil) {
    self.today = today
    self.period = period
    self.months = months
    self.years = years ?? HistoryYear.totals(of: months)
  }
}

/// One month of Historial: what came in, what was due (rent and extras due that month) and how many
/// charges are paid or late.
public struct HistoryMonth: Decodable, Sendable, Equatable, Identifiable {
  public let period: String
  public let collectedCentavos: Int
  public let dueCentavos: Int
  public let chargeCount: Int
  public let paidCount: Int
  public let lateCount: Int
  public var id: String { period }
  public var year: String { String(period.prefix(4)) }

  public init(
    period: String, collectedCentavos: Int, dueCentavos: Int, chargeCount: Int, paidCount: Int, lateCount: Int
  ) {
    self.period = period
    self.collectedCentavos = collectedCentavos
    self.dueCentavos = dueCentavos
    self.chargeCount = chargeCount
    self.paidCount = paidCount
    self.lateCount = lateCount
  }

  enum CodingKeys: String, CodingKey { case period, collectedCentavos, dueCentavos, chargeCount, paidCount, lateCount }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    period = try c.decode(String.self, forKey: .period)
    collectedCentavos = try c.wireInt(.collectedCentavos)
    dueCentavos = try c.wireInt(.dueCentavos)
    chargeCount = try c.wireInt(.chargeCount)
    paidCount = try c.wireInt(.paidCount)
    lateCount = try c.wireInt(.lateCount)
  }
}

/// A calendar year of Historial, "2026".
public struct HistoryYear: Decodable, Sendable, Equatable {
  public let year: String
  public let collectedCentavos: Int
  public let dueCentavos: Int

  public init(year: String, collectedCentavos: Int, dueCentavos: Int) {
    self.year = year
    self.collectedCentavos = collectedCentavos
    self.dueCentavos = dueCentavos
  }

  enum CodingKeys: String, CodingKey { case year, collectedCentavos, dueCentavos }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    year = try c.decode(String.self, forKey: .year)
    collectedCentavos = try c.wireInt(.collectedCentavos)
    dueCentavos = try c.wireInt(.dueCentavos)
  }

  /// The backend's `years`: one total per year of `months` (newest first), newest first.
  public static func totals(of months: [HistoryMonth]) -> [HistoryYear] {
    var years: [HistoryYear] = []
    for month in months {
      if let last = years.last, last.year == month.year {
        years[years.count - 1] = HistoryYear(
          year: last.year, collectedCentavos: last.collectedCentavos + month.collectedCentavos,
          dueCentavos: last.dueCentavos + month.dueCentavos)
      } else {
        years.append(HistoryYear(year: month.year, collectedCentavos: month.collectedCentavos, dueCentavos: month.dueCentavos))
      }
    }
    return years
  }
}

public struct UnitItem: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let label: String
  public let address: String?
  public let archived: Bool
  public let activeLeaseId: String?

  public init(id: String, label: String, address: String? = nil, archived: Bool = false, activeLeaseId: String? = nil) {
    self.id = id
    self.label = label
    self.address = address
    self.archived = archived
    self.activeLeaseId = activeLeaseId
  }

  enum CodingKeys: String, CodingKey { case id = "_id", label, address, archivedAt, activeLeaseId }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    label = try c.decode(String.self, forKey: .label)
    address = try c.decodeIfPresent(String.self, forKey: .address)
    archived = try c.decodeIfPresent(Double.self, forKey: .archivedAt) != nil
    activeLeaseId = try c.decodeIfPresent(String.self, forKey: .activeLeaseId)
  }
}

public struct TenantItem: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let name: String
  public let phone: String
  public let hasAccount: Bool
  public let activeLeaseIds: [String]

  public init(id: String, name: String, phone: String, hasAccount: Bool = false, activeLeaseIds: [String] = []) {
    self.id = id
    self.name = name
    self.phone = phone
    self.hasAccount = hasAccount
    self.activeLeaseIds = activeLeaseIds
  }

  enum CodingKeys: String, CodingKey { case id = "_id", name, phone, hasAccount, activeLeaseIds }
}

public enum BankEntity: String, Codable, Sendable, CaseIterable, Identifiable {
  case person = "PERSON"
  case business = "BUSINESS"

  public var id: String { rawValue }
  public var label: String {
    switch self {
    case .person: return "Persona física"
    case .business: return "Persona moral"
    }
  }
}

public enum BankAccountStatus: String, Decodable, Sendable {
  case registering = "REGISTERING"
  case registerFailed = "REGISTER_FAILED"
  case pending = "PENDING"
  case processing = "PROCESSING"
  case active = "ACTIVE"
  case error = "ERROR"

  public var label: String {
    switch self {
    case .registering: return "Registrando"
    case .pending, .processing: return "En validación"
    case .active: return "Activa"
    case .registerFailed, .error: return "No válida"
    }
  }

  public var explanation: String {
    switch self {
    case .registering: return "Estamos registrando tu CLABE con CoDi®."
    case .pending, .processing: return Messages.clabeValidation
    case .active: return "Lista para recibir pagos con CoDi®."
    case .registerFailed, .error: return Messages.clabeRejected
    }
  }

  /// Leases may point at any account that has not failed.
  public var isUsable: Bool { self != .registerFailed && self != .error }

  public var tone: StatusTone {
    switch self {
    case .active: return .success
    case .registering, .pending, .processing: return .warning
    case .registerFailed, .error: return .danger
    }
  }
}

/// Why an account that can't be used failed, as `bankAccounts.listMine` reports it.
public enum BankAccountFailure: String, Sendable {
  /// CoDi® rejected the CLABE.
  case rejected = "CLABE_RECHAZADA"
  /// CoDi® never answered; adding it again may work.
  case noAnswer = "SIN_RESPUESTA"
  /// Added while the backend ran in test mode; it has to be added again.
  case testMode = "MODO_PRUEBA"
}

public struct BankAccount: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let alias: String
  public let holderName: String
  public let entity: BankEntity
  public let clabe: String
  public let status: BankAccountStatus
  /// Set only while the account can't be used; an unknown code reads as `.rejected`.
  public let failure: BankAccountFailure?
  /// Active rentals paying into this account.
  public let activeLeaseCount: Int
  public let isPeyTestAccount: Bool

  public init(
    id: String, alias: String, holderName: String, entity: BankEntity, clabe: String, status: BankAccountStatus,
    failure: BankAccountFailure? = nil, activeLeaseCount: Int = 0, isPeyTestAccount: Bool = false
  ) {
    self.id = id
    self.alias = alias
    self.holderName = holderName
    self.entity = entity
    self.clabe = clabe
    self.status = status
    self.failure = failure
    self.activeLeaseCount = activeLeaseCount
    self.isPeyTestAccount = isPeyTestAccount
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", alias, holderName, entity, clabe, status, failureCode, activeLeaseCount, isPeyTestAccount
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    alias = try c.decode(String.self, forKey: .alias)
    holderName = try c.decode(String.self, forKey: .holderName)
    entity = try c.decode(BankEntity.self, forKey: .entity)
    clabe = try c.decode(String.self, forKey: .clabe)
    status = try c.decode(BankAccountStatus.self, forKey: .status)
    failure = try c.decodeIfPresent(String.self, forKey: .failureCode).map { BankAccountFailure(rawValue: $0) ?? .rejected }
    // Older backends don't send it.
    activeLeaseCount = try c.wireIntIfPresent(.activeLeaseCount) ?? 0
    isPeyTestAccount = try c.decodeIfPresent(Bool.self, forKey: .isPeyTestAccount) ?? false
  }

  /// What the status means; for one that can't be used, why it failed.
  public var explanation: String {
    guard !status.isUsable else { return status.explanation }
    return Messages.accountFailure(failure)
  }

  /// The alert and "Primero, tu CLABE" line naming this account: "CoDi® no aceptó la CLABE Rentas •••• 5713."
  public var problemMessage: String {
    let name = "\(alias) \(CLABE.masked(clabe))"
    switch failure {
    case .noAnswer?: return "No pudimos agregar la CLABE \(name). Agrégala de nuevo."
    case .testMode?: return "La CLABE \(name) se agregó en modo de prueba. Agrégala de nuevo."
    case .rejected?, nil: return "CoDi® no aceptó la CLABE \(name)."
    }
  }
}

public struct LeaseItem: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let unitId: String
  public let unitLabel: String
  public let tenantId: String
  public let tenantName: String
  public let tenantPhone: String
  public let bankAccountId: String
  public let bankAccountAlias: String
  /// The status of the account the rent goes to; nil when the backend doesn't send it.
  public let bankAccountStatus: BankAccountStatus?
  public let rentCentavos: Int
  public let dueDay: Int
  public let startDate: String
  public let endDate: String?
  public let status: String

  public init(
    id: String, unitId: String, unitLabel: String, tenantId: String, tenantName: String, tenantPhone: String = "",
    bankAccountId: String, bankAccountAlias: String = "", bankAccountStatus: BankAccountStatus? = nil,
    rentCentavos: Int, dueDay: Int, startDate: String, endDate: String? = nil, status: String = "active"
  ) {
    self.id = id
    self.unitId = unitId
    self.unitLabel = unitLabel
    self.tenantId = tenantId
    self.tenantName = tenantName
    self.tenantPhone = tenantPhone
    self.bankAccountId = bankAccountId
    self.bankAccountAlias = bankAccountAlias
    self.bankAccountStatus = bankAccountStatus
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
    self.endDate = endDate
    self.status = status
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", unitId, unitLabel, tenantId, tenantName, tenantPhone, bankAccountId, bankAccountAlias,
      bankAccountStatus, rentCentavos, dueDay, startDate, endDate, status
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    unitId = try c.decode(String.self, forKey: .unitId)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    tenantId = try c.decode(String.self, forKey: .tenantId)
    tenantName = try c.decode(String.self, forKey: .tenantName)
    tenantPhone = try c.decodeIfPresent(String.self, forKey: .tenantPhone) ?? ""
    bankAccountId = try c.decode(String.self, forKey: .bankAccountId)
    bankAccountAlias = try c.decodeIfPresent(String.self, forKey: .bankAccountAlias) ?? ""
    bankAccountStatus = try c.decodeIfPresent(String.self, forKey: .bankAccountStatus).flatMap(BankAccountStatus.init)
    rentCentavos = try c.wireInt(.rentCentavos)
    dueDay = try c.wireInt(.dueDay)
    startDate = try c.decode(String.self, forKey: .startDate)
    endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
    status = try c.decode(String.self, forKey: .status)
  }
}

/// One month of a lease's history, from `charges.listForLease`, newest first.
public struct LeaseCharge: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let period: String
  public let dueDate: String
  public let amountCentavos: Int
  public let status: ChargeStatus
  public let paidVia: String?
  public let paidDate: String?
  public let latestAttempt: AttemptSummary?
  /// From `charges.listForTenant`: the tenant may pay it now. Lists without it (the landlord's, older
  /// backends) count every unpaid charge.
  public let payable: Bool
  public let kind: ChargeKind
  /// An extra's name; nil for rent.
  public let label: String?

  public init(
    id: String, period: String, dueDate: String, amountCentavos: Int, status: ChargeStatus, paidVia: String? = nil,
    paidDate: String? = nil, latestAttempt: AttemptSummary? = nil, payable: Bool? = nil, kind: ChargeKind = .rent,
    label: String? = nil
  ) {
    self.id = id
    self.period = period
    self.dueDate = dueDate
    self.amountCentavos = amountCentavos
    self.status = status
    self.paidVia = paidVia
    self.paidDate = paidDate
    self.latestAttempt = latestAttempt
    self.payable = payable ?? (status != .paid)
    self.kind = kind
    self.label = label
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", period, dueDate, amountCentavos, status, paidVia, paidDate, latestAttempt, payable, kind, label
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    period = try c.decode(String.self, forKey: .period)
    dueDate = try c.decode(String.self, forKey: .dueDate)
    amountCentavos = try c.wireInt(.amountCentavos)
    status = try c.decode(ChargeStatus.self, forKey: .status)
    paidVia = try c.decodeIfPresent(String.self, forKey: .paidVia)
    paidDate = try c.decodeIfPresent(String.self, forKey: .paidDate)
    latestAttempt = try c.decodeIfPresent(AttemptSummary.self, forKey: .latestAttempt)
    payable = try c.decodeIfPresent(Bool.self, forKey: .payable) ?? (status != .paid)
    kind = try ChargeKind.decode(c, .kind)
    label = try c.decodeIfPresent(String.self, forKey: .label)
  }

  public var badge: Badge { Badge(status: status, paidVia: paidVia) }
  public var isExtra: Bool { kind == .extra }
  /// "Noviembre 2026" for rent, the extra's name otherwise.
  public var title: String { ChargeTitle.of(kind: kind, label: label, period: period) }
}

/// A rental the signed-in person pays or paid, from `charges.listForTenant` (active ones first), with
/// its last 12 rent charges newest first, then its extras newest first. It never carries the landlord's phone or CLABE.
public struct TenantRental: Decodable, Sendable, Equatable, Identifiable {
  public let leaseId: String
  public let unitLabel: String
  public let landlordName: String
  public let rentCentavos: Int
  public let dueDay: Int
  public let startDate: String
  /// The last day of a rental that is ending or ended; nil while it runs with no end.
  public let endDate: String?
  /// "active" or "ended".
  public let status: String
  public let charges: [LeaseCharge]

  public var id: String { leaseId }
  public var isActive: Bool { status == "active" }

  public init(
    leaseId: String, unitLabel: String, landlordName: String, rentCentavos: Int, dueDay: Int, startDate: String,
    endDate: String? = nil, status: String = "active", charges: [LeaseCharge] = []
  ) {
    self.leaseId = leaseId
    self.unitLabel = unitLabel
    self.landlordName = landlordName
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
    self.endDate = endDate
    self.status = status
    self.charges = charges
  }

  enum CodingKeys: String, CodingKey {
    case leaseId, unitLabel, landlordName, rentCentavos, dueDay, startDate, endDate, status, charges
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    leaseId = try c.decode(String.self, forKey: .leaseId)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    landlordName = try c.decode(String.self, forKey: .landlordName)
    rentCentavos = try c.wireInt(.rentCentavos)
    dueDay = try c.wireInt(.dueDay)
    startDate = try c.decode(String.self, forKey: .startDate)
    // Older backends don't send it.
    endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
    // Older backends list only active rentals and don't send it.
    status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
    charges = try c.decode([LeaseCharge].self, forKey: .charges)
  }
}

/// Result of `auth.renewSession`.
public struct SessionRenewal: Decodable, Sendable, Equatable {
  public let expiresAt: Date

  public init(expiresAt: Date) { self.expiresAt = expiresAt }

  enum CodingKeys: String, CodingKey { case expiresAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    guard let expiresAt = try c.wireDateIfPresent(.expiresAt) else {
      throw DecodingError.keyNotFound(CodingKeys.expiresAt, .init(codingPath: c.codingPath, debugDescription: "expiresAt"))
    }
    self.expiresAt = expiresAt
  }
}

public struct NewLease: Sendable, Equatable {
  public var unitId: String
  public var tenantId: String
  public var bankAccountId: String
  public var rentCentavos: Int
  public var dueDay: Int
  public var startDate: String

  public init(unitId: String, tenantId: String, bankAccountId: String, rentCentavos: Int, dueDay: Int, startDate: String) {
    self.unitId = unitId
    self.tenantId = tenantId
    self.bankAccountId = bankAccountId
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
  }
}

/// What "Editar renta" changes on a lease (`leases.update`); nil leaves the field as it is.
public struct LeaseChanges: Sendable, Equatable {
  public var rentCentavos: Int?
  public var dueDay: Int?
  public var bankAccountId: String?

  public init(rentCentavos: Int? = nil, dueDay: Int? = nil, bankAccountId: String? = nil) {
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.bankAccountId = bankAccountId
  }

  public var isEmpty: Bool { rentCentavos == nil && dueDay == nil && bankAccountId == nil }
}

/// What "Nuevo cobro" sends (`charges.createExtra`); `label` only for `.other`.
public struct NewExtraCharge: Sendable, Equatable {
  public var leaseId: String
  public var category: ExtraCategory
  public var label: String?
  public var amountCentavos: Int
  public var dueDate: String

  public init(leaseId: String, category: ExtraCategory, label: String? = nil, amountCentavos: Int, dueDate: String) {
    self.leaseId = leaseId
    self.category = category
    self.label = label
    self.amountCentavos = amountCentavos
    self.dueDate = dueDate
  }
}

public struct NewBankAccount: Sendable, Equatable {
  public var alias: String
  public var holderName: String
  public var clabe: String
  public var entity: BankEntity

  public init(alias: String, holderName: String, clabe: String, entity: BankEntity) {
    self.alias = alias
    self.holderName = holderName
    self.clabe = clabe
    self.entity = entity
  }
}
