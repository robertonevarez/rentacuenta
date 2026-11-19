import RentacuentaCore
import SwiftUI

struct CobrosView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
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
    ScreenContainer {
      EmptyState(
        title: "Aún no tienes cobros",
        message: "Configura tu primer cobro en 4 pasos. Tus inquilinos te pagarán con CoDi directo a tu cuenta."
      )
      .accessibilityIdentifier("cobros.empty")
      CardSection("Primeros pasos") {
        Card(spacing: Spacing.stackRegular) {
          ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
            if index > 0 { Divider() }
            setupStepRow(step, number: index + 1)
          }
        }
      }
      if let account = vm.primaryAccount { accountSection(account) }
      ErrorText(message: vm.errorMessage)
    }
  }

  private func setupStepRow(_ step: CobrosViewModel.SetupStep, number: Int) -> some View {
    Button {
      sheet = sheetFor(step.kind)
    } label: {
      HStack(spacing: Spacing.inlineGap) {
        Image(systemName: step.done ? "checkmark.circle.fill" : "\(number).circle")
          .font(Typography.body)
          .imageScale(.large)
          .foregroundStyle(step.done ? BadgeTone.success.fill : Color.brand)
          .accessibilityHidden(true)
        Text(step.title)
          .font(Typography.body)
          .foregroundStyle(.primary)
          .frame(maxWidth: .infinity, alignment: .leading)
        if step.done {
          Text("Listo").font(Typography.body).foregroundStyle(.secondary)
        } else {
          Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
        }
      }
      .frame(minHeight: Size.minTapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(step.done ? "\(step.title), listo" : step.title)
    .accessibilityIdentifier("setup.\(step.kind.rawValue)")
  }

  private var chargesList: some View {
    ScreenContainer {
      Card {
        Text(vm.monthTitle).font(Typography.headline)
        Text("Cobrado \(Money.format(centavos: vm.paidCentavos)) de \(Money.format(centavos: vm.totalCentavos))")
          .font(Typography.subheadline)
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
      if !vm.rows.isEmpty {
        CardSection("Rentas del mes") {
          ForEach(vm.rows) { row in
            Card { ChargeRowView(row: row) }
          }
        }
      }
      if !vm.upcomingLeases.isEmpty {
        CardSection("Próximos contratos") {
          ForEach(vm.upcomingLeases) { lease in
            Card {
              Text(lease.tenantName).font(Typography.headline)
              Text("\(lease.unitLabel) · empieza el \(MXDate.short(lease.startDate))")
                .font(Typography.subheadline)
                .foregroundStyle(.secondary)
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
    CardSection("Cuenta para cobrar") {
      Card(spacing: Spacing.stackRegular) {
        let layout =
          dynamicTypeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackRegular))
          : AnyLayout(HStackLayout(spacing: Spacing.inlineGap))
        layout {
          VStack(alignment: .leading, spacing: Spacing.stackTight) {
            Text(account.alias).font(Typography.headline)
            Text("CLABE \(CLABE.masked(account.clabe))").font(Typography.subheadline).foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          StatusBadge(text: account.status.label, tone: account.status.tone)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("account.status")
        Divider()
        FieldHelp(account.errorMessage ?? account.status.explanation)
      }
      if !account.status.isUsable {
        Button("Registrar otra CLABE") { sheet = .clabe }
          .buttonStyle(.secondary)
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

  var body: some View {
    RentRow(
      name: row.tenantName,
      unit: row.unitLabel,
      detail: "Vence el \(MXDate.short(row.dueDate))",
      amount: Money.format(centavos: row.amountCentavos),
      badge: row.badge,
      tone: row.badgeKind.tone
    )
    .accessibilityIdentifier("charge.row")
  }
}
