import RentacuentaCore
import SwiftUI

/// "Activa los avisos": shown once after sign-in, on Inicio, while iOS has not asked yet, and from
/// Cuenta's "Avisos" row. A centered intro with "Activar avisos" (the system prompt, then the device
/// token is registered) and "Ahora no".
struct AvisosSheet: View {
  let message: String
  @Environment(\.dismiss) private var dismiss
  @State private var isEnabling = false

  var body: some View {
    NavigationStack {
      PaymentLayout {
        EmptyView()
      } middle: {
        FeatureIntro(icon: .bell, title: Avisos.title, message: message)
      }
      .toolbar { CloseButton(identifier: "avisos.close") { dismiss() } }
      .bottomAction {
        VStack(spacing: Spacing.buttonStackGap) {
          Button { enable() } label: {
            PrimaryButtonLabel(title: Avisos.enableTitle, isLoading: isEnabling)
          }
          .primaryActionStyle()
          .disabled(isEnabling)
          .accessibilityIdentifier("avisos.enable")
          Button(Avisos.laterTitle) { dismiss() }
            .secondaryActionStyle()
            .disabled(isEnabling)
            .accessibilityIdentifier("avisos.later")
        }
      }
    }
    .tint(Palette.ink)
    .accessibilityIdentifier("avisos.sheet")
  }

  private func enable() {
    isEnabling = true
    Task {
      await PushCenter.shared.requestAuthorization()
      dismiss()
    }
  }
}
