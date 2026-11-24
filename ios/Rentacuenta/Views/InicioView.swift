import RentacuentaCore
import SwiftUI

extension InicioTab: TextTab {
  var key: String { rawValue }
}

/// The one home. "Tu renta" (rents you pay) sits above "Cobros" (rents you collect), each only when
/// it applies; someone with neither picks "Cobro una renta" or "Pago una renta". Once the landlord has
/// an earlier month, "Este mes" and "Historial" text tabs lead the list.
struct InicioView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: InicioViewModel
  @State private var sheet: Sheet?
  @State private var payTarget: PaymentTarget?
  @State private var openInvite: InviteRoute?
  /// Pushed routes, so accepting an invite can open the new rental.
  @State private var path = NavigationPath()
  @State private var avisos: AvisosPromptModel
  /// Not persisted: every launch opens on "Este mes"; kept while moving in and out of pushed screens.
  @State private var tab: InicioTab = .month
  @State private var historial: HistorialViewModel
  /// The home list is on screen (not behind a pushed screen or on another tab).
  @State private var isVisible = false

  enum Sheet: String, Identifiable {
    case clabe, rental, paying
    var id: String { rawValue }
  }

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: InicioViewModel(session: session))
    _historial = State(initialValue: HistorialViewModel(session: session))
    _avisos = State(
      initialValue: AvisosPromptModel(flag: AvisosPromptFlag(), suppressed: false) {
        await PushCenter.shared.authorizationStatus()
      })
  }

  private var cobros: CobrosViewModel { vm.cobros }

  var body: some View {
    NavigationStack(path: $path) {
      content
        .navigationTitle("Inicio")
        .canvasBackground()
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
        .navigationDestination(for: ChargeRoute.self) { route in
          ChargeDetailView(session: session, route: route)
        }
        .navigationDestination(for: HistorialMonthRoute.self) { route in
          HistorialMonthView(session: session, route: route)
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .clabe: AddClabeView(session: session, holderName: model.me?.user.name ?? "")
          case .rental: NewRentalView(session: session, ownPhone: model.me?.user.phone)
          case .paying: InviteLandlordView(session: session, ownPhone: model.me?.user.phone)
          }
        }
    }
    .sheet(isPresented: $avisos.isPresented) {
      AvisosSheet(message: Avisos.message(isLandlord: model.me?.isLandlord ?? false, isTenant: model.me?.isTenant ?? false))
    }
    .task { vm.start() }
    // Historial starts once its tab shows, before it is chosen, so switching never waits on a load.
    .task(id: vm.tabs.isEmpty) { if !vm.tabs.isEmpty { historial.start() } }
    .task { await promptForAvisos() }
    .onChange(of: model.pendingPushRoute, initial: true) { _, route in
      if let route { open(route) }
    }
    .onDisappear {
      vm.stop()
      historial.stop()
    }
  }

  /// "Activa los avisos", a moment after Inicio settles, unless something else is already open.
  private func promptForAvisos() async {
    guard !AppEnvironment.suppressesAvisosPrompt(model), await avisos.isDueAfterDelay() else { return }
    guard sheet == nil, payTarget == nil, openInvite == nil else { return }
    avisos.present()
  }

  /// A tapped notification: a landlord's charge opens its detail; anything else lands on Inicio.
  private func open(_ route: PushRoute) {
    model.pendingPushRoute = nil
    sheet = nil
    payTarget = nil
    openInvite = nil
    var routes = NavigationPath()
    if let chargeId = route.landlordChargeId { routes.append(ChargeRoute(chargeId: chargeId)) }
    path = routes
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
    LoadFailedState(message: message, identifier: "inicio.retry") { restartSubscriptions() }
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
      if !vm.tabs.isEmpty {
        Section {
          TextTabs(selection: $tab, tabs: vm.tabs, identifier: "inicio.tabs").canvasBlock()
        }
      }
      if vm.shows(.accountAlert, on: tab), let problem = cobros.accountProblemMessage { accountAlert(problem) }
      if vm.shows(.invites, on: tab) { invitesSection }
      if vm.shows(.sentInvites, on: tab) { sentInvitesSection }
      if vm.shows(.paying, on: tab) { payingSection }
      if vm.shows(.extras, on: tab) { extrasSection }
      if vm.shows(.cobros, on: tab) {
        switch cobros.content {
        case .setup(let steps): setup(steps)
        case .list: ledger
        case .loading: EmptyView()
        }
      }
      if vm.shows(.history, on: tab) {
        HistorialSections(vm: historial) { restartHistorial() }
      }
      if vm.shows(.error, on: tab) { errorSection }
    }
    .canvasList()
    .sheet(item: $payTarget) { target in
      PaymentSheet(session: session, role: .pay, target: target, fakePey: model.me?.fakePey ?? false)
    }
    .sheet(item: $openInvite) { invite in
      NavigationStack {
        ReceivedInviteView(session: session, inviteId: invite.id) { route in
          openInvite = nil
          path.append(route)
        }
        .toolbar { CloseButton { openInvite = nil } }
      }
      .tint(Palette.ink)
    }
    .tabBottomAction {
      switch vm.showsPrimary(on: tab) ? primary : nil {
      case .setup(let next):
        Button { sheet = sheetFor(next.kind) } label: {
          Text(next.actionTitle).foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("setup.next")
      case .newRental:
        Button { sheet = .rental } label: {
          Text("Nueva renta").foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("cobros.none.add")
      case .pay(let target):
        Button { payTarget = target } label: {
          Text("Pagar").foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("inicio.pay.now")
      case nil:
        EmptyView()
      }
    }
    .animation(.smooth, value: cobros.paidRows.map(\.id))
    .animation(.smooth, value: vm.payingRentals.map { $0.dueCharge?.id })
    .haptic(.money, whenGrows: cobros.paidTransition.count, isOn: playsLive && cobros.content == .list)
    .haptic(.money, whenGrows: cobros.activationTransition.count, isOn: playsLive && isSettingUp)
    .onAppear { isVisible = true }
    .onDisappear { isVisible = false }
    .refreshable { restartSubscriptions() }
  }

  /// A charge turning paid or a CLABE turning "Activa" plays only while Cobros is what you see: the
  /// list on screen, on "Este mes", with no sheet over it (the Pagar sheet plays its own).
  private var playsLive: Bool {
    isVisible && vm.shows(.cobros, on: tab) && sheet == nil && payTarget == nil && openInvite == nil
      && !avisos.isPresented
  }

  private var isSettingUp: Bool {
    if case .setup = cobros.content { return true }
    return false
  }

  /// The home's one primary button, pinned above the tab bar on "Este mes".
  private enum Primary {
    case setup(CobrosViewModel.SetupStep)
    case newRental
    case pay(PaymentTarget)
  }

  /// Cobros setup's next step leads, then "Nueva renta" once there is nothing to collect, then
  /// "Pagar" when exactly one rent is due. With several rents due no "Pagar" is pinned: a pinned
  /// button couldn't say which rent it pays, so each keeps its own under its amount.
  private var primary: Primary? {
    if vm.collects {
      if let next = cobros.nextStep { return .setup(next) }
      if cobros.hasNothingToCollect { return .newRental }
    }
    let due = vm.payingRentals.compactMap(payTarget(for:))
    if due.count == 1 { return .pay(due[0]) }
    return nil
  }

  private func payTarget(for rental: TenantRental) -> PaymentTarget? {
    rental.dueCharge.map {
      PaymentTarget(
        charge: $0, name: rental.landlordName, phone: model.me?.user.phone ?? "", unitLabel: rental.unitLabel)
    }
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
        if let target = payTarget(for: rental), !pinsPay {
          Button { payTarget = target } label: { Text("Pagar") }
            .secondaryActionStyle()
            .accessibilityIdentifier("inicio.pay.now")
            .canvasBlock()
        }
      }
    }
  }

  /// Unpaid extras of the rentals you pay (deposit, water...), each paid from its own row so the
  /// pinned "Pagar" keeps meaning the rent.
  private var extrasSection: some View {
    CanvasSection("Otros cobros") {
      ForEach(vm.dueExtras) { extra in
        let status = vm.detail(for: extra)
        Button {
          payTarget = PaymentTarget(
            charge: extra.charge, name: extra.rental.landlordName, phone: model.me?.user.phone ?? "",
            unitLabel: extra.rental.unitLabel)
        } label: {
          LedgerRow(
            name: extra.charge.title, detail: status.text, amount: Money.short(centavos: extra.charge.amountCentavos),
            isLate: status.isLate, showsAvatar: false)
        }
        .accessibilityHint("Paga este cobro")
        .accessibilityIdentifier("inicio.extra.due")
        .canvasRows()
      }
    } footer: {
      HelpText("Toca un cobro para pagarlo con CoDi.")
    }
  }

  /// Whether "Pagar" is the pinned primary; otherwise each unpaid rent keeps a secondary "Pagar"
  /// under its amount.
  private var pinsPay: Bool {
    if case .pay = primary { return true }
    return false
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
    }
  }

  /// Every rental ended: no "$0 cobrado de $0", and the next step is a new rental (the pinned
  /// "Nueva renta").
  private var nothingToCollect: some View {
    Group {
      CanvasSection(vm.pays ? "Cobros" : nil) {
        LeadingHeader(
          title: "No tienes rentas activas",
          message: "Cuando agregues una renta, aquí verás lo que cobras cada mes.")
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("cobros.none")
          .canvasBlock()
      }
    }
  }

  private var ledger: some View {
    Group {
      if cobros.hasNothingToCollect {
        nothingToCollect
      } else {
        summary
      }
    }
  }

  /// Cobros is the current month's ledger (shared with a Historial month), plus what only the
  /// current month has: earlier months' unpaid charges first in "Por cobrar" (in the ledger) and
  /// "Próximas". Earlier months live in the "Historial" tab.
  private var summary: some View {
    Group {
      if let ledger = cobros.ledger {
        MonthLedgerSections(ledger: ledger, label: vm.pays ? "Cobros" : nil)
      }
      if !cobros.upcomingLeases.isEmpty {
        CanvasSection("Próximas") {
          ForEach(cobros.upcomingLeases) { lease in
            NavigationLink(value: RentalRoute(leaseId: lease.id, title: lease.tenantName, subtitle: lease.unitLabel)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease, today: vm.today),
                amount: Money.short(centavos: lease.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .canvasRows()
          }
        }
      }
    }
  }

  /// Pending invites to collect a tenant's rent; answering one creates the rental.
  private var invitesSection: some View {
    CanvasSection("Te invitan a cobrar") {
      ForEach(vm.pendingInvites) { invite in
        Button { openInvite = InviteRoute(id: invite.id) } label: {
          LedgerRow(
            name: invite.fromName, detail: "Quiere pagarte la renta de \(invite.unitLabel) con CoDi",
            amount: Money.short(centavos: invite.rentCentavos))
        }
        .accessibilityHint("Abre la invitación")
        .accessibilityIdentifier("inicio.invite")
        .canvasRows()
      }
    }
  }

  /// Invites this person sent that the landlord hasn't answered; they open the sent invites, where
  /// each can be shared again or cancelled.
  private var sentInvitesSection: some View {
    Section {
      ForEach(vm.pendingSentInvites) { invite in
        NavigationLink {
          SentInvitesView(session: session)
        } label: {
          LedgerRow(
            name: "Invitación enviada a \(invite.title)", detail: "\(invite.unitLabel) · \(invite.status.label)",
            amount: Money.short(centavos: invite.rentCentavos), showsAvatar: false)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .accessibilityIdentifier("inicio.sentInvite")
        .canvasRows()
      }
    }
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
    if !vm.tabs.isEmpty { restartHistorial() }
  }

  private func restartHistorial() {
    historial.stop()
    historial.start()
  }

  private func sheetFor(_ kind: CobrosViewModel.SetupStep.Kind) -> Sheet {
    switch kind {
    case .clabe: return .clabe
    case .rental: return .rental
    }
  }
}


