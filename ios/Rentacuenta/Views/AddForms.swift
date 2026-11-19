import RentacuentaCore
import SwiftUI

/// Sheet chrome shared by the add forms: Cancelar in the toolbar, Guardar pinned to the bottom.
struct FormSheet<Content: View>: View {
  let title: String
  let saveTitle: String
  let isSaving: Bool
  let canSave: Bool
  let saveIdentifier: String
  let onSave: () async -> Bool
  @ViewBuilder let content: () -> Content
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScreenContainer { content() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancelar") { dismiss() }.accessibilityIdentifier("form.cancel")
          }
        }
        .safeAreaInset(edge: .bottom) {
          PrimaryActionButton(title: saveTitle, isLoading: isSaving, isEnabled: canSave, identifier: saveIdentifier) {
            Task { if await onSave() { dismiss() } }
          }
        }
    }
    .interactiveDismissDisabled(isSaving)
  }
}

struct AddUnitView: View {
  @State private var vm: AddUnitViewModel

  init(session: SessionContext) {
    _vm = State(initialValue: AddUnitViewModel(session: session))
  }

  var body: some View {
    @Bindable var vm = vm
    FormSheet(
      title: "Agregar unidad", saveTitle: "Guardar unidad", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "unit.save", onSave: { await vm.save() != nil }
    ) {
      FormSection {
        FormField("Nombre") {
          TextField("Nombre", text: $vm.label, prompt: Text("Por ejemplo, Depto 3"))
            .autocorrectionDisabled()
            .accessibilityIdentifier("unit.label")
        }
        FormField("Dirección") {
          TextField("Dirección", text: $vm.address, prompt: Text("Dirección (opcional)"), axis: .vertical)
            .textContentType(.fullStreetAddress)
            .accessibilityIdentifier("unit.address")
        } footer: {
          ErrorText(message: vm.errorMessage)
          FieldHelp("La dirección solo la ves tú. Nunca aparece en el reporte para prestamistas.")
        }
      }
    }
  }
}

struct AddTenantView: View {
  @State private var vm: AddTenantViewModel

  init(session: SessionContext) {
    _vm = State(initialValue: AddTenantViewModel(session: session))
  }

  var body: some View {
    @Bindable var vm = vm
    FormSheet(
      title: "Agregar inquilino", saveTitle: "Guardar inquilino", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "tenant.save", onSave: { await vm.save() != nil }
    ) {
      FormSection {
        FormField("Nombre") {
          TextField("Nombre", text: $vm.name, prompt: Text("Nombre completo"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .accessibilityIdentifier("tenant.name")
        }
        FormField("Teléfono") {
          TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .accessibilityIdentifier("tenant.phone")
        } footer: {
          ErrorText(message: vm.phoneHint, identifier: "tenant.phoneHint")
          ErrorText(message: vm.errorMessage)
          FieldHelp("A este número le llegan las solicitudes de pago de CoDi.")
        }
      }
    }
  }
}

struct AddClabeView: View {
  @State private var vm: AddClabeViewModel

  init(session: SessionContext, holderName: String) {
    _vm = State(initialValue: AddClabeViewModel(session: session, holderName: holderName))
  }

  var body: some View {
    @Bindable var vm = vm
    FormSheet(
      title: "Agregar CLABE", saveTitle: "Registrar CLABE", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "clabe.save", onSave: { await vm.save() != nil }
    ) {
      FormSection("Tu cuenta") {
        FormField("CLABE") {
          TextField("CLABE", text: $vm.clabe, prompt: Text("CLABE de 18 dígitos"))
            .keyboardType(.numberPad)
            .font(Typography.body.monospacedDigit())
            .accessibilityIdentifier("clabe.number")
        } footer: {
          ErrorText(message: vm.clabeHint, identifier: "clabe.hint")
          if vm.isTestClabe { FieldHelp("Esta es la CLABE de prueba de Pey. Solo acepta cobros de $0.01.") }
          FieldHelp("Las rentas llegan directo a esta cuenta. rentacuenta nunca toca tu dinero.")
        }
      }
      FormSection("Titular") {
        FormField("Titular") {
          TextField("Titular", text: $vm.holderName, prompt: Text("Nombre del titular, como en el banco"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .accessibilityIdentifier("clabe.holder")
        }
        FormField("Tipo de titular") {
          Picker("Tipo de titular", selection: $vm.entity) {
            ForEach(BankEntity.allCases) { Text($0.label).tag($0) }
          }
          .labelsHidden()
        }
        FormField("Alias") {
          TextField("Alias", text: $vm.alias, prompt: Text("Alias, por ejemplo Cuenta de rentas"))
            .autocorrectionDisabled()
            .accessibilityIdentifier("clabe.alias")
        }
      }
      ErrorText(message: vm.errorMessage)
      InfoBox("CoDi valida tu cuenta. Puede tardar hasta 5 días hábiles; verás el estado en Cobros.")
    }
  }
}

struct AddLeaseView: View {
  @State private var vm: AddLeaseViewModel

  init(session: SessionContext) {
    _vm = State(initialValue: AddLeaseViewModel(session: session))
  }

  var body: some View {
    @Bindable var vm = vm
    FormSheet(
      title: "Nuevo contrato", saveTitle: "Crear contrato", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "lease.save", onSave: { await vm.save() != nil }
    ) {
      if let missing = vm.missingPrerequisite {
        InfoBox(missing, systemImage: "info.circle").accessibilityIdentifier("lease.missing")
      }
      FormSection("Quién y dónde") {
        FormField("Unidad") {
          Picker("Unidad", selection: $vm.unitId) {
            Text("Elige").tag(String?.none)
            ForEach(vm.availableUnits) { Text($0.label).tag(String?.some($0.id)) }
          }
          .labelsHidden()
          .accessibilityIdentifier("lease.unit")
        }
        FormField("Inquilino") {
          Picker("Inquilino", selection: $vm.tenantId) {
            Text("Elige").tag(String?.none)
            ForEach(vm.tenants) { Text($0.name).tag(String?.some($0.id)) }
          }
          .labelsHidden()
          .accessibilityIdentifier("lease.tenant")
        }
      }
      FormSection("Renta") {
        FormField("Renta mensual") {
          HStack(spacing: Spacing.stackTight) {
            Text("$").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Renta mensual", text: $vm.rentText, prompt: Text("Renta mensual en pesos"))
              .keyboardType(.decimalPad)
              .accessibilityIdentifier("lease.rent")
          }
        } footer: {
          if let rent = vm.rentCentavos {
            FieldHelp("Cobrarás \(Money.format(centavos: rent)) cada mes.").accessibilityIdentifier("lease.rentPreview")
          }
          ErrorText(message: vm.rentHint, identifier: "lease.rentHint")
        }
        FormField("Día de pago") {
          Picker("Día de pago", selection: $vm.dueDay) {
            ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
          }
          .labelsHidden()
          .accessibilityIdentifier("lease.dueDay")
        } footer: {
          FieldHelp(
            "Si el mes tiene menos días, el cobro vence el último día del mes. Hay 3 días de gracia antes de marcarlo como atrasado."
          )
        }
        FormField("Empieza") {
          DatePicker("Empieza", selection: $vm.startDate, displayedComponents: .date)
            .labelsHidden()
            .accessibilityIdentifier("lease.start")
        }
      }
      FormSection("Cuenta para cobrar") {
        FormField("Cuenta CLABE") {
          Picker("Cuenta CLABE", selection: $vm.bankAccountId) {
            Text("Elige").tag(String?.none)
            ForEach(vm.usableAccounts) { account in
              Text("\(account.alias) \(CLABE.masked(account.clabe))").tag(String?.some(account.id))
            }
          }
          .labelsHidden()
          .accessibilityIdentifier("lease.account")
        }
      }
      ErrorText(message: vm.errorMessage)
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }
}
