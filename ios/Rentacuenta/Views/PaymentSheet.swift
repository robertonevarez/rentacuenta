import RentacuentaCore
import SwiftUI

/// "Cobrar ahora" (landlord: a CoDi request to the tenant's celular, or a QR code to show) and
/// "Pagar" (tenant: a CoDi request to your own celular). Half height, so the room can watch the row
/// turn green behind it. The request is watched live until it is paid, expires or fails.
struct PaymentSheet: View {
  @State private var vm: PaymentSheetViewModel
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, role: PaymentSheetViewModel.Role, target: PaymentTarget, fakePey: Bool) {
    _vm = State(initialValue: PaymentSheetViewModel(session: session, role: role, target: target, fakePey: fakePey))
  }

  var body: some View {
    NavigationStack {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        screen(vm.phase(at: context.date), now: context.date)
      }
      .toolbar { CloseButton(identifier: "payment.close") { dismiss() } }
    }
    .tint(Palette.ink)
    .presentationDetents([.medium])
    .sensoryFeedback(trigger: vm.attempt?.isPaid == true) { old, new in new && !old ? .success : nil }
    .task { vm.start() }
    .onDisappear { vm.stop() }
    .accessibilityIdentifier("payment.sheet")
  }

  private var monthLine: String {
    "\(vm.target.name) · \(MXDate.monthTitle(vm.target.period))"
  }

  private func screen(_ phase: PaymentSheetViewModel.Phase, now: Date) -> some View {
    List {
      switch phase {
      case .ready:
        Section { PaymentStatusBlock(amount: vm.amountText, detail: monthLine).canvasBlock() }
        if vm.role == .collect { choices } else { payHelp }
      case .sending:
        Section { ProgressLine(text: vm.headline(for: phase)).canvasBlock() }
      case .pending:
        if let qr = vm.qrString {
          Section { QRCodeImage(payload: qr).canvasBlock() }
        }
        Section {
          PaymentStatusBlock(
            amount: vm.amountText, title: vm.headline(for: phase), detail: vm.countdownText(at: now),
            compact: vm.qrString != nil
          )
          .accessibilityIdentifier("payment.pending")
          .canvasBlock()
        }
      case .paid:
        Section {
          PaymentStatusBlock(amount: vm.amountText, detail: vm.detail(for: phase), isPaid: true)
            .accessibilityIdentifier("payment.paid")
            .canvasBlock()
        }
      case .expired:
        Section {
          PaymentStatusBlock(amount: vm.amountText, title: vm.headline(for: phase), detail: vm.detail(for: phase))
            .accessibilityIdentifier("payment.expired")
            .canvasBlock()
        }
      case .failed(let message):
        Section { ErrorText(message: message, identifier: "payment.failed").canvasBlock() }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    .navigationTitle(phase == .ready ? vm.question : "")
    .navigationBarTitleDisplayMode(.inline)
    .bottomAction { actions(phase, now: now) }
    .animation(.smooth, value: phase)
  }

  private var choices: some View {
    Section {
      ChoiceButton(
        icon: .smartphone, title: "Enviar a su celular", detail: pushDetail, identifier: "payment.push"
      ) { Task { await vm.send(.push) } }
      ChoiceButton(
        icon: .qrCode, title: "Mostrar código QR", detail: "Lo escanea aquí con la app de su banco.",
        identifier: "payment.qr.choice"
      ) { Task { await vm.send(.qr) } }
    }
  }

  private var pushDetail: String {
    vm.target.phone.isEmpty
      ? "Le llega una solicitud de CoDi a su celular."
      : "Le llega una solicitud de CoDi al \(Phone.display(vm.target.phone))."
  }

  private var payHelp: some View {
    Section {
      HelpText(
        vm.target.phone.isEmpty
          ? "Te llega una solicitud de CoDi a tu celular y la apruebas en la app de tu banco."
          : "Te llega una solicitud de CoDi al \(Phone.display(vm.target.phone)) y la apruebas en la app de tu banco."
      )
      .canvasBlock()
    }
  }

  @ViewBuilder
  private func actions(_ phase: PaymentSheetViewModel.Phase, now: Date) -> some View {
    switch phase {
    case .ready where vm.role == .pay:
      Button { Task { await vm.send() } } label: {
        Text("Enviar a mi celular").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .accessibilityIdentifier("payment.send")
    case .pending where vm.canSimulate(at: now):
      Button("Simular pago") { Task { await vm.simulate() } }
        .secondaryActionStyle()
        .disabled(vm.isSimulating)
        .accessibilityIdentifier("payment.simulate")
    case .paid:
      Button { dismiss() } label: { Text("Listo").foregroundStyle(Palette.onInk) }
        .primaryActionStyle()
        .accessibilityIdentifier("payment.done")
    case .expired:
      Button { Task { await vm.retry() } } label: { Text(vm.retryTitle).foregroundStyle(Palette.onInk) }
        .primaryActionStyle()
        .accessibilityIdentifier("payment.retry")
    case .failed:
      Button {
        if vm.role == .collect { vm.reset() } else { Task { await vm.retry() } }
      } label: {
        Text("Intentar de nuevo").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .accessibilityIdentifier("payment.retry")
    default:
      EmptyView()
    }
  }
}
