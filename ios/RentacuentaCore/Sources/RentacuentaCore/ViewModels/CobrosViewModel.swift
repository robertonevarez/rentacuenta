import Foundation
import Observation

/// Landlord home. Combines this month's charges with the setup data so the empty state can
/// show the next step.
@MainActor
@Observable
public final class CobrosViewModel {
  public enum Content: Equatable {
    case loading
    case setup([SetupStep])
    case list
  }

  public struct SetupStep: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case clabe, rental }
    public let kind: Kind
    /// The checklist item, a noun ("Tu CLABE").
    public let title: String
    /// One quiet line under the title, for example while CoDi® validates the CLABE.
    public let detail: String?
    public let done: Bool
    public var id: String { kind.rawValue }

    /// The primary button for this step, a verb, so it never repeats the row above it.
    public var actionTitle: String {
      switch kind {
      case .clabe: return "Agregar CLABE"
      case .rental: return "Nueva renta"
      }
    }
  }

  /// The secondary line of a charge row and whether it is the one place the app uses color.
  public struct RowDetail: Equatable, Sendable {
    public let text: String
    public let isLate: Bool
  }

  public internal(set) var page: ChargesPage?
  public internal(set) var leases: [LeaseItem]?
  public internal(set) var accounts: [BankAccount]?
  public private(set) var errorMessage: String?
  /// Charges on screen that turned paid with CoDi® while subscribed; Inicio plays the money haptic.
  public private(set) var paidTransition = LiveTransition()
  /// CLABEs that turned "Activa" while subscribed; Inicio plays the money haptic during setup.
  public private(set) var activationTransition = LiveTransition()

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public var content: Content {
    guard let leases, let accounts, page != nil else { return .loading }
    if leases.isEmpty {
      let clabeInProgress = accounts.contains { $0.status.isUsable }
      let clabeActive = accounts.contains { $0.status == .active }
      // During setup a rejected CLABE is explained here, next to "Agregar CLABE", not in an alert.
      let failed = accounts.first { !$0.status.isUsable }
      let clabeDetail = clabeInProgress ? (clabeActive ? nil : Messages.clabeValidation) : failed?.explanation
      return .setup([
        SetupStep(kind: .clabe, title: "Tu CLABE", detail: clabeDetail, done: clabeInProgress),
        SetupStep(kind: .rental, title: "Tu primera renta", detail: nil, done: false),
      ])
    }
    return .list
  }

  /// The step the setup card offers as its one primary action. A CLABE that is registered but
  /// still waiting for CoDi® to validate it counts as handled, so the button moves on to the rental;
  /// a rejected one does not.
  public var nextStep: SetupStep? {
    guard case .setup(let steps) = content else { return nil }
    return steps.first { !$0.done }
  }

  /// The month on screen as a ledger (the total, "Por cobrar", "Pagado"), shared with a Historial
  /// month; Cobros adds earlier months' unpaid charges, "Próximas" and the toolbar.
  public var ledger: MonthLedger? { page.map { MonthLedger(page: $0) } }

  /// This month's charges; the summary and its bar count only these.
  public var rows: [ChargeRow] { page?.rows ?? [] }

  /// Unpaid charges from earlier months, earliest due date first.
  public var overdueRows: [ChargeRow] { ledger?.overdueRows ?? [] }

  /// "Por cobrar": earlier months' unpaid charges, then this month's, earliest due date first, so late
  /// ones lead.
  public var dueRows: [ChargeRow] { ledger?.dueRows ?? [] }

  /// "Pagado": this month's paid charges, most recent payment first.
  public var paidRows: [ChargeRow] { ledger?.paidRows ?? [] }

  /// One segment per charge for the progress bar, paid ones first so it fills from the leading edge.
  public var segments: [Bool] { ledger?.segments ?? [] }

  /// "Historial" shows under the month once there is a charge in an earlier month.
  public var hasHistory: Bool { content == .list && page?.hasHistory == true }

  /// Active leases with no rent charge this month, for example ones that start next month. An extra
  /// due this month doesn't count: the rent is still to come.
  public var upcomingLeases: [LeaseItem] {
    let charged = Set(rows.filter { !$0.isExtra }.map(\.leaseId))
    return (leases ?? []).filter { $0.status == "active" && !charged.contains($0.id) }
  }

  /// Collects nothing now: no charge this month, none overdue and no active rental, for example
  /// once every rental ended. Inicio offers "Nueva renta" instead of "$0 cobrado de $0".
  public var hasNothingToCollect: Bool {
    content == .list && rows.isEmpty && overdueRows.isEmpty && upcomingLeases.isEmpty
  }

  public var monthName: String { ledger?.monthName ?? "" }

  public var totalCentavos: Int { ledger?.totalCentavos ?? 0 }
  public var paidCentavos: Int { ledger?.paidCentavos ?? 0 }

  /// The account Cobros has to warn about, since rent can't reach it: the first one an active rental
  /// pays into that can't be used. Failed accounts no rental uses don't matter. Never during setup,
  /// where the CLABE step explains it.
  public var accountProblem: BankAccount? {
    guard let accounts, content == .list else { return nil }
    return accounts.first { $0.activeLeaseCount > 0 && !$0.status.isUsable }
  }

  /// "CoDi® no aceptó la CLABE Cuenta de rentas •••• 5713." above "Agregar otra CLABE".
  public var accountProblemMessage: String? { accountProblem?.problemMessage }

  public func detail(for row: ChargeRow) -> RowDetail {
    Self.detail(for: row, today: page?.today ?? MXDate.provisionalToday(), period: page?.period)
  }

  nonisolated public static func detail(for row: ChargeRow, today: String) -> RowDetail {
    detail(for: row, today: today, period: nil)
  }

  /// A row from a month other than `period` names its month: "Depto 3 · octubre · 4 días tarde". An
  /// unpaid month of a rental that ended says so instead of its due date: "Depto 3 · octubre · renta
  /// terminada" (the tenant can still pay it, and it is never marked late). An extra leads with its
  /// name: "Agua · Depto 3 · vence el 20 nov".
  nonisolated public static func detail(for row: ChargeRow, today: String, period: String?) -> RowDetail {
    let unit = row.isExtra ? "\(row.title) · \(row.unitLabel)" : row.unitLabel
    let label = period.map { $0 == row.period ? unit : "\(unit) · \(MXDate.monthName(row.period))" } ?? unit
    if row.status == .paid {
      let when = row.paidDate.map { "pagó el \(MXDate.short($0))" } ?? "pagado"
      // Same wording as the badge, "Pagado · sin CoDi®".
      return RowDetail(text: "\(label) · \(when)\(row.paidVia == "declared" ? " · sin CoDi®" : "")", isLate: false)
    }
    if row.leaseEnded { return RowDetail(text: "\(label) · renta terminada", isLate: false) }
    let days = MXDate.days(from: row.dueDate, to: today)
    // An expired CoDi® request is still inside the grace period; only "late" is overdue.
    if row.status == .late {
      let late = days == 1 ? "1 día tarde" : "\(max(days, 1)) días tarde"
      return RowDetail(text: "\(label) · \(late)", isLate: true)
    }
    if days == 0 { return RowDetail(text: "\(label) · vence hoy", isLate: false) }
    let verb = days > 0 ? "venció" : "vence"
    return RowDetail(text: "\(label) · \(verb) el \(MXDate.short(row.dueDate))", isLate: false)
  }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    paidTransition.reset()
    activationTransition.reset()
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.fail($0) }
    queries.add(
      api.charges(token: token, period: nil),
      onValue: { [weak self] page in
        self?.page = page
        self?.paidTransition.observe(charges: page.rows + page.overdue)
      }, onError: fail)
    queries.add(api.leases(token: token), onValue: { [weak self] in self?.leases = $0 }, onError: fail)
    queries.add(
      api.bankAccounts(token: token),
      onValue: { [weak self] accounts in
        self?.accounts = accounts
        self?.activationTransition.observe(accounts: accounts)
      }, onError: fail)
  }

  public func stop() { queries.cancel() }

  private func fail(_ error: Error) {
    errorMessage = session.onError(error)
  }
}
