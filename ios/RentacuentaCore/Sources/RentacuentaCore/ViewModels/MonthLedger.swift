import Foundation

/// One month of a landlord's charges laid out as Cobros shows it: the collected total and its bar,
/// then the unpaid charges and the paid ones. Cobros is the current month with Cobros' own extras
/// (earlier months' unpaid charges first in "Por cobrar", "Próximas", the toolbar); a Historial month
/// is the same ledger for a month that may be over, without the earlier months.
public struct MonthLedger: Equatable, Sendable {
  public let today: String
  public let period: String
  /// The month's charges; the summary and its bar count only these.
  public let rows: [ChargeRow]
  /// Unpaid charges from earlier months, earliest due date first. Only Cobros has them.
  public let overdueRows: [ChargeRow]

  /// - Parameter includesOverdue: Cobros leads "Por cobrar" with earlier months' unpaid charges; a
  ///   Historial month shows only its own, so it adds up to its line in Historial.
  public init(page: ChargesPage, includesOverdue: Bool = true) {
    today = page.today
    period = page.period
    rows = page.rows
    overdueRows =
      includesOverdue ? page.overdue.filter { $0.status != .paid }.sorted { $0.dueDate < $1.dueDate } : []
  }

  /// The month is over: its unpaid charges are no longer "por cobrar" this month.
  public var isPast: Bool { period < MXDate.period(of: today) }

  /// The unpaid section's label: "Por cobrar" while the month runs, "Sin pagar" once it is over.
  public var dueTitle: String { isPast ? "Sin pagar" : "Por cobrar" }

  private var currentDueRows: [ChargeRow] { rows.filter { $0.status != .paid } }

  /// The unpaid section: earlier months' unpaid charges, then this month's, earliest due date first,
  /// so late ones lead.
  public var dueRows: [ChargeRow] { overdueRows + currentDueRows }

  /// "Pagado": the month's paid charges, most recent payment first.
  public var paidRows: [ChargeRow] {
    rows.filter { $0.status == .paid }.sorted { ($0.paidDate ?? "", $0.dueDate) > ($1.paidDate ?? "", $1.dueDate) }
  }

  /// One segment per charge for the bar, paid ones first so it fills from the leading edge.
  public var segments: [Bool] { paidRows.map { _ in true } + currentDueRows.map { _ in false } }

  public var totalCentavos: Int { rows.reduce(0) { $0 + $1.amountCentavos } }
  public var paidCentavos: Int { paidRows.reduce(0) { $0 + $1.amountCentavos } }

  /// "Noviembre", the eyebrow over Cobros' total.
  public var monthName: String { MXDate.monthName(period).capitalized(with: Money.locale) }

  /// "Octubre 2026", a Historial month's title.
  public var title: String { MonthLedger.title(of: period) }

  public static func title(of period: String) -> String { MXDate.monthTitle(period).capitalized(with: Money.locale) }

  public func detail(for row: ChargeRow) -> CobrosViewModel.RowDetail {
    CobrosViewModel.detail(for: row, today: today, period: period)
  }
}
