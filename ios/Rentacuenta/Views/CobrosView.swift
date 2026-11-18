import RentacuentaCore
import SwiftUI

struct CobrosView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: CobrosViewModel
  @State private var sheet: Sheet?

  enum Sheet: String, Identifiable {
    case clabe, unit, tenant, lease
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
        .toolbar {
          ToolbarItem(placement: .topBarLeading) { CuentaToolbarButton() }
          ToolbarItem(placement: .topBarTrailing) { addMenu }
        }
        .sheet(item: $sheet) { sheet in
          switch sheet {
          case .clabe: AddClabeView(session: session, holderName: model.me?.user.name ?? "")
          case .unit: AddUnitView(session: session)
          case .tenant: AddTenantView(session: session)
          case .lease: AddLeaseView(session: session)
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
    case .setup(let steps):
      setupList(steps)
    case .list:
      chargesList
    }
  }

  private var addMenu: some View {
    Menu {
      Button("Agregar contrato", systemImage: "doc.text") { sheet = .lease }
      Button("Agregar unidad", systemImage: "house") { sheet = .unit }
      Button("Agregar inquilino", systemImage: "person.badge.plus") { sheet = .tenant }
      Button("Agregar CLABE", systemImage: "building.columns") { sheet = .clabe }
    } label: {
      Label("Agregar", systemImage: "plus")
    }
    .accessibilityIdentifier("toolbar.add")
  }

  private func setupList(_ steps: [CobrosViewModel.SetupStep]) -> some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text("Aún no tienes cobros").font(.title3.bold())
          Text("Configura tu primer cobro en 4 pasos. Tus inquilinos te pagarán con CoDi directo a tu cuenta.")
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cobros.empty")
      }
      Section("Primeros pasos") {
        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
          Button {
            sheet = sheetFor(step.kind)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: step.done ? "checkmark.circle.fill" : "\(index + 1).circle")
                .font(.title2)
                .foregroundStyle(step.done ? BadgeTone.success.fill : Color.accentColor)
                .accessibilityHidden(true)
              Text(step.title).foregroundStyle(.primary)
              Spacer()
              if step.done {
                Text("Listo").foregroundStyle(.secondary)
              } else {
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
              }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
          }
          .accessibilityLabel(step.done ? "\(step.title), listo" : step.title)
          .accessibilityIdentifier("setup.\(step.kind.rawValue)")
        }
      }
      if let account = vm.primaryAccount { accountSection(account) }
      ErrorText(message: vm.errorMessage)
    }
  }

  private var chargesList: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 4) {
          Text(vm.monthTitle).font(.headline)
          Text("Cobrado \(Money.format(centavos: vm.paidCentavos)) de \(Money.format(centavos: vm.totalCentavos))")
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
      }
      if !vm.rows.isEmpty {
        Section("Rentas del mes") {
          ForEach(vm.rows) { row in ChargeRowView(row: row) }
        }
      }
      if !vm.upcomingLeases.isEmpty {
        Section("Próximos contratos") {
          ForEach(vm.upcomingLeases) { lease in
            VStack(alignment: .leading, spacing: 4) {
              Text(lease.tenantName).font(.headline)
              Text("\(lease.unitLabel) · empieza el \(MXDate.short(lease.startDate))").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
          }
        }
      }
      if let account = vm.primaryAccount { accountSection(account) }
      ErrorText(message: vm.errorMessage)
    }
  }

  private func accountSection(_ account: BankAccount) -> some View {
    Section("Cuenta para cobrar") {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(account.alias).font(.headline)
          Text("CLABE \(CLABE.masked(account.clabe))").foregroundStyle(.secondary)
        }
        Spacer()
        StatusBadge(text: account.status.label, tone: account.status.tone)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("account.status")
      Text(account.errorMessage ?? account.status.explanation)
        .font(.footnote)
        .foregroundStyle(.secondary)
      if !account.status.isUsable {
        Button("Registrar otra CLABE") { sheet = .clabe }
      }
    }
  }

  private func sheetFor(_ kind: CobrosViewModel.SetupStep.Kind) -> Sheet {
    switch kind {
    case .clabe: return .clabe
    case .unit: return .unit
    case .tenant: return .tenant
    case .lease: return .lease
    }
  }
}

struct ChargeRowView: View {
  let row: ChargeRow
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      VStack(alignment: .leading, spacing: 4) {
        Text(row.tenantName).font(.headline)
        Text(row.unitLabel).foregroundStyle(.secondary)
        Text("Vence el \(MXDate.short(row.dueDate))").font(.subheadline).foregroundStyle(.secondary)
      }
      if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
      VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 6) {
        Text(Money.format(centavos: row.amountCentavos)).font(.headline).monospacedDigit()
        StatusBadge(text: row.badge, tone: row.badgeKind.tone)
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("charge.row")
  }
}
