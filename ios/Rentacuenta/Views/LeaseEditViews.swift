import RentacuentaCore
import SwiftUI

/// "Editar renta": rent, pay day and (with another usable CLABE) the account, from the rental's
/// "Detalles". Only what changed is sent.
struct EditRentalView: View {
  @State private var vm: EditRentalViewModel
  @State private var accountPicks = 0
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, lease: LeaseItem) {
    _vm = State(initialValue: EditRentalViewModel(session: session, lease: lease))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      if vm.isLoaded {
        QuestionFlow(first: EditRentalViewModel.Step.rent, following: { vm.step(after: $0) }) { step, next in
          stepView(step, next: next)
        }
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "editRental.retry") {
          vm.stop()
          vm.start()
        }
        .toolbar { CloseButton { dismiss() } }
      } else {
        LoadingState()
          .toolbar { CloseButton { dismiss() } }
      }
    }
    .submitHaptics(vm.outcomes)
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  @ViewBuilder
  private func stepView(_ step: EditRentalViewModel.Step, next: @escaping () -> Void) -> some View {
    @Bindable var vm = vm
    let isLast = vm.isLast(step)
    let action = isLast ? save : next
    let actionTitle = isLast ? "Guardar" : "Continuar"
    let identifier = isLast ? "editRental.save" : "editRental.\(step).next"
    switch step {
    case .rent:
      QuestionStep(
        title: "¿Cuánto paga al mes?", message: "En pesos.", actionTitle: actionTitle,
        canContinue: vm.canContinue(step), identifier: identifier, action: action
      ) { focus in
        HStack {
          Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
          TextField("Renta mensual", text: $vm.rentText, prompt: Text("12500"))
            .keyboardType(.decimalPad)
            .focused(focus)
            .accessibilityIdentifier("editRental.rent")
        }
      } footer: {
        FooterStack {
          if let rent = vm.rentCentavos {
            HelpText("Cobrarás \(Money.short(centavos: rent)) cada mes.").accessibilityIdentifier("editRental.rentPreview")
          }
          ErrorText(message: vm.rentHint, identifier: "editRental.rentHint")
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .dueDay:
      QuestionStep(
        title: "¿Qué día paga?", message: "Tiene 3 días de tolerancia. Si el mes es más corto, vence el último día.",
        actionTitle: actionTitle, isLoading: isLast && vm.isSaving, canContinue: vm.canContinue(step),
        identifier: identifier, action: action
      ) { _ in
        Picker("Día de pago", selection: $vm.dueDay) {
          ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .accessibilityIdentifier("editRental.dueDay")
      } footer: {
        FooterStack {
          if let note = vm.currentMonthNote {
            HelpText(note).accessibilityIdentifier("editRental.monthNote")
          }
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .account:
      QuestionStep(
        title: "¿A qué cuenta llega la renta?", actionTitle: actionTitle, isLoading: vm.isSaving,
        canContinue: vm.canContinue(step), identifier: identifier, action: action
      ) { _ in
        Picker("Cuenta CLABE", selection: $vm.bankAccountId.onPick { accountPicks += 1 }) {
          ForEach(vm.accountChoices) { account in
            Text("\(account.alias) \(CLABE.masked(account.clabe)) · \(account.status.label)").tag(account.id)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("editRental.account")
      } footer: {
        FooterStack {
          if let note = vm.currentMonthNote {
            HelpText(note)
          }
          ErrorText(message: vm.footerError(for: step))
        }
      }
      .haptic(.selection, trigger: accountPicks)
    }
  }

  private func save() {
    Task { if await vm.save() { dismiss() } }
  }
}

/// "Terminar renta": the rental's last day, then a destructive confirmation that says which months
/// go and which stay payable.
struct EndRentalView: View {
  @State private var vm: EndRentalViewModel
  @State private var confirms = false
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, lease: LeaseItem) {
    _vm = State(initialValue: EndRentalViewModel(session: session, lease: lease))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionStep(
        title: "¿Qué día termina la renta?", message: "Se cobran los meses que vencen hasta ese día.",
        actionTitle: "Guardar", isLoading: vm.isSaving, canContinue: vm.canSave, identifier: "endRental.save",
        action: { confirms = true }
      ) { _ in
        DatePicker(
          "Último día",
          selection: dateBinding,
          in: (MXDate.pickerDate(from: vm.minDate) ?? Date())...,
          displayedComponents: .date
        )
        .labelsHidden()
        .accessibilityIdentifier("endRental.date")
      } footer: {
        FooterStack {
          HelpText(vm.dateNote).accessibilityIdentifier("endRental.note")
          ErrorText(message: vm.errorMessage)
        }
      }
      .alert(vm.confirmationTitle, isPresented: $confirms) {
        Button("Terminar renta", role: .destructive) { save() }
          .accessibilityIdentifier("endRental.confirm")
        Button("Cancelar", role: .cancel) {}
      } message: {
        Text(vm.confirmationMessage)
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var dateBinding: Binding<Date> {
    Binding(
      get: { MXDate.pickerDate(from: vm.endDate) ?? Date() },
      set: { vm.endDate = MXDate.string(fromPicker: $0) })
  }

  private func save() {
    Task { if await vm.save() { dismiss() } }
  }
}
