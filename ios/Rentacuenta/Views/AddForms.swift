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

/// "Nueva renta": unit, tenant, rent and pay day in one flow. Existing units and tenants are offered
/// first; picking "new" adds their questions. The account question appears only with two or more
/// usable accounts.
struct NewRentalView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: NewRentalViewModel
  @State private var firstStep: NewRentalViewModel.Step?
  @State private var addsClabe = false
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, unitId: String? = nil) {
    let vm = NewRentalViewModel(session: session)
    if let unitId { vm.unitChoice = .existing(unitId) }
    _vm = State(initialValue: vm)
    self.session = session
  }

  private let session: SessionContext

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      if let firstStep, !vm.needsAccount {
        flow(from: firstStep)
      } else if vm.needsAccount {
        needsAccount
      } else {
        ProgressView("Cargando…")
          .foregroundStyle(Palette.inkSecondary)
          .paletteBackground()
          .toolbar { closeButton }
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
    // Fixed once loaded, so the first screen doesn't change when the new unit appears on save.
    .onChange(of: vm.isLoaded, initial: true) { _, loaded in
      if loaded && firstStep == nil { firstStep = vm.firstStep }
    }
  }

  private var needsAccount: some View {
    ContentUnavailableView {
      EmptyStateLabel(title: "Primero, tu CLABE", systemImage: "building.columns")
    } description: {
      Text("La renta llega directo a tu cuenta. Agrégala y sigue con la renta.").font(Typography.body)
    } actions: {
      Button {
        addsClabe = true
      } label: {
        Text("Agregar CLABE").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .accessibilityIdentifier("rental.addClabe")
    }
    .accessibilityIdentifier("rental.needsAccount")
    .paletteBackground()
    .toolbar { closeButton }
    .sheet(isPresented: $addsClabe) {
      AddClabeView(session: session, holderName: model.me?.user.name ?? "")
    }
  }

  private var closeButton: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button(role: .close) { dismiss() }
        .buttonFont()
        .accessibilityIdentifier("form.cancel")
    }
  }

  private func flow(from first: NewRentalViewModel.Step) -> some View {
    QuestionFlow(first: first, following: { vm.step(after: $0) }) { step, next in
      stepView(step, next: next)
    }
  }

  private func actionTitle(_ step: NewRentalViewModel.Step) -> String {
    vm.isLast(step) ? "Crear renta" : "Continuar"
  }

  private func identifier(_ step: NewRentalViewModel.Step) -> String {
    vm.isLast(step) ? "rental.save" : "rental.\(step).next"
  }

  @ViewBuilder
  private func stepView(_ step: NewRentalViewModel.Step, next: @escaping () -> Void) -> some View {
    @Bindable var vm = vm
    let action = vm.isLast(step) ? save : next
    switch step {
    case .unit:
      QuestionStep(
        title: "¿Qué unidad?", actionTitle: actionTitle(step), canContinue: vm.canContinue(step),
        identifier: identifier(step), action: action
      ) { _ in
        Picker("Unidad", selection: $vm.unitChoice) {
          ForEach(vm.availableUnits) { Text($0.label).tag(NewRentalViewModel.Choice?.some(.existing($0.id))) }
          Text("Otra unidad").tag(NewRentalViewModel.Choice?.some(.new))
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.unit")
      }
    case .unitLabel:
      QuestionStep(
        title: "¿Qué unidad rentas?", message: "Por ejemplo, Depto 3.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Unidad", text: $vm.unitLabel, prompt: Text("Nombre de la unidad"))
          .autocorrectionDisabled()
          .focused(focus)
          .accessibilityIdentifier("rental.unitLabel")
      }
    case .tenant:
      QuestionStep(
        title: "¿Quién la renta?", actionTitle: actionTitle(step), canContinue: vm.canContinue(step),
        identifier: identifier(step), action: action
      ) { _ in
        Picker("Inquilino", selection: $vm.tenantChoice) {
          ForEach(vm.tenants) { Text($0.name).tag(NewRentalViewModel.Choice?.some(.existing($0.id))) }
          Text("Alguien nuevo").tag(NewRentalViewModel.Choice?.some(.new))
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.tenant")
      }
    case .tenantName:
      QuestionStep(
        title: "¿Cómo se llama tu inquilino?", message: "Nombre y apellidos.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Nombre", text: $vm.tenantName, prompt: Text("Nombre y apellidos"))
          .textContentType(.name)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .focused(focus)
          .accessibilityIdentifier("rental.tenantName")
      }
    case .tenantPhone:
      QuestionStep(
        title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Celular", text: $vm.tenantPhone.phoneFormatted(), prompt: Text("55 1234 5678"))
          .keyboardType(.numberPad)
          .textContentType(.telephoneNumber)
          .focused(focus)
          .accessibilityIdentifier("rental.tenantPhone")
      } footer: {
        ErrorText(message: vm.phoneHint, identifier: "rental.phoneHint")
      }
    case .rent:
      QuestionStep(
        title: "¿Cuánto paga al mes?", message: "En pesos.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        HStack {
          Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
          TextField("Renta mensual", text: $vm.rentText, prompt: Text("12500"))
            .keyboardType(.decimalPad)
            .focused(focus)
            .accessibilityIdentifier("rental.rent")
        }
      } footer: {
        VStack(alignment: .leading) {
          if let rent = vm.rentCentavos {
            Text("Cobrarás \(Money.short(centavos: rent)) cada mes.").accessibilityIdentifier("rental.rentPreview")
          }
          ErrorText(message: vm.rentHint, identifier: "rental.rentHint")
        }
      }
    case .dueDay:
      QuestionStep(
        title: "¿Qué día paga?", message: "Con 3 días de gracia. Si el mes es más corto, vence el último día.",
        actionTitle: actionTitle(step), isLoading: vm.isLast(step) && vm.isSaving,
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { _ in
        Picker("Día de pago", selection: $vm.dueDay) {
          ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .accessibilityIdentifier("rental.dueDay")
      } footer: {
        VStack(alignment: .leading) {
          Text(vm.firstChargeText).accessibilityIdentifier("rental.firstCharge")
          if vm.isLast(step), let account = vm.account {
            Text("Llega a \(account.alias) \(CLABE.masked(account.clabe)).")
          }
          if vm.isLast(step) { ErrorText(message: vm.errorMessage) }
        }
      }
    case .account:
      QuestionStep(
        title: "¿A qué cuenta llega la renta?", actionTitle: actionTitle(step), isLoading: vm.isSaving,
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { _ in
        Picker("Cuenta CLABE", selection: $vm.bankAccountId) {
          ForEach(vm.usableAccounts) { account in
            Text("\(account.alias) \(CLABE.masked(account.clabe))").tag(String?.some(account.id))
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.account")
      } footer: {
        ErrorText(message: vm.errorMessage)
      }
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}
