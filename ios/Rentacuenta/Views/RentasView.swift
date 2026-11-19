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
          case .rental(let unitId): NewRentalView(session: session, unitId: unitId)
          case .unit: AddUnitView(session: session)
          case .tenant: AddTenantView(session: session)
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
      ProgressView("Cargando…")
        .foregroundStyle(Palette.inkSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if vm.isEmpty {
      EmptyState(
        title: "Todavía no tienes rentas",
        message: "Aquí verás las rentas que cobras y las que pagas.",
        identifier: "rentas.empty"
      ) {
        ChoiceButton(
          icon: .banknote, title: "Cobro una renta",
          detail: "Agrega la propiedad, a tu inquilino y la renta en un solo paso.", identifier: "rentas.empty.add"
        ) { sheet = .rental(unitId: nil) }
        ChoiceButton(
          icon: .house, title: "Pago una renta", detail: "Tu arrendador te agrega con tu celular.",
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
            NavigationLink(value: RentalRoute(leaseId: lease.id)) {
              LedgerRow(
                name: lease.tenantName, detail: RentasViewModel.detail(for: lease),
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
            NavigationLink(value: RentalRoute(leaseId: rental.leaseId, isPaying: true)) {
              LedgerRow(
                name: rental.landlordName, detail: RentasViewModel.detail(for: rental),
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
  @State private var vm: RentalDetailViewModel
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, route: RentalRoute) {
    _vm = State(
      initialValue: RentalDetailViewModel(session: session, leaseId: route.leaseId, isPaying: route.isPaying))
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
        .navigationTitle(lease.tenantName)
        .navigationSubtitle(lease.unitLabel)
      } else if let rental = vm.paidRental {
        detail {
          LabeledContent("Renta", value: Money.short(centavos: rental.rentCentavos)).canvasRows()
          LabeledContent("Día de pago", value: "Día \(rental.dueDay)").canvasRows()
          LabeledContent("Arrendador", value: rental.landlordName).canvasRows()
          LabeledContent("Desde", value: MXDate.short(rental.startDate)).canvasRows()
        }
        .navigationTitle(rental.unitLabel)
        .navigationSubtitle(rental.landlordName)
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
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .navigationBarTitleDisplayMode(.large)
    .background(Palette.canvas)
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private func detail(@ViewBuilder terms: () -> some View) -> some View {
    List {
      Section {
        MonthStrip(months: vm.months, summary: vm.summary).canvasBlock()
      } header: {
        SectionLabel("Últimos 12 meses")
      }
      Section {
        terms()
      } header: {
        SectionLabel("Contrato")
      }
      if let charges = vm.charges, !charges.isEmpty {
        Section {
          ForEach(charges) { charge in
            LabeledContent {
              Text(charge.badge.label)
            } label: {
              Text(MXDate.monthTitle(charge.period).capitalized(with: Money.locale))
              Text(Money.short(centavos: charge.amountCentavos)).monospacedDigit()
            }
            .canvasRows()
          }
        } header: {
          SectionLabel("Pagos")
        }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
  }
}
