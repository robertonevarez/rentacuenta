import QuickLook
import RentacuentaCore
import SwiftUI

/// "Cobrar ahora" (landlord: a CoDi request to the tenant's celular, or a QR code to show) and
/// "Pagar renta" (tenant: a CoDi request to your own celular). A full sheet with a centered layout:
/// the same header in every phase (month, property, amount, the other person) and the phase's content
/// under it. The request is watched live until it is paid, expires or fails.
struct PaymentSheet: View {
  @State private var vm: PaymentSheetViewModel
  @State private var receiptURL: URL?
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, role: PaymentSheetViewModel.Role, target: PaymentTarget, fakePey: Bool) {
    _vm = State(initialValue: PaymentSheetViewModel(session: session, role: role, target: target, fakePey: fakePey))
  }

  var body: some View {
    NavigationStack {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        screen(vm.phase(at: context.date), now: context.date)
      }
      .navigationTitle(vm.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { CloseButton(identifier: "payment.close") { dismiss() } }
    }
    .tint(Palette.ink)
    .haptic(trigger: vm.attempt?.isPaid == true) { old, new in new && !old ? .money : nil }
    .submitHaptics(vm.outcomes)
    .quickLookPreview($receiptURL)
    .task { vm.start() }
    .onDisappear { vm.stop() }
    .accessibilityIdentifier("payment.sheet")
  }

  private func screen(_ phase: PaymentSheetViewModel.Phase, now: Date) -> some View {
    PaymentLayout {
      PaymentHeader(
        context: vm.contextLine, amount: vm.amountText, counterpart: vm.counterpartLine,
        accessibilityText: vm.headerAccessibilityLabel)
    } middle: {
      VStack(spacing: Spacing.sectionGap) {
        middle(phase, now: now)
        if let message = vm.errorMessage {
          ErrorText(message: message)
        }
      }
      .animation(.smooth, value: phase)
    }
    .bottomAction { actions(phase) }
    .onChange(of: phase) { _, new in
      if let text = vm.announcement(for: new) { AccessibilityNotification.Announcement(text).post() }
    }
  }

  @ViewBuilder
  private func middle(_ phase: PaymentSheetViewModel.Phase, now: Date) -> some View {
    switch phase {
    case .ready:
      if let question = vm.question {
        PaymentChoices(label: question) {
          PaymentChoice(
            icon: .smartphone, title: vm.title(for: .push), detail: vm.pushChoiceDetail, identifier: "payment.push"
          ) { Task { await vm.send(.push) } }
          PaymentChoice(
            icon: .qrCode, title: vm.title(for: .qr), detail: vm.qrChoiceDetail, identifier: "payment.qr.choice"
          ) { Task { await vm.send(.qr) } }
        }
      } else {
        PaymentMessage(title: vm.payPrompt)
      }
    case .sending:
      ProgressLine(text: vm.headline(for: phase))
    case .pending:
      VStack(spacing: Spacing.sectionGap) {
        if let qr = vm.qrString {
          QRCodeImage(payload: qr)
        } else {
          PaymentMark(kind: .waiting(vm.method == .qr ? .qrCode : .smartphone))
        }
        PaymentMessage(title: vm.headline(for: phase), detail: vm.detail(for: phase))
          .accessibilityIdentifier("payment.pending")
        VStack(spacing: Spacing.stackRegular) {
          PaymentWaitingNote(countdown: vm.countdownText(at: now), note: vm.waitingNote)
          if vm.canSimulate(at: now) {
            Button("Simular pago (prueba)") { Task { await vm.simulate() } }
              .font(Typography.eyebrow)
              .foregroundStyle(Palette.inkSecondary)
              .disabled(vm.isSimulating)
              .accessibilityIdentifier("payment.simulate")
          }
        }
      }
    case .paid:
      VStack(spacing: Spacing.sectionGap) {
        PaymentMark(kind: .paid)
        PaymentMessage(title: vm.headline(for: phase), detail: vm.detail(for: phase), isSerif: true)
          .accessibilityIdentifier("payment.paid")
      }
    case .expired:
      PaymentMessage(title: vm.headline(for: phase), detail: vm.detail(for: phase), isSerif: true)
        .accessibilityIdentifier("payment.expired")
    case .failed(let message):
      ErrorText(message: message, identifier: "payment.failed")
    }
  }

  @ViewBuilder
  private func actions(_ phase: PaymentSheetViewModel.Phase) -> some View {
    switch phase {
    case .ready where vm.role == .pay:
      Button { Task { await vm.send() } } label: {
        Text("Enviar a mi celular").foregroundStyle(Palette.onPrimary)
      }
      .primaryActionStyle()
      .accessibilityIdentifier("payment.send")
    case .paid:
      VStack(spacing: Spacing.buttonStackGap) {
        Button { dismiss() } label: { Text("Listo").foregroundStyle(Palette.onPrimary) }
          .primaryActionStyle()
          .accessibilityIdentifier("payment.done")
        Button(vm.isLoadingReceipt ? "Preparando recibo…" : "Ver recibo") { showReceipt() }
          .secondaryActionStyle()
          .disabled(vm.isLoadingReceipt)
          .accessibilityIdentifier("payment.receipt")
      }
    case .expired, .failed:
      VStack(spacing: Spacing.buttonStackGap) {
        Button { Task { await vm.retry() } } label: {
          Text(vm.retryTitle(for: phase)).foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("payment.retry")
        if let other = vm.alternative(for: phase) {
          Button(vm.title(for: other)) { Task { await vm.switchMethod() } }
            .secondaryActionStyle()
            .accessibilityIdentifier("payment.switch")
        }
      }
      .disabled(vm.isSending)
    default:
      EmptyView()
    }
  }

  /// The same receipt PDF as a paid month in the rental, previewed with Quick Look over the sheet.
  private func showReceipt() {
    Task {
      guard let receipt = await vm.receipt() else { return }
      receiptURL = try? ReceiptPDF.write(receipt)
    }
  }
}
