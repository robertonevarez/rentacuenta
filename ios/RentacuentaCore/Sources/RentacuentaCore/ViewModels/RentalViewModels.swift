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
  /// The backend's date, or the phone's until it arrives.
  public internal(set) var today = MXDate.provisionalToday()

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public var isLoaded: Bool { leases != nil && units != nil && paying != nil }

  public var rentals: [LeaseItem] {
    (leases ?? []).filter { $0.status == "active" }
      .sorted { $0.unitLabel.localizedStandardCompare($1.unitLabel) == .orderedAscending }
  }

  /// Rentals you collected that ended, most recent end first. The landlord can still open them for the
  /// tenant link and the months that are left.
  public var endedLeases: [LeaseItem] {
    (leases ?? []).filter { $0.status != "active" }.sorted { ($0.endDate ?? "") > ($1.endDate ?? "") }
  }

  public var freeUnits: [UnitItem] { (units ?? []).filter { !$0.archived && $0.activeLeaseId == nil } }

  /// Rentals you pay that are still running.
  public var payingRentals: [TenantRental] { (paying ?? []).filter(\.isActive) }

  /// Rentals you paid that ended, kept as history (and for months still payable).
  public var endedRentals: [TenantRental] { (paying ?? []).filter { !$0.isActive } }

  public var isEmpty: Bool {
    isLoaded && rentals.isEmpty && freeUnits.isEmpty && payingRentals.isEmpty && endedRentals.isEmpty
      && endedLeases.isEmpty
  }

  /// A load that failed before every list arrived; the screen offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { isLoaded ? nil : errorMessage }

  /// Section labels only when both kinds are on screen.
  public var labelsSections: Bool { !rentals.isEmpty && !payingRentals.isEmpty }

  /// "Depto 3 · día 5", the start date for a rental that hasn't begun, or "Depto 3 · terminó el 30 nov".
  public static func detail(for lease: LeaseItem, today: String) -> String {
    if lease.status != "active" {
      return "\(lease.unitLabel) · \(lease.endDate.map { "terminó el \(MXDate.short($0))" } ?? "terminó")"
    }
    return detail(unitLabel: lease.unitLabel, dueDay: lease.dueDay, startDate: lease.startDate, today: today)
  }

  /// "Casa · día 5", or "Casa · terminó el 30 nov" once the rental ended.
  public static func detail(for rental: TenantRental, today: String) -> String {
    if !rental.isActive {
      return "\(rental.unitLabel) · \(rental.endDate.map { "terminó el \(MXDate.short($0))" } ?? "terminó")"
    }
    return detail(unitLabel: rental.unitLabel, dueDay: rental.dueDay, startDate: rental.startDate, today: today)
  }

  private static func detail(unitLabel: String, dueDay: Int, startDate: String, today: String) -> String {
    if startDate > today { return "\(unitLabel) · empieza el \(MXDate.short(startDate))" }
    return "\(unitLabel) · día \(dueDay)"
  }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    queries.add(api.leases(token: token), onValue: { [weak self] in self?.leases = $0 }, onError: fail)
    queries.add(api.units(token: token), onValue: { [weak self] in self?.units = $0 }, onError: fail)
    queries.add(api.tenantRentals(token: token), onValue: { [weak self] in self?.paying = $0 }, onError: fail)
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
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
  /// The tenant page link of a collected rental; nil while loading or when the lease has none.
  public internal(set) var tenantLink: TenantLink?
  public private(set) var tenantLinkLoaded = false
  public private(set) var isRegeneratingLink = false
  /// Months and extras on screen that turned paid with CoDi® while subscribed.
  public private(set) var paidTransition = LiveTransition()
  /// "Generar enlace" and "Generar nuevo enlace".
  public private(set) var linkOutcomes = SubmitOutcomes()

  /// The backend's date, or `today` from init until it arrives.
  public internal(set) var today: String

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, leaseId: String, isPaying: Bool = false, today: Date = Date()) {
    self.session = session
    self.leaseId = leaseId
    self.isPaying = isPaying
    self.today = MXDate.provisionalToday(now: today)
  }

  /// The rental ended or was removed while the screen was open.
  public var isGone: Bool { leasesLoaded && lease == nil && paidRental == nil }

  /// A load that failed before the rental arrived; the screen offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { lease == nil && paidRental == nil && !isGone ? errorMessage : nil }

  /// The rent months in "Pagos", newest first. Extras have their own section and never reach the
  /// strip, the summary or the pinned button.
  public var payments: [LeaseCharge] { (charges ?? []).filter { !$0.isExtra } }

  /// "Otros cobros", newest due first.
  public var extras: [LeaseCharge] { (charges ?? []).filter(\.isExtra) }

  /// "Otros cobros" shows for the landlord while the rental runs (to add one) or once it has any; for
  /// the tenant only when there is one.
  public var showsExtras: Bool {
    guard charges != nil else { return false }
    return !extras.isEmpty || canAddExtra
  }

  /// "Nuevo cobro": only the landlord, only while the rental runs.
  public var canAddExtra: Bool { canEditLease }

  /// The line under an extra: "Pagado el 5 nov", "Pendiente · vence el 20 nov" or "Atrasado · venció
  /// el 2 nov".
  public static func extraDetail(for charge: LeaseCharge, today: String) -> String {
    guard charge.status != .paid else { return paymentDetail(for: charge) }
    let days = MXDate.days(from: charge.dueDate, to: today)
    let due = days == 0 ? "vence hoy" : "\(days > 0 ? "venció" : "vence") el \(MXDate.short(charge.dueDate))"
    return "\(charge.badge.label) · \(due)"
  }

  private var chargesByPeriod: [String: LeaseCharge] {
    Dictionary(payments.map { ($0.period, $0) }, uniquingKeysWith: { first, _ in first })
  }

  private var periods: [String] {
    let current = MXDate.period(of: today)
    return (0..<12).reversed().map { MXDate.addingMonths(-$0, to: current) }
  }

  /// The twelve months ending with the current one, oldest first.
  public var months: [Month] {
    let byPeriod = chargesByPeriod
    return periods.map { Month(period: $0, state: Self.state(of: byPeriod[$0])) }
  }

  static func state(of charge: LeaseCharge?) -> MonthState {
    guard let charge else { return .none }
    switch charge.status {
    case .paid: return .paid
    case .late: return .late
    case .scheduled, .sent, .expired: return .pending
    }
  }

  /// The rental is still running.
  public var isActive: Bool {
    if let lease { return lease.status == "active" }
    return paidRental?.isActive == true
  }

  /// "Editar renta" and "Terminar renta": only the landlord, only while the rental runs.
  public var canEditLease: Bool { lease?.status == "active" }

  /// The charge the "Cobrar ahora" or "Pagar" block leads with: the earliest unpaid one that can be
  /// collected (the rental runs) or paid (the backend says it is payable, even after the rental ended).
  public var dueCharge: LeaseCharge? {
    if isPaying { return paidRental?.dueCharge }
    return isActive ? payments.firstUnpaid : nil
  }

  public var dueStatus: RentStatus? { dueCharge.map { RentStatus(due: $0, today: today) } }

  /// Whether an unpaid month in "Pagos" (or an extra) opens the "Cobrar ahora" or "Pagar" sheet.
  public func canRequest(_ charge: LeaseCharge) -> Bool {
    guard charge.status != .paid else { return false }
    return isPaying ? paidRental != nil && charge.payable : isActive
  }

  /// The sheet's subject: the tenant and their celular when collecting, the landlord and your own
  /// celular when paying.
  public func paymentTarget(for charge: LeaseCharge, ownPhone: String? = nil) -> PaymentTarget? {
    guard canRequest(charge) else { return nil }
    if let lease {
      return PaymentTarget(charge: charge, name: lease.tenantName, phone: lease.tenantPhone, unitLabel: lease.unitLabel)
    }
    if let paidRental {
      return PaymentTarget(
        charge: charge, name: paidRental.landlordName, phone: ownPhone ?? "", unitLabel: paidRental.unitLabel)
    }
    return nil
  }

  /// A charge paid with CoDi® has a receipt; one the landlord marked paid without CoDi® has none.
  public static func hasReceipt(_ charge: LeaseCharge) -> Bool { charge.status == .paid && charge.badge == .paid }

  /// The line under a month in "Pagos": "Pagado el 5 nov", "Pagado el 5 nov · sin CoDi®", "Pendiente"
  /// or "Atrasado".
  public static func paymentDetail(for charge: LeaseCharge) -> String {
    guard charge.status == .paid, let paidDate = charge.paidDate else { return charge.badge.label }
    let paid = "Pagado el \(MXDate.short(paidDate))"
    return charge.badge == .paidDeclared ? "\(paid) · sin CoDi®" : paid
  }

  /// The paid month whose receipt is being fetched.
  public private(set) var receiptLoadingId: String?

  /// Fetches a paid month's receipt once, for the PDF; nil (with `errorMessage` set) when it fails.
  public func receipt(for charge: LeaseCharge) async -> Receipt? {
    guard Self.hasReceipt(charge), receiptLoadingId == nil else { return nil }
    receiptLoadingId = charge.id
    errorMessage = nil
    defer { receiptLoadingId = nil }
    do {
      for try await receipt in session.api.receipt(token: session.token, chargeId: charge.id) { return receipt }
      errorMessage = Messages.generic
    } catch {
      errorMessage = session.onError(error)
    }
    return nil
  }

  /// "5 de 6 meses pagados", or nil before the first charge. A month counts once it is paid or its
  /// due date has come; one that isn't due yet can't be behind.
  public var summary: String? {
    let byPeriod = chargesByPeriod
    let counted = periods.compactMap { byPeriod[$0] }.filter { $0.status == .paid || $0.dueDate <= today }
    guard !counted.isEmpty else { return nil }
    let paid = counted.filter { $0.status == .paid }.count
    return "\(paid) de \(counted.count) \(counted.count == 1 ? "mes pagado" : "meses pagados")"
  }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token, id = leaseId
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    paidTransition.reset()
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
    if isPaying {
      queries.add(
        api.tenantRentals(token: token),
        onValue: { [weak self] rentals in
          let rental = rentals.first { $0.leaseId == id }
          self?.paidRental = rental
          self?.charges = rental?.charges
          self?.paidTransition.observe(leaseCharges: rental?.charges ?? [])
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
    queries.add(
      api.leaseCharges(token: token, leaseId: id),
      onValue: { [weak self] charges in
        self?.charges = charges
        self?.paidTransition.observe(leaseCharges: charges)
      }, onError: fail)
    queries.add(
      api.tenantLink(token: token, leaseId: id),
      onValue: { [weak self] link in
        self?.tenantLink = link
        self?.tenantLinkLoaded = true
      }, onError: fail)
  }

  /// "Generar nuevo enlace": the old tenant page link stops working. Returns whether it worked.
  public func regenerateTenantLink() async -> Bool {
    guard !isPaying, !isRegeneratingLink else { return false }
    isRegeneratingLink = true
    errorMessage = nil
    defer { isRegeneratingLink = false }
    do {
      tenantLink = try await session.api.regenerateTenantLink(token: session.token, leaseId: leaseId)
      linkOutcomes.succeed()
      return true
    } catch {
      errorMessage = session.onError(error)
      linkOutcomes.fail()
      return false
    }
  }

  public func stop() { queries.cancel() }
}

/// The bank accounts shown in the Cuenta tab.
@MainActor
@Observable
public final class AccountsViewModel {
  public internal(set) var accounts: [BankAccount]?
  public private(set) var errorMessage: String?
  /// CLABEs that turned "Activa" while subscribed; Cuenta plays the money haptic.
  public private(set) var activationTransition = LiveTransition()

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    activationTransition.reset()
    queries.add(
      session.api.bankAccounts(token: session.token),
      onValue: { [weak self] accounts in
        self?.accounts = accounts
        self?.activationTransition.observe(accounts: accounts)
      },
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

  public internal(set) var units: [UnitItem] = [] {
    didSet {
      for unit in units { unitLabels[unit.id] = unit.label }
      loaded.insert(.units)
      autoselect()
    }
  }
  public internal(set) var tenants: [TenantItem] = [] { didSet { loaded.insert(.tenants); autoselect() } }
  public internal(set) var accounts: [BankAccount] = [] { didSet { loaded.insert(.accounts); autoselect() } }

  private enum Source { case units, tenants, accounts, today }
  private var loaded: Set<Source> = []
  /// True once units, tenants, accounts and the server's date have each arrived, so an empty list
  /// means "none yet" and the start date never comes from the phone.
  public var isLoaded: Bool { loaded.count == 4 }

  /// A load that failed before everything arrived; the sheet offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { isLoaded ? nil : errorMessage }

  public var unitChoice: Choice? {
    didSet {
      guard unitChoice != oldValue else { return }
      if !isAutoselecting && unitChoice != nil { lostUnitLabel = nil }
      answerChanged()
    }
  }
  public var unitLabel = "" {
    didSet {
      guard unitLabel != oldValue else { return }
      createdUnitId = nil
      if !unitLabel.isEmpty { lostUnitLabel = nil }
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
  public var bankAccountId: String? {
    didSet {
      if let bankAccountId { bankAccountIdBeforeLoss = bankAccountId }
      // Only a pick clears the error; the list dropping a failed account must not hide why.
      if bankAccountId != oldValue, !isAutoselecting { answerChanged() }
    }
  }
  /// The last account chosen, kept after it stops being usable so the flow can name it.
  private var bankAccountIdBeforeLoss: String?

  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()
  /// The step where the answer behind `errorMessage` is typed; nil when no single answer caused it.
  public private(set) var errorStep: Step?
  /// The chosen property, dropped because it got a rental while this flow was open.
  public private(set) var lostUnitLabel: String?
  /// The backend's date, or the phone's (or the one passed to init) until it arrives.
  public internal(set) var today: String {
    didSet {
      loaded.insert(.today)
      // The suggested pay day follows the server's date until someone picks one.
      if dueDay == Self.suggestedDueDay(oldValue) { dueDay = Self.suggestedDueDay(today) }
    }
  }

  public static let maxRentCentavos = 100_000_000

  /// Kept after a partial failure so a retry doesn't create the unit or the tenant twice; editing
  /// that answer drops it, so the retry creates what the form now says.
  private var createdUnitId: String?
  private var createdTenantId: String?
  private var unitLabels: [String: String] = [:]
  private var isAutoselecting = false
  private var didSave = false

  private let session: SessionContext
  private let ownPhone: String?
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, ownPhone: String? = nil, today: Date = Date()) {
    self.session = session
    self.ownPhone = ownPhone
    let todayString = MXDate.provisionalToday(now: today)
    self.today = todayString
    self.dueDay = Self.suggestedDueDay(todayString)
  }

  private static func suggestedDueDay(_ today: String) -> Int {
    min(Int(today.suffix(2)) ?? 1, 28)
  }

  public var availableUnits: [UnitItem] { units.filter { !$0.archived && $0.activeLeaseId == nil } }
  public var usableAccounts: [BankAccount] { accounts.filter { $0.status.isUsable } }
  public var needsAccount: Bool { isLoaded && usableAccounts.isEmpty }

  /// Why "Primero, tu CLABE" shows when there were CLABEs: CoDi® rejected them, maybe while this flow
  /// was open. "Agregar CLABE" sits right below, so the message doesn't repeat it.
  public var needsAccountMessage: String? {
    guard needsAccount else { return nil }
    if let rejected = accounts.first(where: { $0.id == bankAccountIdBeforeLoss }) ?? accounts.first {
      return rejected.problemMessage
    }
    return errorMessage
  }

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

  public var isUnitLabelValid: Bool { TextLimit.length(unitLabel) > 0 && TextLimit.fits(unitLabel, TextLimit.unitLabel) }
  public var unitLabelHint: String? { TextLimit.hint(unitLabel, TextLimit.unitLabel) }

  public var isTenantNameValid: Bool {
    TextLimit.length(tenantName) > 0 && TextLimit.fits(tenantName, TextLimit.personName)
  }
  public var tenantNameHint: String? { TextLimit.hint(tenantName, TextLimit.personName) }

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

  public var rentHint: String? { Messages.rentHint(rentText, max: Self.maxRentCentavos) }

  /// The rental starts today, unless this month's pay day has already passed: then it starts on
  /// the 1st of next month, so a new rental never opens with a charge that is already overdue.
  public var startDate: String {
    let period = MXDate.period(of: today)
    if MXDate.dueDate(period: period, dueDay: dueDay) >= today { return today }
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

  /// "Depto 3 ya tiene una renta. Regresa y elige otra propiedad." on the property and last steps.
  public var lostUnitMessage: String? {
    lostUnitLabel.map { "\($0) ya tiene una renta. Regresa y elige otra propiedad." }
  }

  /// What a step's footer says about the last save: the error on the step where its answer is typed,
  /// and on the last step the error with where to go back to.
  public func footerError(for step: Step) -> String? {
    if let lostUnitMessage, step == .unit || isLast(step) { return lostUnitMessage }
    guard let errorMessage else { return nil }
    if errorStep == step { return errorMessage }
    guard isLast(step) else { return nil }
    switch errorStep {
    case nil: return errorMessage
    case .unit?, .unitLabel?: return "\(errorMessage) Regresa a la propiedad."
    case .tenantPhone?: return "\(errorMessage) Regresa al celular de tu inquilino."
    case .account?: return "\(errorMessage) Regresa a la cuenta."
    case .rent?: return "\(errorMessage) Regresa a la renta."
    default: return errorMessage
    }
  }

  /// The step whose answer a server error is about.
  private func step(for error: Error) -> Step? {
    switch (error as? APIError)?.code {
    case "INQUILINO_EXISTE", "TELEFONO_PROPIO", "TELEFONO_INVALIDO": return .tenantPhone
    case "UNIDAD_OCUPADA":
      if case .existing? = unitChoice { return .unit }
      return .unitLabel
    case "CUENTA_NO_VALIDA": return step(after: .dueDay) == .account ? .account : .dueDay
    // Another account or a $0.01 rent fixes it; without an account question, only the rent can change.
    case "CLABE_DE_PRUEBA": return step(after: .dueDay) == .account ? .account : .rent
    default: return nil
    }
  }

  private func autoselect() {
    isAutoselecting = true
    defer { isAutoselecting = false }
    if loaded.contains(.units) {
      if case .existing(let id)? = unitChoice, !availableUnits.contains(where: { $0.id == id }) {
        unitChoice = nil
        // A unit the server archived just disappears; one that got a rental is named.
        if !isSaving && !didSave, units.contains(where: { $0.id == id && !$0.archived }) { lostUnitLabel = unitLabels[id] }
      }
      if unitChoice == nil && availableUnits.isEmpty { unitChoice = .new }
    }
    if loaded.contains(.tenants) {
      if case .existing(let id)? = tenantChoice, !tenants.contains(where: { $0.id == id }) { tenantChoice = nil }
      if tenantChoice == nil && tenants.isEmpty { tenantChoice = .new }
    }
    if bankAccountId == nil || !usableAccounts.contains(where: { $0.id == bankAccountId }) {
      bankAccountId = (usableAccounts.first { $0.status == .active } ?? usableAccounts.first)?.id
    }
  }

  // MARK: Live data and saving

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    if !isLoaded {
      errorMessage = nil
      errorStep = nil
    }
    queries.add(api.units(token: token), onValue: { [weak self] in self?.units = $0 }, onError: fail)
    queries.add(api.tenants(token: token), onValue: { [weak self] in self?.tenants = $0 }, onError: fail)
    queries.add(api.bankAccounts(token: token), onValue: { [weak self] in self?.accounts = $0 }, onError: fail)
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  /// The error from the last save describes answers that are no longer there.
  private func answerChanged() {
    if !isSaving {
      errorMessage = nil
      errorStep = nil
    }
  }

  /// Creates what is new, then the lease. Returns the lease id.
  public func save() async -> String? {
    guard canSave, let rent = rentCentavos, let accountId = account?.id else { return nil }
    isSaving = true
    errorMessage = nil
    errorStep = nil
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
      let leaseId = try await api.createLease(
        token: token,
        lease: NewLease(
          unitId: unitId, tenantId: tenantId, bankAccountId: accountId, rentCentavos: rent, dueDay: dueDay,
          startDate: startDate))
      didSave = true
      outcomes.succeed()
      return leaseId
    } catch {
      errorMessage = session.onError(error)
      errorStep = step(for: error)
      outcomes.fail()
      return nil
    }
  }
}
