import RentacuentaCore
import SwiftUI

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      VStack(spacing: Spacing.sectionGap) {
        Spacer()
        headline
        if let notice = model.notice {
          Label {
            Text(notice)
          } icon: {
            IconImage(.info, size: Spacing.iconXSmall, relativeTo: .footnote)
          }
            .font(Typography.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("welcome.notice")
        }
        Spacer()
        VStack(spacing: Spacing.buttonStackGap) {
          NavigationLink {
            PhoneSignInView(api: model.api)
          } label: {
            // After "Tu sesión terminó. Vuelve a entrar." the button says what the notice asks for.
            Text(model.notice == nil ? "Empezar" : "Entrar").foregroundStyle(Palette.onInk)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("welcome.start")

          Text("Entra con tu celular. Sin contraseñas.")
            .font(Typography.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center)
        }
      }
      .frame(maxWidth: .infinity)
      .scenePadding()
      .background(alignment: .top) { WelcomeBackdrop().ignoresSafeArea() }
      .canvasBackground()
    }
  }

  private var headline: some View {
    VStack(spacing: Spacing.sectionGap) {
      Text("rentacuenta")
        .serifFont(Typography.title)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: Spacing.stackRegular) {
        Text("Tu renta ya es tu historial crediticio.")
          .serifFont(Typography.display)
        Text("Cobra o paga la renta con CoDi, directo a la cuenta. El banco confirma cada pago.")
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// One flow for new and returning people: phone, SMS code, and a name only when the phone is new.
struct PhoneSignInView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: PhoneSignInViewModel

  enum Step: CaseIterable { case phone, code, name }

  init(api: any RentacuentaAPI) {
    _vm = State(initialValue: PhoneSignInViewModel(api: api))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionFlow(steps: Step.allCases) { step, next in
      switch step {
      case .phone:
        QuestionStep(
          title: "¿Cuál es tu celular?", message: "Te mandamos un código por SMS para entrar.",
          actionTitle: "Enviar código", isLoading: vm.isWorking, canContinue: vm.canRequestCode,
          identifier: "signin.phone.next", action: { requestCode(then: next) }
        ) { focus in
          TextField("Celular", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused(focus)
            .accessibilityIdentifier("signin.phone")
        } footer: {
          FooterStack {
            ErrorText(message: vm.phoneHint, identifier: "signin.phoneHint")
            ErrorText(message: vm.errorMessage, identifier: "signin.error")
          }
        }
        .onAppear { vm.clearError() }
      case .code:
        QuestionStep(
          title: "¿Cuál es el código?", message: "Te lo mandamos por SMS al \(Phone.display(vm.phone)).",
          actionTitle: vm.isNewUser ? "Continuar" : "Entrar", isLoading: vm.isWorking, canContinue: vm.canVerify,
          identifier: "signin.code.next", action: { verify(then: next) }
        ) { focus in
          TextField("Código", text: $vm.code, prompt: Text("Código de 6 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .monospacedDigit()
            .focused(focus)
            .accessibilityIdentifier("signin.code")
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.stackRegular) {
            ErrorText(message: vm.errorMessage, identifier: "signin.error")
            if let notice = vm.notice { HelpText(notice).accessibilityIdentifier("signin.notice") }
            TimelineView(.periodic(from: .now, by: 1)) { context in
              Button(resendTitle(at: context.date)) {
                Task { _ = await vm.requestCode() }
              }
              .buttonFont()
              .disabled(!vm.canResend(at: context.date))
              .accessibilityIdentifier("signin.resend")
            }
          }
        }
        .onAppear { vm.clearError() }
        .onChange(of: vm.code) { _, code in
          if SMSCode.isValid(code) { verify(then: next) }
        }
      case .name:
        QuestionStep(
          title: "¿Cómo te llamas?", message: "Así aparecerá en tus recibos.",
          actionTitle: "Crear cuenta", isLoading: vm.isWorking, canContinue: vm.canCompleteSignUp,
          identifier: "signin.submit", action: completeSignUp
        ) { focus in
          TextField("Nombre", text: $vm.name, prompt: Text("Nombre y apellidos"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .focused(focus)
            .accessibilityIdentifier("signin.name")
        } footer: {
          FooterStack {
            ErrorText(message: vm.nameHint, identifier: "signin.nameHint")
            ErrorText(message: vm.errorMessage, identifier: "signin.error")
          }
        }
      }
    }
  }

  private func resendTitle(at date: Date) -> String {
    guard let availableAt = vm.resendAvailableAt, availableAt > date else { return "Reenviar código" }
    return "Reenviar código en \(Int(availableAt.timeIntervalSince(date).rounded(.up))) s"
  }

  private func requestCode(then next: @escaping () -> Void) {
    Task { if await vm.requestCode() { next() } }
  }

  private func verify(then next: @escaping () -> Void) {
    Task {
      switch await vm.verify() {
      case .signedIn(let auth): model.didAuthenticate(auth)
      case .needsName: next()
      case nil: break
      }
    }
  }

  private func completeSignUp() {
    Task {
      if let auth = await vm.completeSignUp() { model.didAuthenticate(auth) }
    }
  }
}
