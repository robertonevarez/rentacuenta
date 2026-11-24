import Foundation
import Observation

/// "Historial": what the landlord collected month by month, from Cobros. At the top, the current
/// year's total ("Cobrado en 2026", "de $X"); then one row per month with charges, newest first,
/// grouped by year only when the history spans more than one.
@MainActor
@Observable
public final class HistorialViewModel {
  /// One year's months. `label` is the year, or nil when there is only one year (the total above
  /// already names it).
  public struct YearSection: Equatable, Sendable, Identifiable {
    public let year: String
    public let label: String?
    public let months: [HistoryMonth]
    public var id: String { year }
  }

  public internal(set) var history: ChargeHistory?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  /// A first load that failed; the screen offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { history == nil ? errorMessage : nil }

  /// The current year, "2026": the top total is always this year's, even when the history spans more.
  public var year: String { String((history?.period ?? MXDate.period(of: MXDate.provisionalToday())).prefix(4)) }

  /// "Cobrado en 2026".
  public var yearTitle: String { "Cobrado en \(year)" }

  /// What came in this year and what was due in its months so far (rent and extras).
  public var yearTotal: HistoryYear {
    history?.years.first { $0.year == year } ?? HistoryYear(year: year, collectedCentavos: 0, dueCentavos: 0)
  }

  /// Every month with charges through the current one, newest first.
  public var months: [HistoryMonth] { (history?.months ?? []).sorted { $0.period > $1.period } }

  public var sections: [YearSection] { Self.sections(of: months) }

  /// Months grouped by year, newest first; labeled only when there is more than one year.
  public static func sections(of months: [HistoryMonth]) -> [YearSection] {
    var groups: [(year: String, months: [HistoryMonth])] = []
    for month in months.sorted(by: { $0.period > $1.period }) {
      if groups.last?.year == month.year {
        groups[groups.count - 1].months.append(month)
      } else {
        groups.append((month.year, [month]))
      }
    }
    let labeled = groups.count > 1
    return groups.map { YearSection(year: $0.year, label: labeled ? $0.year : nil, months: $0.months) }
  }

  /// "Octubre 2026".
  public static func title(of month: HistoryMonth) -> String { MonthLedger.title(of: month.period) }

  /// The line under a month: "3 de 3 pagadas", or "2 de 3 pagadas · 1 atrasada" in the late color.
  public static func detail(for month: HistoryMonth) -> CobrosViewModel.RowDetail {
    let paid = "\(month.paidCount) de \(month.chargeCount) \(month.chargeCount == 1 ? "pagada" : "pagadas")"
    guard month.lateCount > 0 else { return CobrosViewModel.RowDetail(text: paid, isLate: false) }
    let late = "\(month.lateCount) \(month.lateCount == 1 ? "atrasada" : "atrasadas")"
    return CobrosViewModel.RowDetail(text: "\(paid) · \(late)", isLate: true)
  }

  /// Every charge of the month is paid: the row dims its amount and adds the checkmark, like a paid
  /// charge in Cobros.
  public static func isSettled(_ month: HistoryMonth) -> Bool {
    month.chargeCount > 0 && month.paidCount == month.chargeCount
  }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    queries.add(
      session.api.chargeHistory(token: session.token), onValue: { [weak self] in self?.history = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }
}

/// One month of Historial: the same ledger as Cobros (the total and its bar, "Por cobrar" or "Sin
/// pagar", "Pagado"), for that month's charges only. Live, so a payment that lands moves its row.
@MainActor
@Observable
public final class HistorialMonthViewModel {
  public let period: String
  public internal(set) var page: ChargesPage?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, period: String) {
    self.session = session
    self.period = period
  }

  /// "Octubre 2026".
  public var title: String { MonthLedger.title(of: period) }

  public var ledger: MonthLedger? { page.map { MonthLedger(page: $0, includesOverdue: false) } }

  public var loadFailedMessage: String? { page == nil ? errorMessage : nil }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    queries.add(
      session.api.monthCharges(token: session.token, period: period), onValue: { [weak self] in self?.page = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }
}
