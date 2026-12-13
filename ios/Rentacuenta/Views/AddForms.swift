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
            title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.", actionTitle: "Continuar",
            canContinue: vm.isLabelValid, identifier: "unit.label.next", action: next
          ) { focus in
            TextField("Nombre", text: $vm.label, prompt: Text("Nombre de la propiedad"))
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("unit.label")
          } footer: {
            ErrorText(message: vm.labelHint)
          }
        case .address:
          QuestionStep(
            title: "¿Cuál es la dirección?", message: "Opcional. Solo tú la ves.", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "unit.save", action: save
          ) { focus in
            TextField("Dirección", text: $vm.address, prompt: Text("Calle, número y colonia"), axis: .vertical)
              .textContentType(.fullStreetAddress)
              .focused(focus)
              .accessibilityIdentifier("unit.address")
          } footer: {
            FooterStack {
              ErrorText(message: vm.addressHint)
              ErrorText(message: vm.errorMessage)
            }
          }
        }
      }
    }
    .submitHaptics(vm.outcomes)
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}

struct AddTenantView: View {
  @State private var vm: AddTenantViewModel
  @Environment(\.dismiss) private var dismiss

  enum Step: CaseIterable { case name, phone }

  init(session: SessionContext, ownPhone: String?) {
    _vm = State(initialValue: AddTenantViewModel(session: session, ownPhone: ownPhone))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(steps: Step.allCases) { step, next in
        switch step {
        case .name:
          QuestionStep(
            title: "¿Cómo se llama tu inquilino?", message: "Nombre y apellidos.", actionTitle: "Continuar",
            canContinue: vm.isNameValid, identifier: "tenant.name.next", action: next
          ) { focus in
            TextField("Nombre", text: $vm.name, prompt: Text("Nombre y apellidos"))
              .textContentType(.name)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("tenant.name")
          } footer: {
            ErrorText(message: vm.nameHint)
          }
        case .phone:
          QuestionStep(
            title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi®.", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "tenant.save", action: save
          ) { focus in
            TextField("Celular", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
              .keyboardType(.numberPad)
              .textContentType(.telephoneNumber)
              .focused(focus)
              .accessibilityIdentifier("tenant.phone")
          } footer: {
            FooterStack {
              ErrorText(message: vm.phoneHint, identifier: "tenant.phoneHint")
              ErrorText(message: vm.errorMessage)
            }
          }
        }
      }
    }
    .submitHaptics(vm.outcomes)
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}

struct AddClabeView: View {
  @State private var vm: AddClabeViewModel
  @State private var entityPicks = 0
  @Environment(\.dismiss) private var dismiss

  typealias Step = AddClabeViewModel.Step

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
            title: "¿Cuál es tu CLABE?", message: "La renta llega directo a esta cuenta. Nunca tocamos tu dinero.",
            actionTitle: "Continuar", canContinue: CLABE.isValid(vm.clabe), identifier: "clabe.number.next",
            action: next
          ) { focus in
            TextField("CLABE", text: $vm.clabe, prompt: Text("CLABE de 18 dígitos"))
              .keyboardType(.numberPad)
              .monospacedDigit()
              .focused(focus)
              .accessibilityIdentifier("clabe.number")
          } footer: {
            FooterStack {
              ErrorText(message: vm.clabeHint, identifier: "clabe.hint")
              ErrorText(message: vm.footerError(for: .clabe), identifier: "clabe.error")
              if vm.isTestClabe { HelpText("Esta es la CLABE de prueba de Pey. Solo acepta cobros de $0.01.") }
            }
          }
        case .holder:
          QuestionStep(
            title: "¿A nombre de quién está la cuenta?", message: "Como aparece en tu estado de cuenta.", actionTitle: "Continuar",
            canContinue: vm.isHolderValid, identifier: "clabe.holder.next", action: next
          ) { focus in
            TextField("Titular", text: $vm.holderName, prompt: Text("Nombre del titular"))
              .textContentType(.name)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("clabe.holder")
          } footer: {
            ErrorText(message: vm.holderHint)
          }
        case .entity:
          QuestionStep(
            title: "¿La cuenta es de una persona o de una empresa?", actionTitle: "Continuar",
            canContinue: true, identifier: "clabe.entity.next", action: next
          ) { _ in
            Picker("Tipo de titular", selection: $vm.entity.onPick { entityPicks += 1 }) {
              ForEach(BankEntity.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .accessibilityIdentifier("clabe.entity")
          }
          .haptic(.selection, trigger: entityPicks)
        case .alias:
          QuestionStep(
            title: "¿Cómo quieres llamarla?", message: "Para reconocer la cuenta.", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "clabe.save", action: save
          ) { focus in
            TextField("Alias", text: $vm.alias, prompt: Text("Por ejemplo, Cuenta de rentas"))
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("clabe.alias")
          } footer: {
            FooterStack {
              ErrorText(message: vm.aliasHint)
              ErrorText(message: vm.footerError(for: .alias))
              HelpText(Messages.clabeValidation)
            }
          }
        }
      }
    }
    .submitHaptics(vm.outcomes)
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
  /// Picks in each option list, one count per step so only the step on screen plays.
  @State private var unitPicks = 0
  @State private var tenantPicks = 0
  @State private var accountPicks = 0
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, ownPhone: String?, unitId: String? = nil) {
    let vm = NewRentalViewModel(session: session, ownPhone: ownPhone)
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
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "rental.retry") {
          vm.stop()
          vm.start()
        }
        .toolbar { closeButton }
      } else {
        LoadingState()
          .toolbar { closeButton }
      }
    }
    .submitHaptics(vm.outcomes)
    .task { vm.start() }
    .onDisappear { vm.stop() }
    // Fixed once loaded, so the first screen doesn't change when the new unit appears on save.
    .onChange(of: vm.isLoaded, initial: true) { _, loaded in
      if loaded && firstStep == nil { firstStep = vm.firstStep }
    }
  }

  private var needsAccount: some View {
    EmptyState(
      title: "Primero, tu CLABE",
      message: "La renta llega directo a tu cuenta. Agrégala y sigues donde te quedaste.",
      identifier: "rental.needsAccount"
    ) {
      ChoiceButton(
        icon: .landmark, title: "Agregar CLABE", detail: Messages.clabeValidation,
        identifier: "rental.addClabe"
      ) { addsClabe = true }
      // Says why the flow came back here when the chosen CLABE failed while it was open.
      if let message = vm.needsAccountMessage {
        ErrorText(message: message).canvasBlock()
      }
    }
    .canvasBackground()
    .toolbar { closeButton }
    .sheet(isPresented: $addsClabe) {
      AddClabeView(session: session, holderName: model.me?.user.name ?? "")
    }
  }

  private var closeButton: some ToolbarContent {
    CloseButton { dismiss() }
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
        title: "¿Qué propiedad?", actionTitle: actionTitle(step), canContinue: vm.canContinue(step),
        identifier: identifier(step), action: action
      ) { _ in
        Picker("Propiedad", selection: $vm.unitChoice.onPick { unitPicks += 1 }) {
          ForEach(vm.availableUnits) { Text($0.label).tag(NewRentalViewModel.Choice?.some(.existing($0.id))) }
          Text("Otra propiedad").tag(NewRentalViewModel.Choice?.some(.new))
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.unit")
      } footer: {
        ErrorText(message: vm.footerError(for: step), identifier: "rental.unitError")
      }
      .haptic(.selection, trigger: unitPicks)
    case .unitLabel:
      QuestionStep(
        title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.",
        actionTitle: actionTitle(step), canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Propiedad", text: $vm.unitLabel, prompt: Text("Nombre de la propiedad"))
          .autocorrectionDisabled()
          .focused(focus)
          .accessibilityIdentifier("rental.unitLabel")
      } footer: {
        FooterStack {
          ErrorText(message: vm.unitLabelHint)
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .tenant:
      QuestionStep(
        title: "¿Quién la renta?", actionTitle: actionTitle(step), canContinue: vm.canContinue(step),
        identifier: identifier(step), action: action
      ) { _ in
        Picker("Inquilino", selection: $vm.tenantChoice.onPick { tenantPicks += 1 }) {
          ForEach(vm.tenants) { Text($0.name).tag(NewRentalViewModel.Choice?.some(.existing($0.id))) }
          Text("Otro inquilino").tag(NewRentalViewModel.Choice?.some(.new))
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.tenant")
      }
      .haptic(.selection, trigger: tenantPicks)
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
      } footer: {
        ErrorText(message: vm.tenantNameHint)
      }
    case .tenantPhone:
      QuestionStep(
        title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi®.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Celular", text: $vm.tenantPhone.phoneFormatted(), prompt: Text("55 1234 5678"))
          .keyboardType(.numberPad)
          .textContentType(.telephoneNumber)
          .focused(focus)
          .accessibilityIdentifier("rental.tenantPhone")
      } footer: {
        FooterStack {
          ErrorText(message: vm.phoneHint, identifier: "rental.phoneHint")
          ErrorText(message: vm.footerError(for: step))
        }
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
        FooterStack {
          if let rent = vm.rentCentavos {
            HelpText("Cobrarás \(Money.short(centavos: rent)) cada mes.").accessibilityIdentifier("rental.rentPreview")
          }
          ErrorText(message: vm.rentHint, identifier: "rental.rentHint")
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .dueDay:
      QuestionStep(
        title: "¿Qué día paga?", message: "Tiene 3 días de tolerancia. Si el mes es más corto, vence el último día.",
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
        FooterStack {
          HelpText(vm.firstChargeText).accessibilityIdentifier("rental.firstCharge")
          if vm.isLast(step), let account = vm.account {
            HelpText("Llega a \(account.alias) \(CLABE.masked(account.clabe)).")
          }
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .account:
      QuestionStep(
        title: "¿A qué cuenta llega la renta?", actionTitle: actionTitle(step), isLoading: vm.isSaving,
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { _ in
        Picker("Cuenta CLABE", selection: $vm.bankAccountId.onPick { accountPicks += 1 }) {
          ForEach(vm.usableAccounts) { account in
            Text("\(account.alias) \(CLABE.masked(account.clabe)) · \(account.status.label)")
              .tag(String?.some(account.id))
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("rental.account")
      } footer: {
        ErrorText(message: vm.footerError(for: step))
      }
      .haptic(.selection, trigger: accountPicks)
    }
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}
