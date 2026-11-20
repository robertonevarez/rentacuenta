import QuickLook
import RentacuentaCore
import SwiftUI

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
        .navigationTitle("Rentas")
        .background(Palette.canvas)
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) { addMenu }
        }
        .navigationDestination(for: RentalRoute.self) { route in
          RentalDetailView(session: session, route: route)
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .rental(let unitId): NewRentalView(session: session, ownPhone: model.me?.user.phone, unitId: unitId)
          case .unit: AddUnitView(session: session)
          case .tenant: AddTenantView(session: session, ownPhone: model.me?.user.phone)
          case .paying: PayingHelpView(phone: model.me?.user.phone ?? "")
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
    } label: {
      Label("Agregar", image: IconName.plus.rawValue)
    }
    .accessibilityIdentifier("rentas.add")
  }

  @ViewBuilder private var content: some View {
    if !vm.isLoaded {
      LoadingState()
    } else if vm.isEmpty {
      EmptyState(
        title: "Todavía no tienes rentas",
        message: "Aquí verás las rentas que cobras y las que pagas.",
        identifier: "rentas.empty"
      ) {
        ChoiceButton(
          icon: .banknote, title: "Cobro una renta",
          detail: "Tu inquilino te paga con CoDi, directo a tu cuenta.", identifier: "rentas.empty.add"
        ) { sheet = .rental(unitId: nil) }
        ChoiceButton(
          icon: .house, title: "Pago una renta", detail: "Paga con CoDi y arma tu historial de buen inquilino.",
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
        Section {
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
        } header: {
          if vm.labelsSections { SectionLabel("Cobras") }
        }
      }
      if !vm.payingRentals.isEmpty {
        Section {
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
        } header: {
          if vm.labelsSections { SectionLabel("Pagas") }
        }
      }
      if !vm.freeUnits.isEmpty {
        Section {
          ForEach(vm.freeUnits) { unit in
            Button {
              sheet = .rental(unitId: unit.id)
            } label: {
              LedgerRow(name: unit.label, detail: "Sin inquilino", amount: "")
            }
            .accessibilityHint("Agrega una renta en esta propiedad")
            .canvasRows()
          }
        } header: {
          SectionLabel("Propiedades libres")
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
        }
      } else if let rental = vm.paidRental {
        detail {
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
      } else {
        LoadingState()
      }
    }
    .navigationTitle(titles.title)
    .navigationSubtitle(titles.subtitle)
    .background(Palette.canvas)
    .sheet(item: $paymentTarget) { target in
      PaymentSheet(
        session: session, role: vm.isPaying ? .pay : .collect, target: target, fakePey: model.me?.fakePey ?? false)
    }
    .quickLookPreview($receiptURL)
    .task { vm.start() }
    .onDisappear { vm.stop() }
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

  /// "Cobrar ahora" or "Pagar" for the earliest unpaid month, under its amount and status.
  @ViewBuilder private var dueSection: some View {
    if let charge = vm.dueCharge, let status = vm.dueStatus {
      Section {
        RentDueSummary(
          title: vm.isPaying ? "Por pagar" : "Por cobrar", amountCentavos: status.amountCentavos, status: status.text,
          detail: MXDate.monthTitle(charge.period).capitalized(with: Money.locale), isLate: status.isLate,
          identifier: "rental.due"
        )
        .canvasBlock()
        Button { request(charge) } label: {
          Text(vm.isPaying ? "Pagar" : "Cobrar ahora").foregroundStyle(Palette.onInk)
        }
        .primaryActionStyle()
        .accessibilityIdentifier(vm.isPaying ? "rental.pay" : "rental.collect")
        .canvasBlock()
      }
    }
  }

  /// A month in "Pagos": a paid one opens its receipt, an unpaid one the "Cobrar ahora" or "Pagar" sheet.
  @ViewBuilder private func paymentRow(_ charge: LeaseCharge) -> some View {
    let isPaid = charge.status == .paid
    let row = LedgerRow(
      name: MXDate.monthTitle(charge.period).capitalized(with: Money.locale),
      detail: vm.receiptLoadingId == charge.id ? "Preparando recibo…" : charge.badge.label,
      amount: Money.short(centavos: charge.amountCentavos), isLate: charge.badge == .late,
      isPaid: isPaid, showsAvatar: false
    )
    if isPaid {
      Button { showReceipt(charge) } label: { row }
        .accessibilityHint("Abre el recibo")
        .accessibilityIdentifier("rental.payment.paid")
        .canvasRows()
    } else if vm.canRequest(charge) {
      Button { request(charge) } label: { row }
        .accessibilityHint(vm.isPaying ? "Paga este mes" : "Cobra este mes")
        .accessibilityIdentifier("rental.payment.due")
        .canvasRows()
    } else {
      row.canvasRows()
    }
  }

  private func detail(@ViewBuilder terms: () -> some View) -> some View {
    List {
      dueSection
      Section {
        MonthStrip(months: vm.months, summary: vm.summary).canvasBlock()
      } header: {
        SectionLabel("Últimos 12 meses")
      }
      Section {
        terms()
      } header: {
        SectionLabel("Detalles")
      }
      if let charges = vm.charges, !charges.isEmpty {
        Section {
          ForEach(charges) { charge in paymentRow(charge) }
        } header: {
          SectionLabel("Pagos")
        } footer: {
          if charges.contains(where: { $0.status == .paid }) {
            HelpText("Toca un mes pagado para ver su recibo.")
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
