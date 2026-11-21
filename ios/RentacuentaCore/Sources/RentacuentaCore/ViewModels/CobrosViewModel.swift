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
    /// One quiet line under the title, for example while CoDi validates the CLABE.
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
      let clabeDetail = clabeInProgress ? (clabeActive ? nil : Messages.clabeValidation) : failed?.status.explanation
      return .setup([
        SetupStep(kind: .clabe, title: "Tu CLABE", detail: clabeDetail, done: clabeInProgress),
        SetupStep(kind: .rental, title: "Tu primera renta", detail: nil, done: false),
      ])
    }
    return .list
  }

  /// The step the setup card offers as its one primary action. A CLABE that is registered but
  /// still waiting for CoDi to validate it counts as handled, so the button moves on to the rental;
  /// a rejected one does not.
  public var nextStep: SetupStep? {
    guard case .setup(let steps) = content else { return nil }
    return steps.first { !$0.done }
  }

  /// This month's charges; the summary and its bar count only these.
  public var rows: [ChargeRow] { page?.rows ?? [] }

  /// Unpaid charges from earlier months, earliest due date first.
  public var overdueRows: [ChargeRow] {
    (page?.overdue ?? []).filter { $0.status != .paid }.sorted { $0.dueDate < $1.dueDate }
  }

  private var currentDueRows: [ChargeRow] { rows.filter { $0.status != .paid } }

  /// "Por cobrar": earlier months' unpaid charges, then this month's, earliest due date first, so late
  /// ones lead.
  public var dueRows: [ChargeRow] { overdueRows + currentDueRows }

  /// "Pagado": this month's paid charges, most recent payment first.
  public var paidRows: [ChargeRow] {
    rows.filter { $0.status == .paid }.sorted { ($0.paidDate ?? "", $0.dueDate) > ($1.paidDate ?? "", $1.dueDate) }
  }

  /// One segment per charge for the progress bar, paid ones first so it fills from the leading edge.
  public var segments: [Bool] { paidRows.map { _ in true } + currentDueRows.map { _ in false } }

  /// Active leases with no charge this month, for example ones that start next month.
  public var upcomingLeases: [LeaseItem] {
    let charged = Set(rows.map(\.leaseId))
    return (leases ?? []).filter { $0.status == "active" && !charged.contains($0.id) }
  }

  /// Collects nothing now: no charge this month, none overdue and no active rental, for example
  /// once every rental ended. Inicio offers "Nueva renta" instead of "$0 cobrado de $0".
  public var hasNothingToCollect: Bool {
    content == .list && rows.isEmpty && overdueRows.isEmpty && upcomingLeases.isEmpty
  }

  public var monthName: String { page.map { MXDate.monthName($0.period).capitalized(with: Money.locale) } ?? "" }

  public var totalCentavos: Int { rows.reduce(0) { $0 + $1.amountCentavos } }
  public var paidCentavos: Int { paidRows.reduce(0) { $0 + $1.amountCentavos } }

  /// The account Cobros has to warn about, since rent can't reach it. With active leases, the first
  /// one whose account CoDi rejected; with none, a rejected account only when no account is usable.
  /// Never during setup, where the CLABE step explains it.
  public var accountProblem: BankAccount? {
    guard let accounts, let leases, content == .list else { return nil }
    let active = leases.filter { $0.status == "active" }
    if !active.isEmpty {
      for lease in active {
        let account = accounts.first { $0.id == lease.bankAccountId }
        if let account, !(lease.bankAccountStatus ?? account.status).isUsable { return account }
      }
      return nil
    }
    guard !accounts.contains(where: { $0.status.isUsable }) else { return nil }
    return accounts.first { !$0.status.isUsable }
  }

  /// "CoDi no aceptó la CLABE Cuenta de rentas •••• 5713." above "Agregar otra CLABE".
  public var accountProblemMessage: String? {
    accountProblem.map { "CoDi no aceptó la CLABE \($0.alias) \(CLABE.masked($0.clabe))." }
  }

  public func detail(for row: ChargeRow) -> RowDetail {
    Self.detail(for: row, today: page?.today ?? MXDate.provisionalToday(), period: page?.period)
  }

  public static func detail(for row: ChargeRow, today: String) -> RowDetail {
    detail(for: row, today: today, period: nil)
  }

  /// A row from a month other than `period` names its month: "Depto 3 · octubre · 4 días tarde".
  public static func detail(for row: ChargeRow, today: String, period: String?) -> RowDetail {
    let label = period.map { $0 == row.period ? row.unitLabel : "\(row.unitLabel) · \(MXDate.monthName(row.period))" }
      ?? row.unitLabel
    if row.status == .paid {
      let when = row.paidDate.map { "pagó el \(MXDate.short($0))" } ?? "pagado"
      // Same wording as the badge, "Pagado · sin CoDi".
      return RowDetail(text: "\(label) · \(when)\(row.paidVia == "declared" ? " · sin CoDi" : "")", isLate: false)
    }
    let days = MXDate.days(from: row.dueDate, to: today)
    // An expired CoDi request is still inside the grace period; only "late" is overdue.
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
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.fail($0) }
    queries.add(api.charges(token: token, period: nil), onValue: { [weak self] in self?.page = $0 }, onError: fail)
    queries.add(api.leases(token: token), onValue: { [weak self] in self?.leases = $0 }, onError: fail)
    queries.add(api.bankAccounts(token: token), onValue: { [weak self] in self?.accounts = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  private func fail(_ error: Error) {
    errorMessage = session.onError(error)
  }
}
