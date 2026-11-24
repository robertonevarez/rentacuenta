import RentacuentaCore
import SwiftUI

/// Cobros' "Historial" row leads here.
struct HistorialRoute: Hashable {}

/// A month in Historial, "2026-10".
struct HistorialMonthRoute: Hashable {
  let period: String
}

/// "Historial": the year's total, then one row per month with charges, newest first, grouped by
/// year only when the history spans more than one. Each month opens its ledger.
struct HistorialView: View {
  @State private var vm: HistorialViewModel

  init(session: SessionContext) {
    _vm = State(initialValue: HistorialViewModel(session: session))
  }

  var body: some View {
    Group {
      if vm.history != nil {
        list
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "historial.retry") { restart() }
      } else {
        LoadingState()
      }
    }
    .navigationTitle("Historial")
    .canvasBackground()
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var list: some View {
    List {
      Section {
        CollectedSummary(
          month: vm.yearTitle, paidCentavos: vm.yearTotal.collectedCentavos, totalCentavos: vm.yearTotal.dueCentavos,
          segments: nil, totalPrefix: "de", identifier: "historial.summary"
        )
        .canvasBlock()
      }
      ForEach(vm.sections) { section in
        CanvasSection(section.label) {
          ForEach(section.months) { month in monthRow(month) }
        }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    .refreshable { restart() }
  }

  private func monthRow(_ month: HistoryMonth) -> some View {
    let detail = HistorialViewModel.detail(for: month)
    return NavigationLink(value: HistorialMonthRoute(period: month.period)) {
      LedgerRow(
        name: HistorialViewModel.title(of: month), detail: detail.text,
        amount: Money.short(centavos: month.collectedCentavos), isLate: detail.isLate,
        isPaid: HistorialViewModel.isSettled(month), showsAvatar: false)
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .accessibilityIdentifier("historial.month")
    .canvasRows()
  }

  /// The data is live; pulling to refresh reopens the subscription in case it went stale.
  private func restart() {
    vm.stop()
    vm.start()
  }
}

/// One month of Historial, titled "Octubre 2026": Cobros' ledger for that month's charges. Each row
/// opens the charge's detail.
struct HistorialMonthView: View {
  @State private var vm: HistorialMonthViewModel

  init(session: SessionContext, route: HistorialMonthRoute) {
    _vm = State(initialValue: HistorialMonthViewModel(session: session, period: route.period))
  }

  var body: some View {
    Group {
      if let ledger = vm.ledger {
        List {
          MonthLedgerSections(ledger: ledger, showsMonth: false)
          if let message = vm.errorMessage {
            Section { ErrorText(message: message).canvasBlock() }
          }
        }
        .canvasList()
        .animation(.smooth, value: ledger.paidRows.map(\.id))
        .refreshable { restart() }
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "historial.month.retry") { restart() }
      } else {
        LoadingState()
      }
    }
    .navigationTitle(vm.title)
    .canvasBackground()
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private func restart() {
    vm.stop()
    vm.start()
  }
}
