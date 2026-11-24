import RentacuentaCore
import SwiftUI

/// "Nuevo cobro", from a rental's "Otros cobros": what it is for, its name when it is "Otro", how
/// much and when it is due, one question per screen. Creating it closes the sheet; the new charge
/// shows under "Otros cobros", where "Cobrar ahora" is one tap away.
struct NewExtraChargeView: View {
  @State private var vm: NewExtraChargeViewModel
  @State private var categoryPicks = 0
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, lease: LeaseItem, today: String) {
    _vm = State(
      initialValue: NewExtraChargeViewModel(session: session, leaseId: lease.id, endDate: lease.endDate, today: today))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(first: vm.firstStep, following: { vm.step(after: $0) }) { step, next in
        stepView(step, next: next)
      }
    }
    .submitHaptics(vm.outcomes)
  }

  private func actionTitle(_ step: NewExtraChargeViewModel.Step) -> String {
    vm.isLast(step) ? "Crear cobro" : "Continuar"
  }

  private func identifier(_ step: NewExtraChargeViewModel.Step) -> String {
    vm.isLast(step) ? "extra.save" : "extra.\(step).next"
  }

  @ViewBuilder
  private func stepView(_ step: NewExtraChargeViewModel.Step, next: @escaping () -> Void) -> some View {
    @Bindable var vm = vm
    let action = vm.isLast(step) ? save : next
    switch step {
    case .category:
      QuestionStep(
        title: "¿Qué vas a cobrar?", message: "Es aparte de la renta y no cuenta para el puntaje.",
        actionTitle: actionTitle(step), canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { _ in
        Picker("Cobro", selection: $vm.category.onPick { categoryPicks += 1 }) {
          ForEach(ExtraCategory.allCases) { Text($0.label).tag(ExtraCategory?.some($0)) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .accessibilityIdentifier("extra.category")
      } footer: {
        ErrorText(message: vm.footerError(for: step))
      }
      .haptic(.selection, trigger: categoryPicks)
    case .label:
      QuestionStep(
        title: "¿Cómo se llama el cobro?", message: "Por ejemplo, Pintura o Llaves.",
        actionTitle: actionTitle(step), canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        TextField("Nombre del cobro", text: $vm.label, prompt: Text("Nombre corto"))
          .textInputAutocapitalization(.sentences)
          .focused(focus)
          .accessibilityIdentifier("extra.label")
      } footer: {
        FooterStack {
          ErrorText(message: vm.labelHint, identifier: "extra.labelHint")
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .amount:
      QuestionStep(
        title: "¿Cuánto es?", message: "En pesos.", actionTitle: actionTitle(step),
        canContinue: vm.canContinue(step), identifier: identifier(step), action: action
      ) { focus in
        HStack {
          Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
          TextField("Monto", text: $vm.amountText, prompt: Text("1500"))
            .keyboardType(.decimalPad)
            .focused(focus)
            .accessibilityIdentifier("extra.amount")
        }
      } footer: {
        FooterStack {
          ErrorText(message: vm.amountHint, identifier: "extra.amountHint")
          ErrorText(message: vm.footerError(for: step))
        }
      }
    case .dueDate:
      QuestionStep(
        title: "¿Para cuándo?", message: "Tiene 3 días de tolerancia, como la renta.",
        actionTitle: actionTitle(step), isLoading: vm.isSaving, canContinue: vm.canContinue(step),
        identifier: identifier(step), action: action
      ) { _ in
        DatePicker(
          "Fecha límite",
          selection: dateBinding,
          in: (MXDate.pickerDate(from: vm.earliestDueDate) ?? .distantPast)...(MXDate.pickerDate(from: vm.latestDueDate)
            ?? .distantFuture),
          displayedComponents: .date
        )
        .labelsHidden()
        .accessibilityIdentifier("extra.dueDate")
      } footer: {
        FooterStack {
          if let name = vm.name, let amount = vm.amountCentavos {
            HelpText("\(name) · \(Money.short(centavos: amount)) · \(vm.dueDateText)")
              .accessibilityIdentifier("extra.preview")
          }
          ErrorText(message: vm.footerError(for: step))
        }
      }
    }
  }

  private var dateBinding: Binding<Date> {
    Binding(
      get: { MXDate.pickerDate(from: vm.dueDate) ?? Date() },
      set: { vm.dueDate = MXDate.string(fromPicker: $0) })
  }

  private func save() {
    Task { if await vm.save() != nil { dismiss() } }
  }
}
