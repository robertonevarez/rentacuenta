import QuickLook
import RentacuentaCore
import SwiftUI

extension RentalTab: TextTab {
  var key: String { rawValue }
}

struct RentasView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: RentasViewModel
  @State private var sheet: Sheet?

  enum Sheet: Identifiable {
    case rental(unitId: String?)
    case unit, tenant, paying
    var id: String {
      switch self {
      case .rental(let unitId): return "rental-\(unitId ?? "")"
      case .unit: return "unit"
      case .tenant: return "tenant"
      case .paying: return "paying"
      }
    }
  }

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: RentasViewModel(session: session))
  }

  var body: some View {
    NavigationStack {
      content
        // The data is live; pulling to refresh reopens the subscriptions in case one went stale.
        .refreshable {
          vm.stop()
          vm.start()
        }
        .navigationTitle("Rentas")
        .canvasBackground()
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) { addMenu }
        }
        .navigationDestination(for: RentalRoute.self) { route in
          RentalDetailView(session: session, route: route)
        }
        .navigationDestination(for: ChargeRoute.self) { route in
          ChargeDetailView(session: session, route: route)
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .rental(let unitId): NewRentalView(session: session, ownPhone: model.me?.user.phone, unitId: unitId)
          case .unit: AddUnitView(session: session)
          case .tenant: AddTenantView(session: session, ownPhone: model.me?.user.phone)
          case .paying: InviteLandlordView(session: session, ownPhone: model.me?.user.phone)
          }
        }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var addMenu: some View {
    Menu {
      Button { sheet = .rental(unitId: nil) } label: { Label("Nueva renta", image: IconName.fileText.rawValue) }
        .accessibilityIdentifier("rentas.add.rental")
      Button { sheet = .unit } label: { Label("Agregar propiedad", image: IconName.house.rawValue) }
        .accessibilityIdentifier("rentas.add.unit")
      Button { sheet = .tenant } label: { Label("Agregar inquilino", image: IconName.userPlus.rawValue) }
        .accessibilityIdentifier("rentas.add.tenant")
      Button { sheet = .paying } label: { Label("Pago una renta", image: IconName.smartphone.rawValue) }
        .accessibilityIdentifier("rentas.add.pay")
    } label: {
      Label("Agregar", image: IconName.plus.rawValue)
    }
    .accessibilityIdentifier("rentas.add")
  }

  @ViewBuilder private var content: some View {
    if let message = vm.loadFailedMessage {
      LoadFailedState(message: message, identifier: "rentas.retry") {
        vm.stop()
        vm.start()
      }
    } else if !vm.isLoaded {
      LoadingState()
    } else if vm.isEmpty {
      EmptyState(
        title: "Todavía no tienes rentas",
        message: "Aquí verás las rentas que cobras y las que pagas.",
        identifier: "rentas.empty"
      ) {
        ChoiceButton(
          icon: .banknote, title: "Cobro una renta",
          detail: "Tu inquilino te paga con CoDi®, directo a tu cuenta.", identifier: "rentas.empty.add"
        ) { sheet = .rental(unitId: nil) }
        ChoiceButton(
          icon: .house, title: "Pago una renta", detail: "Paga con CoDi® y arma tu historial de buen inquilino.",
          identifier: "rentas.empty.pay"
        ) { sheet = .paying }
        if let message = vm.errorMessage {
          ErrorText(message: message).canvasBlock()
        }
      }
    } else {
      list
    }
  }

  private var list: some View {
    List {
      if !vm.rentals.isEmpty {
        CanvasSection(vm.labelsSections ? "Cobras" : nil) {
          ForEach(vm.rentals) { lease in
            NavigationLink(value: RentalRoute(leaseId: lease.id, title: lease.tenantName, subtitle: lease.unitLabel)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease, today: vm.today),
                amount: Money.short(centavos: lease.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .accessibilityIdentifier("rental.row")
            .canvasRows()
          }
        }
      }
      if !vm.payingRentals.isEmpty {
        CanvasSection(vm.labelsSections ? "Pagas" : nil) {
          ForEach(vm.payingRentals) { rental in
            NavigationLink(
              value: RentalRoute(
                leaseId: rental.leaseId, isPaying: true, title: rental.unitLabel, subtitle: rental.landlordName)
            ) {
              LedgerRow(
                name: rental.landlordName, detail: RentasViewModel.detail(for: rental, today: vm.today),
                amount: Money.short(centavos: rental.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .accessibilityIdentifier("rental.paying.row")
            .canvasRows()
          }
        }
      }
      if !vm.endedLeases.isEmpty || !vm.endedRentals.isEmpty {
        CanvasSection("Rentas que terminaron") {
          ForEach(vm.endedLeases) { lease in
            NavigationLink(value: RentalRoute(leaseId: lease.id, title: lease.tenantName, subtitle: lease.unitLabel)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease, today: vm.today),
                amount: Money.short(centavos: lease.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .accessibilityIdentifier("rental.endedCollected.row")
            .canvasRows()
          }
          ForEach(vm.endedRentals) { rental in
            NavigationLink(
              value: RentalRoute(
                leaseId: rental.leaseId, isPaying: true, title: rental.unitLabel, subtitle: rental.landlordName)
            ) {
              LedgerRow(
                name: rental.landlordName, detail: RentasViewModel.detail(for: rental, today: vm.today),
                amount: Money.short(centavos: rental.rentCentavos))
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .accessibilityIdentifier("rental.ended.row")
            .canvasRows()
          }
        }
      }
      if !vm.freeUnits.isEmpty {
        CanvasSection("Propiedades libres") {
          ForEach(vm.freeUnits) { unit in
            Button {
              sheet = .rental(unitId: unit.id)
            } label: {
              LedgerRow(name: unit.label, detail: "Sin inquilino", amount: "")
            }
            .accessibilityHint("Agrega una renta en esta propiedad")
            .canvasRows()
          }
        }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
  }
}

struct RentalDetailView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: RentalDetailViewModel
  @State private var paymentTarget: PaymentTarget?
  @State private var receiptURL: URL?
  @State private var editTenant: LeaseItem?
  @State private var editRental: LeaseItem?
  @State private var endRental: LeaseItem?
  @State private var newExtra: LeaseItem?
  @State private var confirmNewLink = false
  @State private var tab: RentalTab = .payments
  /// The list is on screen (not behind a pushed charge detail or on another tab).
  @State private var isVisible = false
  @Environment(\.dismiss) private var dismiss
  private let session: SessionContext
  private let route: RentalRoute

  init(session: SessionContext, route: RentalRoute) {
    self.session = session
    self.route = route
    _vm = State(
      initialValue: RentalDetailViewModel(session: session, leaseId: route.leaseId, isPaying: route.isPaying))
  }

  /// The loaded rental's names once they arrive, the row's until then, none once it is gone.
  private var titles: (title: String, subtitle: String) {
    if let lease = vm.lease { return (lease.tenantName, lease.unitLabel) }
    if let rental = vm.paidRental { return (rental.unitLabel, rental.landlordName) }
    if vm.isGone { return ("", "") }
    return (route.title, route.subtitle)
  }

  var body: some View {
    Group {
      if let lease = vm.lease {
        detail {
          LabeledContent("Renta", value: Money.short(centavos: lease.rentCentavos)).canvasRows()
          LabeledContent("Día de pago", value: "Día \(lease.dueDay)").canvasRows()
          if !lease.tenantPhone.isEmpty {
            LabeledContent("Celular", value: Phone.display(lease.tenantPhone)).canvasRows()
          }
          if !lease.bankAccountAlias.isEmpty {
            LabeledContent("Llega a", value: lease.bankAccountAlias).canvasRows()
          }
          LabeledContent("Desde", value: MXDate.short(lease.startDate)).canvasRows()
          if let endDate = lease.endDate {
            LabeledContent(lease.status == "active" ? "Termina" : "Terminó", value: MXDate.short(endDate))
              .accessibilityIdentifier("rental.endDate")
              .canvasRows()
          }
          if vm.canEditLease {
            Button("Editar renta") { editRental = lease }
              .buttonFont()
              .accessibilityIdentifier("rental.editLease")
              .canvasRows()
          }
          Button("Editar inquilino") { editTenant = lease }
            .buttonFont()
            .accessibilityIdentifier("rental.editTenant")
            .canvasRows()
        }
      } else if let rental = vm.paidRental {
        detail {
          if let ended = rental.endedText {
            Text(ended).foregroundStyle(Palette.inkSecondary).accessibilityIdentifier("rental.ended").canvasRows()
          }
          LabeledContent("Renta", value: Money.short(centavos: rental.rentCentavos)).canvasRows()
          LabeledContent("Día de pago", value: "Día \(rental.dueDay)").canvasRows()
          LabeledContent("Arrendador", value: rental.landlordName).canvasRows()
          LabeledContent("Desde", value: MXDate.short(rental.startDate)).canvasRows()
        }
      } else if vm.isGone {
        EmptyState(
          title: "Esta renta ya no está activa", message: "Ya no aparece en tus rentas.",
          identifier: "rental.gone"
        ) {
          ChoiceButton(
            icon: .building, title: "Ver mis rentas", detail: "Regresa a la lista de rentas.",
            identifier: "rental.gone.back"
          ) { dismiss() }
        }
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "rental.retry") {
          vm.stop()
          vm.start()
        }
      } else {
        LoadingState()
      }
    }
    .navigationTitle(titles.title)
    .navigationSubtitle(titles.subtitle)
    .canvasBackground()
    .sheet(item: $paymentTarget) { target in
      PaymentSheet(
        session: session, role: vm.isPaying ? .pay : .collect, target: target, fakePey: model.me?.fakePey ?? false)
    }
    .sheet(item: $editTenant) { lease in
      EditTenantView(session: session, lease: lease, ownPhone: model.me?.user.phone)
    }
    .sheet(item: $editRental) { lease in
      EditRentalView(session: session, lease: lease)
    }
    .sheet(item: $endRental) { lease in
      EndRentalView(session: session, lease: lease)
    }
    .sheet(item: $newExtra) { lease in
      NewExtraChargeView(session: session, lease: lease, today: vm.today)
    }
    .quickLookPreview($receiptURL)
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  /// A month or an extra turning paid plays only while "Pagos" is what you see, with no sheet over
  /// it (the Cobrar ahora and Pagar sheets play their own).
  private var playsPaid: Bool {
    isVisible && (vm.shows(.payments, on: tab) || vm.shows(.extras, on: tab)) && paymentTarget == nil
      && editTenant == nil && editRental == nil && endRental == nil && newExtra == nil && receiptURL == nil
  }

  private func request(_ charge: LeaseCharge) {
    paymentTarget = vm.paymentTarget(for: charge, ownPhone: model.me?.user.phone)
  }

  private func showReceipt(_ charge: LeaseCharge) {
    Task {
      guard let receipt = await vm.receipt(for: charge) else { return }
      receiptURL = try? ReceiptPDF.write(receipt)
    }
  }

  /// The earliest unpaid month's amount and status, leading "Pagos"; its "Cobrar ahora" or "Pagar" is
  /// pinned at the bottom of that tab (`detail`).
  @ViewBuilder private var dueSection: some View {
    if let charge = vm.dueCharge, let status = vm.dueStatus {
      Section {
        RentDueSummary(
          title: vm.isPaying ? "Por pagar" : "Por cobrar", amountCentavos: status.amountCentavos, status: status.text,
          detail: MXDate.monthTitle(charge.period).capitalized(with: Money.locale), isLate: status.isLate,
          identifier: "rental.due"
        )
        .canvasBlock()
      }
    }
  }

  /// A month in "Pagos": for the landlord every month opens the charge detail; for the tenant a
  /// paid one opens its receipt and an unpaid one the "Pagar" sheet.
  @ViewBuilder private func paymentRow(_ charge: LeaseCharge) -> some View {
    let isPaid = charge.status == .paid
    let row = LedgerRow(
      name: MXDate.monthTitle(charge.period).capitalized(with: Money.locale),
      detail: vm.receiptLoadingId == charge.id ? "Preparando recibo…" : RentalDetailViewModel.paymentDetail(for: charge),
      amount: Money.short(centavos: charge.amountCentavos), isLate: charge.badge == .late,
      isPaid: isPaid, showsAvatar: false
    )
    if !vm.isPaying {
      NavigationLink(
        value: ChargeRoute(
          chargeId: charge.id, title: MXDate.monthTitle(charge.period).capitalized(with: Money.locale),
          subtitle: "\(vm.lease?.tenantName ?? "") · \(vm.lease?.unitLabel ?? "")")
      ) { row }
      .navigationLinkIndicatorVisibility(.hidden)
      .accessibilityHint("Abre el detalle del mes")
      .accessibilityIdentifier("rental.payment.detail")
      .canvasRows()
    } else if RentalDetailViewModel.hasReceipt(charge) {
      Button { showReceipt(charge) } label: { row }
        .accessibilityHint("Abre el recibo")
        .accessibilityIdentifier("rental.payment.paid")
        .canvasRows()
    } else if !isPaid, vm.canRequest(charge) {
      Button { request(charge) } label: { row }
        .accessibilityHint("Paga este mes")
        .accessibilityIdentifier("rental.payment.due")
        .canvasRows()
    } else {
      row.canvasRows()
    }
  }

  /// "Otros cobros": one-off charges such as the deposit or a water bill, newest first. The landlord
  /// opens each one's detail and adds new ones; the tenant pays an unpaid one or opens a paid one's
  /// receipt from its row.
  @ViewBuilder private var extrasSection: some View {
    if vm.showsExtras {
      CanvasSection("Otros cobros") {
        ForEach(vm.extras) { charge in extraRow(charge) }
        if vm.canAddExtra, let lease = vm.lease {
          Button("Nuevo cobro") { newExtra = lease }
            .buttonFont()
            .accessibilityIdentifier("rental.extra.new")
            .canvasRows()
        }
      } footer: {
        if vm.isPaying {
          if vm.extras.contains(where: { $0.status != .paid && vm.canRequest($0) }) {
            HelpText("Toca un cobro para pagarlo con CoDi®.")
          }
        } else {
          HelpText("Depósito, agua, luz u otro pago aparte de la renta. No cuenta para el puntaje de tu inquilino.")
        }
      }
    }
  }

  @ViewBuilder private func extraRow(_ charge: LeaseCharge) -> some View {
    let isPaid = charge.status == .paid
    let row = LedgerRow(
      name: charge.title,
      detail: vm.receiptLoadingId == charge.id
        ? "Preparando recibo…" : RentalDetailViewModel.extraDetail(for: charge, today: vm.today),
      amount: Money.short(centavos: charge.amountCentavos), isLate: charge.badge == .late,
      isPaid: isPaid, showsAvatar: false
    )
    if !vm.isPaying {
      NavigationLink(
        value: ChargeRoute(
          chargeId: charge.id, title: charge.title,
          subtitle: "\(vm.lease?.tenantName ?? "") · \(vm.lease?.unitLabel ?? "")")
      ) { row }
      .navigationLinkIndicatorVisibility(.hidden)
      .accessibilityHint("Abre el detalle del cobro")
      .accessibilityIdentifier("rental.extra.detail")
      .canvasRows()
    } else if RentalDetailViewModel.hasReceipt(charge) {
      Button { showReceipt(charge) } label: { row }
        .accessibilityHint("Abre el recibo")
        .accessibilityIdentifier("rental.extra.paid")
        .canvasRows()
    } else if !isPaid, vm.canRequest(charge) {
      Button { request(charge) } label: { row }
        .accessibilityHint("Paga este cobro")
        .accessibilityIdentifier("rental.extra.due")
        .canvasRows()
    } else {
      row.canvasRows()
    }
  }

  /// The tenant page link: the tenant sees their rent and pays with CoDi® without the app.
  @ViewBuilder private var tenantLinkSection: some View {
    if !vm.isPaying, vm.tenantLinkLoaded {
      CanvasSection("Enlace para tu inquilino") {
        if let link = vm.tenantLink {
          LinkText(url: link.url).canvasRows()
          ShareLink(item: link.url) { Text("Compartir enlace") }
            .buttonFont()
            .accessibilityIdentifier("rental.link.share")
            .canvasRows()
          CopyLinkButton(url: link.url, identifier: "rental.link.copy").buttonFont().canvasRows()
        }
        // Only replacing a link needs a confirmation: the first one breaks nothing.
        Button(vm.tenantLink == nil ? "Generar enlace" : "Generar nuevo enlace") {
          if vm.tenantLink == nil {
            Task { _ = await vm.regenerateTenantLink() }
          } else {
            confirmNewLink = true
          }
        }
          .buttonFont()
          .disabled(vm.isRegeneratingLink)
          .accessibilityIdentifier("rental.link.regenerate")
          .canvasRows()
      } footer: {
        HelpText("Con este enlace tu inquilino ve su renta y paga con CoDi®, sin descargar la app.")
      }
    }
  }

  /// "Terminar renta", last on "Renta" and set apart from the edit buttons, since it can't be undone.
  @ViewBuilder private var endSection: some View {
    if let lease = vm.lease {
      Section {
        CanvasSectionBreak()
        Button("Terminar renta", role: .destructive) { endRental = lease }
          .destructiveButtonFont()
          .accessibilityIdentifier("rental.end")
          .canvasRows()
      }
    }
  }

  /// "Pagos" (what is due, the strip, "Otros cobros" and the months) and "Renta" (the terms, the
  /// tenant link and "Terminar renta") under text tabs; which part goes where is
  /// `RentalDetailViewModel.sections(on:)`.
  private func detail(@ViewBuilder terms: () -> some View) -> some View {
    List {
      if !vm.tabs.isEmpty {
        Section {
          TextTabs(selection: $tab, tabs: vm.tabs, identifier: "rental.tabs").canvasBlock()
        }
      }
      if vm.shows(.due, on: tab) { dueSection }
      if vm.shows(.months, on: tab) {
        CanvasSection("Últimos 12 meses") {
          MonthStrip(months: vm.months, summary: vm.summary).canvasBlock()
        }
      }
      if vm.shows(.extras, on: tab) { extrasSection }
      if vm.shows(.payments, on: tab) {
        CanvasSection("Por mes") {
          ForEach(vm.payments) { charge in paymentRow(charge) }
        } footer: {
          if vm.isPaying, vm.payments.contains(where: RentalDetailViewModel.hasReceipt) {
            HelpText("Toca un mes pagado con CoDi® para ver su recibo.")
          }
        }
      }
      // No "Detalles" label: the "Renta" tab above already names these rows.
      if vm.shows(.terms, on: tab) { Section { terms() } }
      if vm.shows(.tenantLink, on: tab) { tenantLinkSection }
      if vm.shows(.end, on: tab) { endSection }
      if vm.shows(.error, on: tab), let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    // Pushed inside a tab, so the tab bar stays under the button.
    .tabBottomAction {
      if vm.showsPrimary(on: tab), let charge = vm.dueCharge {
        Button { request(charge) } label: {
          Text(vm.isPaying ? "Pagar" : "Cobrar ahora").foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier(vm.isPaying ? "rental.pay" : "rental.collect")
      }
    }
    .refreshable {
      vm.stop()
      vm.start()
    }
    .haptic(.money, whenGrows: vm.paidTransition.count, isOn: playsPaid)
    .submitHaptics(vm.linkOutcomes)
    .onAppear { isVisible = true }
    .onDisappear { isVisible = false }
    .alert("¿Generar un nuevo enlace?", isPresented: $confirmNewLink) {
      Button("Generar nuevo enlace") {
        Task { _ = await vm.regenerateTenantLink() }
      }
      .accessibilityIdentifier("rental.link.regenerate.confirm")
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("El enlace anterior deja de funcionar.")
    }
  }
}
