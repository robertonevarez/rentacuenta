import RentacuentaCore
import SwiftUI

/// Sheet chrome shared by the add forms: a system `Form`, the close button on the leading side
/// and the prominent confirm action on the trailing side of the toolbar.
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
      Form { content().warmRows() }
        .warmGroupedBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(role: .cancel) { dismiss() }
              .accessibilityLabel("Cancelar")
              .accessibilityIdentifier("form.cancel")
          }
          ToolbarItem(placement: .confirmationAction) {
            if isSaving {
              ProgressView()
            } else {
              Button(role: .confirm) {
                Task { if await onSave() { dismiss() } }
              } label: {
                Text(saveTitle).foregroundStyle(Palette.onInk)
              }
              .disabled(!canSave)
              .accessibilityIdentifier(saveIdentifier)
            }
          }
        }
    }
    .tint(Palette.ink)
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
      title: "Agregar unidad", saveTitle: "Guardar", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "unit.save", onSave: { await vm.save() != nil }
    ) {
      Section {
        TextField("Nombre", text: $vm.label, prompt: Text("Nombre, por ejemplo Depto 3"))
          .autocorrectionDisabled()
          .accessibilityIdentifier("unit.label")
        TextField("Dirección", text: $vm.address, prompt: Text("Dirección (opcional)"), axis: .vertical)
          .textContentType(.fullStreetAddress)
          .accessibilityIdentifier("unit.address")
      } footer: {
        VStack(alignment: .leading) {
          ErrorText(message: vm.errorMessage)
          Text("La dirección solo la ves tú. Nunca aparece en el reporte para prestamistas.")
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
      title: "Agregar inquilino", saveTitle: "Guardar", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "tenant.save", onSave: { await vm.save() != nil }
    ) {
      Section {
        TextField("Nombre", text: $vm.name, prompt: Text("Nombre completo"))
          .textContentType(.name)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .accessibilityIdentifier("tenant.name")
        TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
          .keyboardType(.numberPad)
          .textContentType(.telephoneNumber)
          .accessibilityIdentifier("tenant.phone")
      } footer: {
        VStack(alignment: .leading) {
          ErrorText(message: vm.phoneHint, identifier: "tenant.phoneHint")
          ErrorText(message: vm.errorMessage)
          Text("A este número le llegan las solicitudes de pago de CoDi.")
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
      title: "Agregar CLABE", saveTitle: "Registrar", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "clabe.save", onSave: { await vm.save() != nil }
    ) {
      Section {
        TextField("CLABE", text: $vm.clabe, prompt: Text("CLABE de 18 dígitos"))
          .keyboardType(.numberPad)
          .monospacedDigit()
          .accessibilityIdentifier("clabe.number")
      } header: {
        Text("Tu cuenta")
      } footer: {
        VStack(alignment: .leading) {
          ErrorText(message: vm.clabeHint, identifier: "clabe.hint")
          if vm.isTestClabe { Text("Esta es la CLABE de prueba de Pey. Solo acepta cobros de $0.01.") }
          Text("Las rentas llegan directo a esta cuenta. rentacuenta nunca toca tu dinero.")
        }
      }
      Section {
        TextField("Titular", text: $vm.holderName, prompt: Text("Nombre del titular, como en el banco"))
          .textContentType(.name)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .accessibilityIdentifier("clabe.holder")
        Picker("Tipo de titular", selection: $vm.entity) {
          ForEach(BankEntity.allCases) { Text($0.label).tag($0) }
        }
        TextField("Alias", text: $vm.alias, prompt: Text("Alias, por ejemplo Cuenta de rentas"))
          .autocorrectionDisabled()
          .accessibilityIdentifier("clabe.alias")
      } header: {
        Text("Titular")
      } footer: {
        VStack(alignment: .leading) {
          ErrorText(message: vm.errorMessage)
          Text("CoDi valida tu cuenta. Puede tardar hasta 5 días hábiles; verás el estado en Cobros.")
        }
      }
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
      title: "Nuevo contrato", saveTitle: "Crear", isSaving: vm.isSaving, canSave: vm.canSave,
      saveIdentifier: "lease.save", onSave: { await vm.save() != nil }
    ) {
      if let missing = vm.missingPrerequisite {
        Section {
          Label(missing, systemImage: "info.circle")
            .accessibilityIdentifier("lease.missing")
        }
      }
      Section("Quién y dónde") {
        Picker("Unidad", selection: $vm.unitId) {
          Text("Elige").tag(String?.none)
          ForEach(vm.availableUnits) { Text($0.label).tag(String?.some($0.id)) }
        }
        .accessibilityIdentifier("lease.unit")
        Picker("Inquilino", selection: $vm.tenantId) {
          Text("Elige").tag(String?.none)
          ForEach(vm.tenants) { Text($0.name).tag(String?.some($0.id)) }
        }
        .accessibilityIdentifier("lease.tenant")
      }
      Section {
        HStack {
          Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
          TextField("Renta mensual", text: $vm.rentText, prompt: Text("Renta mensual en pesos"))
            .keyboardType(.decimalPad)
            .accessibilityIdentifier("lease.rent")
        }
      } header: {
        Text("Renta")
      } footer: {
        VStack(alignment: .leading) {
          if let rent = vm.rentCentavos {
            Text("Cobrarás \(Money.format(centavos: rent)) cada mes.").accessibilityIdentifier("lease.rentPreview")
          }
          ErrorText(message: vm.rentHint, identifier: "lease.rentHint")
        }
      }
      Section {
        Picker("Día de pago", selection: $vm.dueDay) {
          ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
        }
        .accessibilityIdentifier("lease.dueDay")
        DatePicker("Empieza", selection: $vm.startDate, displayedComponents: .date)
          .accessibilityIdentifier("lease.start")
      } footer: {
        Text(
          "Si el mes tiene menos días, el cobro vence el último día del mes. Hay 3 días de gracia antes de marcarlo como atrasado."
        )
      }
      Section {
        Picker("Cuenta CLABE", selection: $vm.bankAccountId) {
          Text("Elige").tag(String?.none)
          ForEach(vm.usableAccounts) { account in
            Text("\(account.alias) \(CLABE.masked(account.clabe))").tag(String?.some(account.id))
          }
        }
        .accessibilityIdentifier("lease.account")
      } header: {
        Text("Cuenta para cobrar")
      } footer: {
        ErrorText(message: vm.errorMessage)
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }
}
