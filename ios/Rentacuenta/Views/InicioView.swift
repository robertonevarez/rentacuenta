import RentacuentaCore
import SwiftUI

/// The one home. "Tu renta" (rents you pay) sits above "Cobros" (rents you collect), each only when
/// it applies; someone with neither picks "Cobro una renta" or "Pago una renta".
struct InicioView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: InicioViewModel
  @State private var sheet: Sheet?
  @State private var payTarget: PaymentTarget?

  enum Sheet: String, Identifiable {
    case clabe, rental, paying
    var id: String { rawValue }
  }

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: InicioViewModel(session: session))
  }

  private var cobros: CobrosViewModel { vm.cobros }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("Inicio")
        .background(Palette.canvas)
        .toolbar {
          // While setting up, the steps on screen are the way to add things.
          if vm.content == .home && vm.collects && cobros.content == .list {
            ToolbarItem(placement: .topBarTrailing) {
              Button { sheet = .rental } label: { Label("Nueva renta", image: IconName.plus.rawValue) }
                .accessibilityIdentifier("toolbar.add")
            }
          }
        }
        .navigationDestination(for: RentalRoute.self) { route in
          RentalDetailView(session: session, route: route)
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .clabe: AddClabeView(session: session, holderName: model.me?.user.name ?? "")
          case .rental: NewRentalView(session: session, ownPhone: model.me?.user.phone)
          case .paying: PayingHelpView(phone: model.me?.user.phone ?? "")
          }
        }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  @ViewBuilder private var content: some View {
    switch vm.content {
    case .loading:
      // A query that fails before its first value would otherwise leave Inicio loading for good.
      if let message = vm.errorMessage ?? cobros.errorMessage {
        loadFailed(message)
      } else {
        LoadingState()
      }
    case .choices:
      choices
    case .home:
      home
    }
  }

  private func loadFailed(_ message: String) -> some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: Spacing.stackRegular) {
          ErrorText(message: message)
          Button("Reintentar") { restartSubscriptions() }
            .buttonFont()
            .accessibilityIdentifier("inicio.retry")
        }
        .canvasBlock()
      }
    }
    .canvasList()
  }

  private var choices: some View {
    EmptyState(
      title: "¿Cobras o pagas una renta?", message: "Con la misma cuenta puedes hacer las dos cosas.",
      identifier: "inicio.choices"
    ) {
      ChoiceButton(
        icon: .banknote, title: "Cobro una renta", detail: "Tu inquilino te paga con CoDi, directo a tu cuenta.",
        identifier: "inicio.collect"
      ) { sheet = .rental }
      ChoiceButton(
        icon: .house, title: "Pago una renta", detail: "Paga con CoDi y arma tu historial de buen inquilino.",
        identifier: "inicio.pay"
      ) { sheet = .paying }
      if let message = vm.errorMessage ?? cobros.errorMessage {
        ErrorText(message: message).canvasBlock()
      }
    }
  }

  private var home: some View {
    List {
      if vm.collects, let problem = cobros.accountProblemMessage { accountAlert(problem) }
      if vm.pays { payingSection }
      if vm.collects {
        switch cobros.content {
        case .setup(let steps): setup(steps)
        case .list: ledger
        case .loading: EmptyView()
        }
      }
      errorSection
    }
    .canvasList()
    .sheet(item: $payTarget) { target in
      PaymentSheet(session: session, role: .pay, target: target, fakePey: model.me?.fakePey ?? false)
    }
    .animation(.smooth, value: cobros.paidRows.map(\.id))
    .animation(.smooth, value: vm.payingRentals.map { $0.dueCharge?.id })
    .sensoryFeedback(trigger: cobros.paidRows.count) { old, new in new > old ? .success : nil }
    .refreshable { restartSubscriptions() }
  }

  // MARK: Tu renta

  @ViewBuilder private var payingSection: some View {
    let single = vm.payingRentals.count == 1
    Section {
      ForEach(vm.payingRentals) { rental in
        let status = vm.status(of: rental)
        NavigationLink(
          value: RentalRoute(
            leaseId: rental.leaseId, isPaying: true, title: rental.unitLabel, subtitle: rental.landlordName)
        ) {
          RentDueSummary(
            title: single ? "Tu renta" : rental.unitLabel,
            amountCentavos: status.amountCentavos, status: status.text,
            detail: single ? "\(rental.unitLabel) · \(rental.landlordName)" : rental.landlordName,
            isLate: status.isLate, isPaid: status.isPaid)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .canvasBlock()
        if let due = rental.dueCharge {
          payButton(
            PaymentTarget(
              charge: due, name: rental.landlordName, phone: model.me?.user.phone ?? "", unitLabel: rental.unitLabel))
        }
      }
    }
  }

  /// "Pagar" under an unpaid "Tu renta". Cobros setup keeps the one prominent button when both show.
  @ViewBuilder private func payButton(_ target: PaymentTarget) -> some View {
    let label = Text("Pagar")
    Group {
      if vm.collects && cobros.nextStep != nil {
        Button { payTarget = target } label: { label }.secondaryActionStyle()
      } else {
        Button { payTarget = target } label: { label.foregroundStyle(Palette.onInk) }.primaryActionStyle()
      }
    }
    .accessibilityIdentifier("inicio.pay.now")
    .canvasBlock()
  }

  // MARK: Cobros

  private func setup(_ steps: [CobrosViewModel.SetupStep]) -> some View {
    Group {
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
      if let next = cobros.nextStep {
        Section {
          Button {
            sheet = sheetFor(next.kind)
          } label: {
            Text(next.actionTitle).foregroundStyle(Palette.onInk)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("setup.next")
          .canvasBlock()
        }
      }
    }
  }

  private var ledger: some View {
    Group {
      Section {
        CollectedSummary(
          month: cobros.monthName, paidCentavos: cobros.paidCentavos, totalCentavos: cobros.totalCentavos,
          segments: cobros.segments
        )
        .canvasBlock()
      } header: {
        if vm.pays { SectionLabel("Cobros") }
      }
      if !cobros.dueRows.isEmpty {
        Section {
          ForEach(cobros.dueRows) { row in chargeRow(row) }
        } header: {
          SectionLabel("Por cobrar")
        }
      }
      if !cobros.paidRows.isEmpty {
        Section {
          ForEach(cobros.paidRows) { row in chargeRow(row) }
        } header: {
          SectionLabel("Pagado")
        }
      }
      if !cobros.upcomingLeases.isEmpty {
        Section {
          ForEach(cobros.upcomingLeases) { lease in
            NavigationLink(value: RentalRoute(leaseId: lease.id, title: lease.tenantName, subtitle: lease.unitLabel)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease, today: vm.today),
                amount: Money.short(centavos: lease.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .canvasRows()
          }
        } header: {
          SectionLabel("Próximas")
        }
      }
    }
  }

  private func chargeRow(_ row: ChargeRow) -> some View {
    let detail = cobros.detail(for: row)
    return NavigationLink(value: RentalRoute(leaseId: row.leaseId, title: row.tenantName, subtitle: row.unitLabel)) {
      LedgerRow(
        name: row.tenantName, detail: detail.text, amount: Money.short(centavos: row.amountCentavos),
        isLate: detail.isLate, isPaid: row.status == .paid)
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .accessibilityIdentifier("charge.row")
    .canvasRows()
  }

  /// Shown only when CoDi rejected the CLABE an active rental pays into (`CobrosViewModel.accountProblem`).
  private func accountAlert(_ message: String) -> some View {
    Section {
      VStack(alignment: .leading, spacing: Spacing.stackRegular) {
        ErrorText(message: message)
        Button("Agregar otra CLABE") { sheet = .clabe }
          .buttonFont()
          .accessibilityIdentifier("account.retry")
      }
      .accessibilityIdentifier("account.alert")
      .canvasBlock()
    }
  }

  @ViewBuilder private var errorSection: some View {
    if let message = vm.errorMessage ?? cobros.errorMessage {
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

/// "Pago una renta" for someone no landlord has added yet: the landlord adds the rental with this
/// person's celular, and it appears in Inicio on its own.
struct PayingHelpView: View {
  let phone: String
  @Environment(\.dismiss) private var dismiss

  private var invite: String {
    "Hola, quiero pagarte la renta con CoDi en rentacuenta. Agrégame con mi celular \(Phone.display(phone)): https://rentacuenta.com"
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          LeadingHeader(
            title: "Tu arrendador te agrega",
            message: "Pídele que agregue tu renta en rentacuenta con tu celular. En cuanto lo haga, la verás en Inicio.")
            .canvasBlock()
        }
        if !phone.isEmpty {
          Section {
            LabeledContent("Tu celular", value: Phone.display(phone)).canvasRows()
          }
        }
      }
      .canvasList()
      .bottomAction {
        ShareLink(item: invite) {
          Text("Invitar a mi arrendador").foregroundStyle(Palette.onInk)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("paying.invite")
      }
      .toolbar { CloseButton(identifier: "paying.close") { dismiss() } }
    }
    .tint(Palette.ink)
    .accessibilityIdentifier("paying.help")
  }
}
