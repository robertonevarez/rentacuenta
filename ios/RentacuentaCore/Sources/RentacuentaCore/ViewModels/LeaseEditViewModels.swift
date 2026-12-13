import Foundation
import Observation

/// "Editar renta": rent, pay day and (when there is another usable CLABE) the account of an active
/// rental, one question per screen, sending only what changed (`leases.update`).
@MainActor
@Observable
public final class EditRentalViewModel {
  public enum Step: Hashable, Sendable { case rent, dueDay, account }

  public static let maxRentCentavos = NewRentalViewModel.maxRentCentavos

  public let lease: LeaseItem
  public var rentText: String { didSet { if rentText != oldValue { answerChanged() } } }
  public var dueDay: Int { didSet { if dueDay != oldValue { answerChanged() } } }
  public var bankAccountId: String { didSet { if bankAccountId != oldValue { answerChanged() } } }

  public internal(set) var accounts: [BankAccount]?
  /// The rental's charges, for what happens to this month's rent.
  public internal(set) var charges: [LeaseCharge]?
  /// The backend's date, or the phone's (or the one passed to init) until it arrives.
  public internal(set) var today: String { didSet { todayLoaded = true } }
  private var todayLoaded = false

  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  /// The step where the answer behind `errorMessage` is typed; nil when no single answer caused it.
  public private(set) var errorStep: Step?
  public private(set) var outcomes = SubmitOutcomes()

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, lease: LeaseItem, today: Date = Date()) {
    self.session = session
    self.lease = lease
    self.rentText = Self.pesosText(lease.rentCentavos)
    self.dueDay = lease.dueDay
    self.bankAccountId = lease.bankAccountId
    self.today = MXDate.provisionalToday(now: today)
  }

  /// What the rent field starts with: "12500", or "12500.50" with centavos, so it parses back the same.
  static func pesosText(_ centavos: Int) -> String {
    let pesos = centavos / 100, cents = centavos % 100
    return cents == 0 ? "\(pesos)" : String(format: "%d.%02d", pesos, cents)
  }

  /// Accounts, charges and the server's date have arrived, so the steps and the note don't change under
  /// the person.
  public var isLoaded: Bool { accounts != nil && charges != nil && todayLoaded }

  /// A load that failed before everything arrived; the sheet offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { isLoaded ? nil : errorMessage }

  // MARK: Answers

  public var rentCentavos: Int? {
    guard let c = Money.parsePesos(rentText), c > 0, c <= Self.maxRentCentavos else { return nil }
    return c
  }

  public var rentHint: String? { Messages.rentHint(rentText, max: Self.maxRentCentavos) }

  public var rentChanged: Bool { rentCentavos.map { $0 != lease.rentCentavos } ?? false }
  public var dueDayChanged: Bool { dueDay != lease.dueDay }
  public var accountChanged: Bool { bankAccountId != lease.bankAccountId }
  public var hasChanges: Bool { rentChanged || dueDayChanged || accountChanged }

  /// The usable CLABEs, plus the current one when it can no longer be used, so keeping it stays a
  /// choice (the backend allows it) and its status word says why to switch.
  public var accountChoices: [BankAccount] {
    let all = accounts ?? []
    let usable = all.filter { $0.status.isUsable }
    if usable.contains(where: { $0.id == lease.bankAccountId }) { return usable }
    return (all.first { $0.id == lease.bankAccountId }.map { [$0] } ?? []) + usable
  }

  public var account: BankAccount? { accountChoices.first { $0.id == bankAccountId } }

  /// The account question only when there is another usable CLABE to move the rent to.
  public var asksAccount: Bool {
    (accounts ?? []).contains { $0.status.isUsable && $0.id != lease.bankAccountId }
  }

  public var changes: LeaseChanges {
    LeaseChanges(
      rentCentavos: rentChanged ? rentCentavos : nil, dueDay: dueDayChanged ? dueDay : nil,
      bankAccountId: accountChanged ? bankAccountId : nil)
  }

  public var canSave: Bool {
    !isSaving && rentCentavos != nil && (1...31).contains(dueDay) && hasChanges
      && (!accountChanged || account?.status.isUsable == true)
  }

  // MARK: Steps

  public func step(after step: Step) -> Step? {
    switch step {
    case .rent: return .dueDay
    case .dueDay: return asksAccount ? .account : nil
    case .account: return nil
    }
  }

  public func isLast(_ step: Step) -> Bool { self.step(after: step) == nil }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .rent: return rentCentavos != nil
    case .dueDay: return (1...31).contains(dueDay) && (!isLast(step) || canSave)
    case .account: return canSave
    }
  }

  /// The error on the step where its answer is typed, and on the last step with where to go back to.
  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step { return errorMessage }
    guard isLast(step) else { return nil }
    switch errorStep {
    case .rent?: return "\(errorMessage) Regresa a la renta."
    case .dueDay?: return "\(errorMessage) Regresa al día de pago."
    default: return errorMessage
    }
  }

  // MARK: This month's charge

  private var period: String { MXDate.period(of: today) }
  private var currentCharge: LeaseCharge? { charges?.first { $0.period == period && !$0.isExtra } }

  /// What saving does to this month's charge, by the backend's rule (`syncCurrentCharge`): it follows
  /// the new rent and pay day only while it is unpaid, not late and has no CoDi® request in progress.
  /// Nil when neither the rent nor the pay day changed (the account is read when a request is sent).
  public var currentMonthNote: String? {
    guard let rent = rentCentavos, rentChanged || dueDayChanged else { return nil }
    let month = MXDate.monthName(period)
    let nextMonth = MXDate.monthName(MXDate.addingMonths(1, to: period))
    let due = MXDate.dueDate(period: period, dueDay: dueDay)
    let covers = due >= lease.startDate && (lease.endDate.map { due <= $0 } ?? true)
    guard let charge = currentCharge else {
      return covers
        ? "Este mes se cobra \(Money.short(centavos: rent)) el \(MXDate.short(due))."
        : "El cambio aplica desde \(nextMonth)."
    }
    switch charge.status {
    case .paid:
      return "La renta de \(month) ya está pagada y no cambia. El cambio aplica desde \(nextMonth)."
    case .late:
      return "La renta de \(month) ya está atrasada y no cambia. El cambio aplica desde \(nextMonth)."
    case .sent:
      return Self.inProgressNote(month: month, nextMonth: nextMonth)
    case .scheduled, .expired:
      if let status = charge.latestAttempt?.status, AttemptStatus(rawValue: status)?.isOpen == true {
        return Self.inProgressNote(month: month, nextMonth: nextMonth)
      }
      if !covers { return "Con el nuevo día de pago, \(month) queda fuera de la renta y no se cobra." }
      return "La renta de \(month) cambia a \(Money.short(centavos: rent)) y vence el \(MXDate.short(due))."
    }
  }

  private static func inProgressNote(month: String, nextMonth: String) -> String {
    "Hay una solicitud de CoDi® en camino para \(month), así que ese mes no cambia. El cambio aplica desde \(nextMonth)."
  }

  // MARK: Live data and saving

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    queries.add(api.bankAccounts(token: token), onValue: { [weak self] in self?.accounts = $0 }, onError: fail)
    queries.add(
      api.leaseCharges(token: token, leaseId: lease.id), onValue: { [weak self] in self?.charges = $0 }, onError: fail)
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  private func answerChanged() {
    guard !isSaving else { return }
    errorMessage = nil
    errorStep = nil
  }

  /// Sends only what changed. Returns whether it worked.
  public func save() async -> Bool {
    guard canSave else { return false }
    isSaving = true
    errorMessage = nil
    errorStep = nil
    defer { isSaving = false }
    do {
      try await session.api.updateLease(token: session.token, leaseId: lease.id, changes: changes)
      outcomes.succeed()
      return true
    } catch {
      errorMessage = session.onError(error)
      errorStep = step(for: error)
      outcomes.fail()
      return false
    }
  }

  /// The step whose answer a server error is about.
  private func step(for error: Error) -> Step? {
    switch (error as? APIError)?.code {
    // Another account or a $0.01 rent fixes it; without an account question, only the rent can change.
    case "CLABE_DE_PRUEBA": return asksAccount ? .account : .rent
    case "CUENTA_NO_VALIDA": return asksAccount ? .account : nil
    case "DATOS_INVALIDOS": return rentCentavos == nil ? .rent : nil
    default: return nil
    }
  }
}

/// "Terminar renta": the last day of the rental, from today on, then a destructive confirmation
/// (`leases.end`). A date today ends it now; a later one keeps it running and charging until then.
@MainActor
@Observable
public final class EndRentalViewModel {
  public let leaseId: String
  public let startDate: String
  public var endDate: String { didSet { if endDate != oldValue, !isSaving { errorMessage = nil } } }
  /// The backend's date, or the phone's (or the one passed to init) until it arrives.
  public internal(set) var today: String {
    didSet { if endDate < minDate { endDate = minDate } }
  }
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, lease: LeaseItem, today: Date = Date()) {
    self.session = session
    self.leaseId = lease.id
    self.startDate = lease.startDate
    let todayString = MXDate.provisionalToday(now: today)
    self.today = todayString
    let earliest = max(todayString, lease.startDate)
    self.endDate = lease.endDate.map { max($0, earliest) } ?? earliest
  }

  /// The earliest end date offered: today, or the start of a rental that hasn't begun.
  public var minDate: String { max(today, startDate) }

  public var isEndDateValid: Bool { MXDate.date(from: endDate) != nil && endDate >= minDate }
  public var endsNow: Bool { endDate <= today }
  public var canSave: Bool { isEndDateValid && !isSaving }

  /// Under the date: when the rental stops.
  public var dateNote: String {
    endsNow ? "La renta termina hoy." : "La renta sigue activa hasta el \(MXDate.short(endDate))."
  }

  public var confirmationTitle: String {
    endsNow ? "¿Terminar la renta hoy?" : "¿Terminar la renta el \(MXDate.short(endDate))?"
  }

  /// What ending does to the charges (`removeChargesAfterEnd`) and, when it ends now, the tenant link.
  public var confirmationMessage: String {
    let day = endsNow ? "hoy" : "el \(MXDate.short(endDate))"
    let link = endsNow ? " El enlace de tu inquilino deja de funcionar." : ""
    return "Se quitan los meses sin pagar que vencen después de \(day). Los anteriores tu inquilino todavía los puede pagar.\(link)"
  }

  public func start() {
    guard !queries.isRunning else { return }
    queries.add(
      session.api.today(token: session.token), onValue: { [weak self] in self?.today = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }

  public func save() async -> Bool {
    guard canSave else { return false }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      try await session.api.endLease(token: session.token, leaseId: leaseId, endDate: endDate)
      return true
    } catch {
      errorMessage = session.onError(error)
      return false
    }
  }
}
