import RentacuentaCore
import SwiftUI

/// One month of charges as Cobros lays it out, inside a canvas list: the collected total with its
/// bar, the unpaid charges ("Por cobrar", or "Sin pagar" once the month is over) and "Pagado". Cobros
/// shows the current month with it (and adds "Próximas", "Historial" and the toolbar); a Historial
/// month shows its own.
struct MonthLedgerSections: View {
  let ledger: MonthLedger
  /// The total's section label: "Cobros" on Inicio when "Tu renta" is above it.
  var label: String?
  /// The eyebrow over the total names the month on Cobros; a Historial month's title already does.
  var showsMonth = true

  var body: some View {
    CanvasSection(label) {
      CollectedSummary(
        month: showsMonth ? ledger.monthName : nil, paidCentavos: ledger.paidCentavos,
        totalCentavos: ledger.totalCentavos, segments: ledger.segments
      )
      .canvasBlock()
    }
    if !ledger.dueRows.isEmpty {
      CanvasSection(ledger.dueTitle) {
        ForEach(ledger.dueRows) { row in ChargeLedgerRow(row: row, detail: ledger.detail(for: row)) }
      }
    }
    if !ledger.paidRows.isEmpty {
      CanvasSection("Pagado") {
        ForEach(ledger.paidRows) { row in ChargeLedgerRow(row: row, detail: ledger.detail(for: row)) }
      }
    }
  }
}

/// A landlord's charge in a month's ledger: the tenant, the detail line and the amount. It opens the
/// charge's detail (`ChargeRoute`).
struct ChargeLedgerRow: View {
  let row: ChargeRow
  let detail: CobrosViewModel.RowDetail

  var body: some View {
    NavigationLink(
      value: ChargeRoute(chargeId: row.id, title: row.title, subtitle: "\(row.tenantName) · \(row.unitLabel)")
    ) {
      LedgerRow(
        name: row.tenantName, detail: detail.text, amount: Money.short(centavos: row.amountCentavos),
        isLate: detail.isLate, isPaid: row.status == .paid)
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .accessibilityIdentifier("charge.row")
    .canvasRows()
  }
}
