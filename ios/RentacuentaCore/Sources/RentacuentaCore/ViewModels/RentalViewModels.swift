import Foundation
import Observation

/// The "Rentas" tab: the rentals you collect, the ones you pay, and units no one is renting.
@MainActor
@Observable
public final class RentasViewModel {
  public internal(set) var leases: [LeaseItem]?
  public internal(set) var units: [UnitItem]?
  public internal(set) var paying: [TenantRental]?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public var isLoaded: Bool { leases != nil && units != nil && paying != nil }

  public var rentals: [LeaseItem] {
    (leases ?? []).filter { $0.status == "active" }
      .sorted { $0.unitLabel.localizedStandardCompare($1.unitLabel) == .orderedAscending }
  }

  public var freeUnits: [UnitItem] { (units ?? []).filter { !$0.archived && $0.activeLeaseId == nil } }

  public var payingRentals: [TenantRental] { paying ?? [] }

  public var isEmpty: Bool { isLoaded && rentals.isEmpty && freeUnits.isEmpty && payingRentals.isEmpty }

  /// Section labels only when both kinds are on screen.
  public var labelsSections: Bool { !rentals.isEmpty && !payingRentals.isEmpty }

  /// "Depto 3 · día 5", or the start date for a rental that hasn't begun.
  public static func detail(for lease: LeaseItem, today: String = MXDate.string(from: Date())) -> String {
    detail(unitLabel: lease.unitLabel, dueDay: lease.dueDay, startDate: lease.startDate, today: today)
  }

  public static func detail(for rental: TenantRental, today: String = MXDate.string(from: Date())) -> String {
    detail(unitLabel: rental.unitLabel, dueDay: rental.dueDay, startDate: rental.startDate, today: today)
  }

  private static func detail(unitLabel: String, dueDay: Int, startDate: String, today: String) -> String {
    if startDate > today { return "\(unitLabel) · empieza el \(MXDate.short(startDate))" }
    return "\(unitLabel) · día \(dueDay)"
  }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    queries.add(api.leases(token: token), onValue: { [weak self] in self?.leases = $0 }, onError: fail)
    queries.add(api.units(token: token), onValue: { [weak self] in self?.units = $0 }, onError: fail)
    queries.add(api.tenantRentals(token: token), onValue: { [weak self] in self?.paying = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }
}

/// One rental, collected (`lease`) or paid (`paidRental`): its terms and a strip of the last
/// twelve months.
@MainActor
@Observable
public final class RentalDetailViewModel {
  public enum MonthState: Sendable, Equatable {
    /// No charge that month (before the rental started, or not generated yet).
    case none
    case pending
    case paid
    case late
  }

  public struct Month: Sendable, Equatable, Identifiable {
    public let period: String
    public let state: MonthState
    public var id: String { period }
    public var initial: String { MXDate.monthInitial(period) }
  }

  public let leaseId: String
  /// True for a rental the signed-in person pays.
  public let isPaying: Bool
  public internal(set) var lease: LeaseItem?
  public internal(set) var paidRental: TenantRental?
  public internal(set) var charges: [LeaseCharge]?
  public private(set) var leasesLoaded = false
  public private(set) var errorMessage: String?

  private let session: SessionContext
  private let today: String
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, leaseId: String, isPaying: Bool = false, today: Date = Date()) {
    self.session = session
    self.leaseId = leaseId
    self.isPaying = isPaying
    self.today = MXDate.string(from: today)
  }

  /// The rental ended or was removed while the screen was open.
  public var isGone: Bool { leasesLoaded && lease == nil && paidRental == nil }

  /// The twelve months ending with the current one, oldest first.
  public var months: [Month] {
    let current = MXDate.period(of: today)
    let byPeriod = Dictionary((charges ?? []).map { ($0.period, $0) }, uniquingKeysWith: { first, _ in first })
    return (0..<12).reversed().map { back in
      let period = MXDate.addingMonths(-back, to: current)
      return Month(period: period, state: Self.state(of: byPeriod[period]))
    }
  }

  static func state(of charge: LeaseCharge?) -> MonthState {
    guard let charge else { return .none }
    switch charge.status {
    case .paid: return .paid
    case .late: return .late
    case .scheduled, .sent, .expired: return .pending
    }
  }

  /// "5 de 6 meses pagados", or nil before the first charge.
  public var summary: String? {
    let counted = months.filter { $0.state != .none }
    guard !counted.isEmpty else { return nil }
    let paid = counted.filter { $0.state == .paid }.count
    return "\(paid) de \(counted.count) \(counted.count == 1 ? "mes pagado" : "meses pagados")"
  }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token, id = leaseId
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    if isPaying {
      queries.add(
        api.tenantRentals(token: token),
        onValue: { [weak self] rentals in
          let rental = rentals.first { $0.leaseId == id }
          self?.paidRental = rental
          self?.charges = rental?.charges
          self?.leasesLoaded = true
        }, onError: fail)
      return
    }
    queries.add(
      api.leases(token: token),
      onValue: { [weak self] leases in
        self?.lease = leases.first { $0.id == id }
        self?.leasesLoaded = true
      }, onError: fail)
    queries.add(api.leaseCharges(token: token, leaseId: id), onValue: { [weak self] in self?.charges = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }
}

/// The bank accounts shown in the Cuenta tab.
@MainActor
@Observable
public final class AccountsViewModel {
  public internal(set) var accounts: [BankAccount]?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public func start() {
    guard !queries.isRunning else { return }
    queries.add(
      session.api.bankAccounts(token: session.token), onValue: { [weak self] in self?.accounts = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }
}

/// "Nueva renta": one flow that creates the unit and the tenant when they are new, then the lease.
/// Each answer is its own screen; `step(after:)` skips the screens that don't apply.
@MainActor
@Observable
public final class NewRentalViewModel {
  public enum Step: Hashable, Sendable {
    case unit, unitLabel, tenant, tenantName, tenantPhone, rent, dueDay, account
  }

  public enum Choice: Hashable, Sendable {
    case existing(String)
    case new
  }

  public internal(set) var units: [UnitItem] = [] { didSet { loaded.insert(.units); autoselect() } }
  public internal(set) var tenants: [TenantItem] = [] { didSet { loaded.insert(.tenants); autoselect() } }
  public internal(set) var accounts: [BankAccount] = [] { didSet { loaded.insert(.accounts); autoselect() } }

  private enum Source { case units, tenants, accounts }
  private var loaded: Set<Source> = []
  /// True once units, tenants and accounts have each arrived, so an empty list means "none yet".
  public var isLoaded: Bool { loaded.count == 3 }

  public var unitChoice: Choice? { didSet { if unitChoice != oldValue { answerChanged() } } }
  public var unitLabel = "" {
    didSet {
      guard unitLabel != oldValue else { return }
      createdUnitId = nil
      answerChanged()
    }
  }
  public var tenantChoice: Choice? { didSet { if tenantChoice != oldValue { answerChanged() } } }
  public var tenantName = "" {
    didSet {
      guard tenantName != oldValue else { return }
      createdTenantId = nil
      answerChanged()
    }
  }
  public var tenantPhone = "" {
    didSet {
      if tenantPhone != Phone.input(tenantPhone) { tenantPhone = Phone.input(tenantPhone) }
      guard tenantPhone != oldValue else { return }
      createdTenantId = nil
      answerChanged()
    }
  }
  public var rentText = "" { didSet { if rentText != oldValue { answerChanged() } } }
  public var dueDay: Int { didSet { if dueDay != oldValue { answerChanged() } } }
  public var bankAccountId: String?

  public private(set) var isSaving = false
  public private(set) var errorMessage: String?

  public static let maxRentCentavos = 100_000_000

  /// Kept after a partial failure so a retry doesn't create the unit or the tenant twice; editing
  /// that answer drops it, so the retry creates what the form now says.
  private var createdUnitId: String?
  private var createdTenantId: String?

  private let session: SessionContext
  private let ownPhone: String?
  private let today: Date
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, ownPhone: String? = nil, today: Date = Date()) {
    self.session = session
    self.ownPhone = ownPhone
    self.today = today
    self.dueDay = min(MXDate.day(of: today), 28)
  }

  public var availableUnits: [UnitItem] { units.filter { !$0.archived && $0.activeLeaseId == nil } }
  public var usableAccounts: [BankAccount] { accounts.filter { $0.status.isUsable } }
  public var needsAccount: Bool { isLoaded && usableAccounts.isEmpty }

  // MARK: Steps

  public var firstStep: Step { availableUnits.isEmpty ? .unitLabel : .unit }

  public func step(after step: Step) -> Step? {
    switch step {
    case .unit: return unitChoice == .new ? .unitLabel : tenantEntry
    case .unitLabel: return tenantEntry
    case .tenant: return tenantChoice == .new ? .tenantName : .rent
    case .tenantName: return .tenantPhone
    case .tenantPhone: return .rent
    case .rent: return .dueDay
    case .dueDay: return usableAccounts.count > 1 ? .account : nil
    case .account: return nil
    }
  }

  private var tenantEntry: Step { tenants.isEmpty ? .tenantName : .tenant }

  public func isLast(_ step: Step) -> Bool { self.step(after: step) == nil }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .unit: return unitChoice != nil
    case .unitLabel: return isUnitLabelValid
    case .tenant: return tenantChoice != nil
    case .tenantName: return isTenantNameValid
    case .tenantPhone: return isTenantPhoneUsable
    case .rent: return rentCentavos != nil
    case .dueDay: return (1...31).contains(dueDay) && (!isLast(step) || canSave)
    case .account: return canSave
    }
  }

  // MARK: Answers

  public var isUnitLabelValid: Bool {
    let l = unitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    return !l.isEmpty && l.utf16.count <= 80
  }

  public var isTenantNameValid: Bool {
    let n = tenantName.trimmingCharacters(in: .whitespacesAndNewlines)
    return !n.isEmpty && n.utf16.count <= 120
  }

  /// An existing tenant with the phone typed for a new one; the landlord should pick them instead.
  /// The tenant this form already created on a failed save is not a duplicate.
  public var duplicateTenant: TenantItem? {
    guard Phone.isValid(tenantPhone) else { return nil }
    return tenants.first { $0.phone == Phone.normalize(tenantPhone) && $0.id != createdTenantId }
  }

  public var isOwnPhone: Bool { Phone.isValid(tenantPhone) && Phone.normalize(tenantPhone) == ownPhone }

  private var isTenantPhoneUsable: Bool { Phone.isValid(tenantPhone) && duplicateTenant == nil && !isOwnPhone }

  public var phoneHint: String? {
    if isOwnPhone { return Messages.ownPhone }
    if let duplicate = duplicateTenant {
      return "Ya tienes a \(duplicate.name) con ese celular. Regresa y elígelo de la lista."
    }
    return Messages.phoneHint(for: tenantPhone)
  }

  public var rentCentavos: Int? {
    guard let c = Money.parsePesos(rentText), c > 0, c <= Self.maxRentCentavos else { return nil }
    return c
  }

  public var rentHint: String? {
    guard !rentText.isEmpty else { return nil }
    return rentCentavos == nil ? "Escribe la renta en pesos, por ejemplo 12500." : nil
  }

  /// The rental starts today, unless this month's pay day has already passed: then it starts on
  /// the 1st of next month, so a new rental never opens with a charge that is already overdue.
  public var startDate: String {
    let todayString = MXDate.string(from: today)
    let period = MXDate.period(of: todayString)
    if MXDate.dueDate(period: period, dueDay: dueDay) >= todayString { return todayString }
    return MXDate.addingMonths(1, to: period) + "-01"
  }

  public var firstDueDate: String { MXDate.dueDate(period: MXDate.period(of: startDate), dueDay: dueDay) }

  /// "El primer cobro es el 5 dic." under the pay day.
  public var firstChargeText: String { "El primer cobro es el \(MXDate.short(firstDueDate))." }

  public var account: BankAccount? { usableAccounts.first { $0.id == bankAccountId } }

  public var canSave: Bool {
    guard !isSaving, rentCentavos != nil, account != nil, (1...31).contains(dueDay) else { return false }
    let unitReady: Bool
    switch unitChoice {
    case .existing(let id)?: unitReady = availableUnits.contains { $0.id == id }
    case .new?, nil: unitReady = isUnitLabelValid || createdUnitId != nil
    }
    let tenantReady: Bool
    switch tenantChoice {
    case .existing(let id)?: tenantReady = tenants.contains { $0.id == id }
    case .new?, nil:
      tenantReady = createdTenantId != nil || (isTenantNameValid && isTenantPhoneUsable)
    }
    return unitReady && tenantReady
  }

  private func autoselect() {
    if loaded.contains(.units) {
      if case .existing(let id)? = unitChoice, !availableUnits.contains(where: { $0.id == id }) { unitChoice = nil }
      if unitChoice == nil && availableUnits.isEmpty { unitChoice = .new }
    }
    if loaded.contains(.tenants) {
      if case .existing(let id)? = tenantChoice, !tenants.contains(where: { $0.id == id }) { tenantChoice = nil }
      if tenantChoice == nil && tenants.isEmpty { tenantChoice = .new }
    }
    if bankAccountId == nil || !usableAccounts.contains(where: { $0.id == bankAccountId }) {
      bankAccountId = usableAccounts.first?.id
    }
  }

  // MARK: Live data and saving

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    queries.add(api.units(token: token), onValue: { [weak self] in self?.units = $0 }, onError: fail)
    queries.add(api.tenants(token: token), onValue: { [weak self] in self?.tenants = $0 }, onError: fail)
    queries.add(api.bankAccounts(token: token), onValue: { [weak self] in self?.accounts = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  /// The error from the last save describes answers that are no longer there.
  private func answerChanged() {
    if !isSaving { errorMessage = nil }
  }

  /// Creates what is new, then the lease. Returns the lease id.
  public func save() async -> String? {
    guard canSave, let rent = rentCentavos, let accountId = account?.id else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    let api = session.api, token = session.token
    do {
      let unitId: String
      if case .existing(let id)? = unitChoice {
        unitId = id
      } else if let createdUnitId {
        unitId = createdUnitId
      } else {
        unitId = try await api.createUnit(
          token: token, label: unitLabel.trimmingCharacters(in: .whitespacesAndNewlines), address: nil)
        createdUnitId = unitId
      }
      let tenantId: String
      if case .existing(let id)? = tenantChoice {
        tenantId = id
      } else if let createdTenantId {
        tenantId = createdTenantId
      } else {
        tenantId = try await api.createTenant(
          token: token, name: tenantName.trimmingCharacters(in: .whitespacesAndNewlines),
          phone: Phone.normalize(tenantPhone))
        createdTenantId = tenantId
      }
      return try await api.createLease(
        token: token,
        lease: NewLease(
          unitId: unitId, tenantId: tenantId, bankAccountId: accountId, rentCentavos: rent, dueDay: dueDay,
          startDate: startDate))
    } catch {
      errorMessage = session.onError(error)
      return nil
    }
  }
}
