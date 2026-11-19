import RentacuentaCore
import SwiftUI

struct CobrosView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: CobrosViewModel
  @State private var sheet: Sheet?

  enum Sheet: String, Identifiable {
    case clabe, rental
    var id: String { rawValue }
  }

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: CobrosViewModel(session: session))
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("Cobros")
        .background(Palette.canvas)
        .toolbar {
          // While setting up, the steps on screen are the way to add things.
          if vm.content == .list {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Nueva renta", systemImage: "plus") { sheet = .rental }
                .accessibilityIdentifier("toolbar.add")
            }
          }
        }
        .navigationDestination(for: RentalRoute.self) { route in
          RentalDetailView(session: session, leaseId: route.leaseId)
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .clabe: AddClabeView(session: session, holderName: model.me?.user.name ?? "")
          case .rental: NewRentalView(session: session)
          }
        }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  @ViewBuilder private var content: some View {
    switch vm.content {
    case .loading:
      ProgressView("Cargando…")
        .foregroundStyle(Palette.inkSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .setup(let steps):
      setup(steps)
    case .list:
      ledger
    }
  }

  private func setup(_ steps: [CobrosViewModel.SetupStep]) -> some View {
    List {
      Section {
        LeadingHeader(
          title: "Empieza a cobrar",
          message: "Dos pasos y tus inquilinos te pagan con CoDi, directo a tu cuenta.")
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("cobros.empty")
          .canvasBlock()
      }
      Section {
        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
          Button {
            sheet = sheetFor(step.kind)
          } label: {
            SetupStepRow(number: index + 1, title: step.title, detail: step.detail, done: step.done)
          }
          .accessibilityIdentifier("setup.\(step.kind.rawValue)")
          .canvasRows()
        }
      }
      if let next = vm.nextStep {
        Section {
          Button {
            sheet = sheetFor(next.kind)
          } label: {
            Text(next.title).foregroundStyle(Palette.onInk)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("setup.next")
          .canvasBlock()
        }
      }
      if let problem = vm.accountProblem { accountAlert(problem) }
      errorSection
    }
    .canvasList()
    .refreshable { restartSubscriptions() }
  }

  private var ledger: some View {
    List {
      if let problem = vm.accountProblem { accountAlert(problem) }
      Section {
        CollectedSummary(
          month: vm.monthName, paidCentavos: vm.paidCentavos, totalCentavos: vm.totalCentavos,
          segments: vm.segments
        )
        .canvasBlock()
      }
      if !vm.dueRows.isEmpty {
        Section {
          ForEach(vm.dueRows) { row in chargeRow(row) }
        } header: {
          SectionLabel("Por cobrar")
        }
      }
      if !vm.paidRows.isEmpty {
        Section {
          ForEach(vm.paidRows) { row in chargeRow(row) }
        } header: {
          SectionLabel("Pagado")
        }
      }
      if !vm.upcomingLeases.isEmpty {
        Section {
          ForEach(vm.upcomingLeases) { lease in
            NavigationLink(value: RentalRoute(leaseId: lease.id)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease),
                amount: Money.short(centavos: lease.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .canvasRows()
          }
        } header: {
          SectionLabel("Próximas")
        }
      }
      errorSection
    }
    .canvasList()
    .animation(.smooth, value: vm.paidRows.map(\.id))
    .sensoryFeedback(trigger: vm.paidRows.count) { old, new in new > old ? .success : nil }
    .refreshable { restartSubscriptions() }
  }

  private func chargeRow(_ row: ChargeRow) -> some View {
    let detail = vm.detail(for: row)
    return NavigationLink(value: RentalRoute(leaseId: row.leaseId)) {
      LedgerRow(
        name: row.tenantName, detail: detail.text, amount: Money.short(centavos: row.amountCentavos),
        isLate: detail.isLate, isPaid: row.status == .paid)
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .accessibilityIdentifier("charge.row")
    .canvasRows()
  }

  /// Shown only when the newest CLABE failed to register: charges can't reach the landlord.
  private func accountAlert(_ account: BankAccount) -> some View {
    Section {
      VStack(alignment: .leading, spacing: Spacing.stackRegular) {
        ErrorText(message: account.errorMessage ?? account.status.explanation)
        Button("Registrar otra CLABE") { sheet = .clabe }
          .buttonFont()
          .accessibilityIdentifier("account.retry")
      }
      .accessibilityIdentifier("account.alert")
      .canvasBlock()
    }
  }

  @ViewBuilder private var errorSection: some View {
    if let message = vm.errorMessage {
      Section { ErrorText(message: message).canvasBlock() }
    }
  }

  /// The data is live; pulling to refresh reopens the subscriptions in case one went stale.
  private func restartSubscriptions() {
    vm.stop()
    vm.start()
  }

  private func sheetFor(_ kind: CobrosViewModel.SetupStep.Kind) -> Sheet {
    switch kind {
    case .clabe: return .clabe
    case .rental: return .rental
    }
  }
}
