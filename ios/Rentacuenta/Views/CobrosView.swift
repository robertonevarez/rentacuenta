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
        .paletteBackground()
        .toolbar {
          ToolbarItem(placement: .topBarLeading) { CuentaToolbarButton() }
          // While setting up, the steps on screen are the way to add things; the menu would repeat them.
          if vm.content == .list {
            ToolbarItem(placement: .topBarTrailing) { addMenu }
          }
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
        .foregroundStyle(Palette.inkSecondary)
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
        ContentUnavailableView {
          Label("Aún no tienes cobros", systemImage: "banknote")
            .font(Typography.title)
        } description: {
          Text("Cuatro pasos y tus inquilinos te pagan con CoDi, directo a tu cuenta.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cobros.empty")
      }
      .listRowBackground(Color.clear)
      if let next = vm.nextStep {
        Section {
          Button {
            sheet = sheetFor(next.kind)
          } label: {
            Text(next.title).foregroundStyle(Palette.onInk)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("setup.next")
        }
        .listRowBackground(Color.clear)
      }
      Section {
        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
          setupStepRow(step, number: index + 1)
        }
      }
      .paletteRows()
      if let account = vm.primaryAccount { accountSection(account) }
      errorSection
    }
    .listStyle(.insetGrouped)
    .paletteGroupedBackground()
    .refreshable { restartSubscriptions() }
  }

  private func setupStepRow(_ step: CobrosViewModel.SetupStep, number: Int) -> some View {
    Button {
      sheet = sheetFor(step.kind)
    } label: {
      LabeledContent {
        if step.done { Text("Listo") }
      } label: {
        Label {
          Text(step.title).foregroundStyle(Palette.ink)
        } icon: {
          Image(systemName: step.done ? "checkmark.circle.fill" : "\(number).circle")
            .foregroundStyle(step.done ? BadgeTone.success.foreground : Palette.ink)
        }
      }
    }
    .accessibilityLabel(step.done ? "\(step.title), listo" : step.title)
    .accessibilityIdentifier("setup.\(step.kind.rawValue)")
  }

  private var chargesList: some View {
    List {
      Section {
        MonthSummary(month: vm.monthTitle, paidCentavos: vm.paidCentavos, totalCentavos: vm.totalCentavos)
      }
      .listRowBackground(Color.clear)
      if !vm.rows.isEmpty {
        Section {
          ForEach(vm.rows) { row in ChargeRowView(row: row) }
        }
        .paletteRows()
      }
      if !vm.upcomingLeases.isEmpty {
        Section("Próximos contratos") {
          ForEach(vm.upcomingLeases) { lease in
            VStack(alignment: .leading, spacing: Spacing.stackTight) {
              Text(lease.tenantName).font(Typography.headline)
              Text("\(lease.unitLabel) · empieza el \(MXDate.short(lease.startDate))")
                .font(Typography.subheadline)
                .foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityElement(children: .combine)
          }
        }
        .paletteRows()
      }
      if let account = vm.primaryAccount { accountSection(account) }
      errorSection
    }
    .listStyle(.insetGrouped)
    .paletteGroupedBackground()
    .refreshable { restartSubscriptions() }
  }

  private func accountSection(_ account: BankAccount) -> some View {
    Section {
      BankAccountRow(account: account)
        .accessibilityIdentifier("account.status")
      if !account.status.isUsable {
        Button("Registrar otra CLABE") { sheet = .clabe }
          .buttonFont()
      }
    } header: {
      Text("Cuenta para cobrar")
    } footer: {
      Text(account.errorMessage ?? account.status.explanation)
    }
    .paletteRows()
  }

  @ViewBuilder private var errorSection: some View {
    if let message = vm.errorMessage {
      Section { ErrorText(message: message) }.paletteRows()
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
