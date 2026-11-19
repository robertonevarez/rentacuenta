import RentacuentaCore
import SwiftUI

struct AddUnitView: View {
  @State private var vm: AddUnitViewModel
  @Environment(\.dismiss) private var dismiss

  enum Step: CaseIterable { case label, address }

  init(session: SessionContext) {
    _vm = State(initialValue: AddUnitViewModel(session: session))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(steps: Step.allCases) { step, next in
        switch step {
        case .label:
          QuestionStep(
            title: "Nombre de la unidad", message: "Por ejemplo, Depto 3.", actionTitle: "Continuar",
            canContinue: vm.isLabelValid, identifier: "unit.label.next", action: next
          ) { focus in
            TextField("Nombre", text: $vm.label, prompt: Text("Nombre de la unidad"))
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("unit.label")
          }
        case .address:
          QuestionStep(
            title: "Dirección", message: "Opcional. Solo tú la ves.", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "unit.save", action: save
          ) { focus in
            TextField("Dirección", text: $vm.address, prompt: Text("Calle, número y colonia"), axis: .vertical)
              .textContentType(.fullStreetAddress)
              .focused(focus)
              .accessibilityIdentifier("unit.address")
          } footer: {
            ErrorText(message: vm.errorMessage)
          }
        }
      }
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}

struct AddTenantView: View {
  @State private var vm: AddTenantViewModel
  @Environment(\.dismiss) private var dismiss

  enum Step: CaseIterable { case name, phone }

  init(session: SessionContext) {
    _vm = State(initialValue: AddTenantViewModel(session: session))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(steps: Step.allCases) { step, next in
        switch step {
        case .name:
          QuestionStep(
            title: "Nombre del inquilino", message: "Nombre completo.", actionTitle: "Continuar",
            canContinue: vm.isNameValid, identifier: "tenant.name.next", action: next
          ) { focus in
            TextField("Nombre", text: $vm.name, prompt: Text("Nombre y apellidos"))
              .textContentType(.name)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("tenant.name")
          }
        case .phone:
          QuestionStep(
            title: "Su teléfono", message: "Aquí le llegan los cobros de CoDi.", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "tenant.save", action: save
          ) { focus in
            TextField("Teléfono", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
              .keyboardType(.numberPad)
              .textContentType(.telephoneNumber)
              .focused(focus)
              .accessibilityIdentifier("tenant.phone")
          } footer: {
            VStack(alignment: .leading) {
              ErrorText(message: vm.phoneHint, identifier: "tenant.phoneHint")
              ErrorText(message: vm.errorMessage)
            }
          }
        }
      }
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}

struct AddClabeView: View {
  @State private var vm: AddClabeViewModel
  @Environment(\.dismiss) private var dismiss

  enum Step: CaseIterable { case clabe, holder, entity, alias }

  init(session: SessionContext, holderName: String) {
    _vm = State(initialValue: AddClabeViewModel(session: session, holderName: holderName))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(steps: Step.allCases) { step, next in
        switch step {
        case .clabe:
          QuestionStep(
            title: "Tu CLABE", message: "La renta llega directo a esta cuenta. Nunca tocamos tu dinero.",
            actionTitle: "Continuar", canContinue: CLABE.isValid(vm.clabe), identifier: "clabe.number.next",
            action: next
          ) { focus in
            TextField("CLABE", text: $vm.clabe, prompt: Text("CLABE de 18 dígitos"))
              .keyboardType(.numberPad)
              .monospacedDigit()
              .focused(focus)
              .accessibilityIdentifier("clabe.number")
          } footer: {
            VStack(alignment: .leading) {
              ErrorText(message: vm.clabeHint, identifier: "clabe.hint")
              if vm.isTestClabe { Text("Esta es la CLABE de prueba de Pey. Solo acepta cobros de $0.01.") }
            }
          }
        case .holder:
          QuestionStep(
            title: "Titular de la cuenta", message: "Como aparece en el banco.", actionTitle: "Continuar",
            canContinue: vm.isHolderValid, identifier: "clabe.holder.next", action: next
          ) { focus in
            TextField("Titular", text: $vm.holderName, prompt: Text("Nombre del titular"))
              .textContentType(.name)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("clabe.holder")
          }
        case .entity:
          QuestionStep(
            title: "¿La cuenta es de una persona o de una empresa?", actionTitle: "Continuar",
            canContinue: true, identifier: "clabe.entity.next", action: next
          ) { _ in
            Picker("Tipo de titular", selection: $vm.entity) {
              ForEach(BankEntity.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .accessibilityIdentifier("clabe.entity")
          }
        case .alias:
          QuestionStep(
            title: "Alias", message: "Para reconocer la cuenta.", actionTitle: "Registrar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "clabe.save", action: save
          ) { focus in
            TextField("Alias", text: $vm.alias, prompt: Text("Por ejemplo, Cuenta de rentas"))
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("clabe.alias")
          } footer: {
            VStack(alignment: .leading) {
              ErrorText(message: vm.errorMessage)
              Text("CoDi valida tu cuenta en hasta 5 días hábiles.")
            }
          }
        }
      }
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}

struct AddLeaseView: View {
  @State private var vm: AddLeaseViewModel
  @Environment(\.dismiss) private var dismiss

  enum Step: CaseIterable { case unit, tenant, rent, dueDay, start, account }

  init(session: SessionContext) {
    _vm = State(initialValue: AddLeaseViewModel(session: session))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      if !vm.isLoaded {
        ProgressView("Cargando…")
          .foregroundStyle(Palette.inkSecondary)
          .paletteBackground()
          .toolbar { closeButton }
      } else if let missing = vm.missingPrerequisite {
        ContentUnavailableView {
          Label("Falta un paso", systemImage: "info.circle")
            .font(Typography.title)
        } description: {
          Text(missing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lease.missing")
        .paletteBackground()
        .toolbar { closeButton }
      } else {
        flow
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var closeButton: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button(role: .close) { dismiss() }
        .buttonFont()
        .accessibilityIdentifier("form.cancel")
    }
  }

  private var flow: some View {
    @Bindable var vm = vm
    return QuestionFlow(steps: Step.allCases) { step, next in
      switch step {
      case .unit:
        QuestionStep(
          title: "¿Qué unidad?", actionTitle: "Continuar", canContinue: vm.unitId != nil,
          identifier: "lease.unit.next", action: next
        ) { _ in
          Picker("Unidad", selection: $vm.unitId) {
            ForEach(vm.availableUnits) { Text($0.label).tag(String?.some($0.id)) }
          }
          .pickerStyle(.inline)
          .labelsHidden()
          .accessibilityIdentifier("lease.unit")
        }
      case .tenant:
        QuestionStep(
          title: "¿Quién la renta?", actionTitle: "Continuar", canContinue: vm.tenantId != nil,
          identifier: "lease.tenant.next", action: next
        ) { _ in
          Picker("Inquilino", selection: $vm.tenantId) {
            ForEach(vm.tenants) { Text($0.name).tag(String?.some($0.id)) }
          }
          .pickerStyle(.inline)
          .labelsHidden()
          .accessibilityIdentifier("lease.tenant")
        }
      case .rent:
        QuestionStep(
          title: "Renta mensual", message: "En pesos.", actionTitle: "Continuar",
          canContinue: vm.rentCentavos != nil, identifier: "lease.rent.next", action: next
        ) { focus in
          HStack {
            Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
            TextField("Renta mensual", text: $vm.rentText, prompt: Text("12500"))
              .keyboardType(.decimalPad)
              .focused(focus)
              .accessibilityIdentifier("lease.rent")
          }
        } footer: {
          VStack(alignment: .leading) {
            if let rent = vm.rentCentavos {
              Text("Cobrarás \(Money.format(centavos: rent)) cada mes.").accessibilityIdentifier("lease.rentPreview")
            }
            ErrorText(message: vm.rentHint, identifier: "lease.rentHint")
          }
        }
      case .dueDay:
        QuestionStep(
          title: "Día de pago", message: "3 días de gracia. Si el mes es más corto, vence el último día.",
          actionTitle: "Continuar", canContinue: true, identifier: "lease.dueDay.next", action: next
        ) { _ in
          Picker("Día de pago", selection: $vm.dueDay) {
            ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
          }
          .pickerStyle(.wheel)
          .labelsHidden()
          .accessibilityIdentifier("lease.dueDay")
        }
      case .start:
        QuestionStep(
          title: "¿Cuándo empieza?", actionTitle: "Continuar", canContinue: true,
          identifier: "lease.start.next", action: next
        ) { _ in
          DatePicker("Empieza", selection: $vm.startDate, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .accessibilityIdentifier("lease.start")
        }
      case .account:
        QuestionStep(
          title: "¿A qué cuenta llega la renta?", actionTitle: "Crear contrato", isLoading: vm.isSaving,
          canContinue: vm.canSave, identifier: "lease.save", action: save
        ) { _ in
          Picker("Cuenta CLABE", selection: $vm.bankAccountId) {
            ForEach(vm.usableAccounts) { account in
              Text("\(account.alias) \(CLABE.masked(account.clabe))").tag(String?.some(account.id))
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
          .accessibilityIdentifier("lease.account")
        } footer: {
          ErrorText(message: vm.errorMessage)
        }
      }
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}
