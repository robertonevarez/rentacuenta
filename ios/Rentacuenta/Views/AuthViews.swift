import RentacuentaCore
import SwiftUI

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      VStack(spacing: Spacing.sectionGap) {
        Spacer()
        VStack(spacing: Spacing.sectionGap) {
          Text("rentacuenta")
            .font(Typography.title)
            .accessibilityAddTraits(.isHeader)
          VStack(spacing: Spacing.stackRegular) {
            Text("Tu renta ya es tu historial crediticio.")
              .font(Typography.display)
            Text("Cobra con CoDi, directo a tu cuenta. El banco confirma cada pago.")
              .font(Typography.body)
              .foregroundStyle(Palette.inkSecondary)
          }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        if let notice = model.notice {
          Label(notice, systemImage: "info.circle")
            .font(Typography.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("welcome.notice")
        }
        Spacer()
        VStack(spacing: Spacing.buttonStackGap) {
          NavigationLink {
            LoginView(api: model.api)
          } label: {
            Text("Entrar").foregroundStyle(Palette.onInk)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("welcome.login")

          NavigationLink("Crear cuenta") {
            SignUpView(api: model.api)
          }
          .secondaryActionStyle()
          .accessibilityIdentifier("welcome.signup")

          if model.isDemo {
            Text("Modo demo: los datos se borran al cerrar la app.")
              .font(Typography.footnote)
              .foregroundStyle(Palette.inkSecondary)
              .multilineTextAlignment(.center)
          }
        }
      }
      .frame(maxWidth: .infinity)
      .scenePadding()
      .paletteBackground()
    }
  }
}

struct LoginView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: LoginViewModel
  @State private var showForgotPin = false

  enum Step: CaseIterable { case phone, pin }

  init(api: any RentacuentaAPI) {
    _vm = State(initialValue: LoginViewModel(api: api))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionFlow(steps: Step.allCases) { step, next in
      switch step {
      case .phone:
        QuestionStep(
          title: "Tu teléfono", message: "Con el que creaste tu cuenta.", actionTitle: "Continuar",
          canContinue: Phone.isValid(vm.phone), identifier: "login.phone.next", action: next
        ) { focus in
          TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused(focus)
            .accessibilityIdentifier("login.phone")
        }
      case .pin:
        QuestionStep(
          title: "Tu PIN", message: "Los 6 dígitos que elegiste.", actionTitle: "Entrar",
          isLoading: vm.isSubmitting, canContinue: vm.canSubmit, identifier: "login.submit", action: submit
        ) { focus in
          SecureField("PIN", text: $vm.pin, prompt: Text("PIN de 6 dígitos"))
            .keyboardType(.numberPad)
            .focused(focus)
            .accessibilityIdentifier("login.pin")
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.stackRegular) {
            ErrorText(message: vm.errorMessage, identifier: "login.error")
            Button("¿Olvidaste tu PIN?") { showForgotPin = true }
              .buttonFont()
              .accessibilityIdentifier("login.forgotPin")
          }
        }
      }
    }
    .alert("¿Olvidaste tu PIN?", isPresented: $showForgotPin) {
      Button("Entendido", role: .cancel) {}
    } message: {
      Text(Messages.forgotPin)
    }
  }

  private func submit() {
    Task {
      if let auth = await vm.submit() { model.didAuthenticate(auth) }
    }
  }
}

struct SignUpView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: SignUpViewModel

  enum Step: CaseIterable { case name, phone, pin, confirmPin }

  init(api: any RentacuentaAPI) {
    _vm = State(initialValue: SignUpViewModel(api: api))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionFlow(steps: Step.allCases) { step, next in
      switch step {
      case .name:
        QuestionStep(
          title: "¿Cómo te llamas?", message: "Tu nombre completo.", actionTitle: "Continuar",
          canContinue: vm.isNameValid, identifier: "signup.name.next", action: next
        ) { focus in
          TextField("Nombre", text: $vm.name, prompt: Text("Nombre y apellidos"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .focused(focus)
            .accessibilityIdentifier("signup.name")
        }
      case .phone:
        QuestionStep(
          title: "Tu teléfono", message: "Entras con tu teléfono y un PIN. Sin SMS.", actionTitle: "Continuar",
          canContinue: Phone.isValid(vm.phone), identifier: "signup.phone.next", action: next
        ) { focus in
          TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused(focus)
            .accessibilityIdentifier("signup.phone")
        }
      case .pin:
        QuestionStep(
          title: "Crea un PIN", message: "6 dígitos para entrar.", actionTitle: "Continuar",
          canContinue: PIN.isValid(vm.pin), identifier: "signup.pin.next", action: next
        ) { focus in
          SecureField("PIN", text: $vm.pin, prompt: Text("PIN de 6 dígitos"))
            .keyboardType(.numberPad)
            .focused(focus)
            .accessibilityIdentifier("signup.pin")
        }
      case .confirmPin:
        QuestionStep(
          title: "Confirma tu PIN", message: "Escríbelo otra vez.", actionTitle: "Crear cuenta",
          isLoading: vm.isSubmitting, canContinue: vm.canSubmit, identifier: "signup.submit", action: submit
        ) { focus in
          SecureField("Confirma tu PIN", text: $vm.pinConfirmation, prompt: Text("PIN de 6 dígitos"))
            .keyboardType(.numberPad)
            .focused(focus)
            .accessibilityIdentifier("signup.pinConfirmation")
        } footer: {
          VStack(alignment: .leading) {
            if vm.pinMismatch {
              ErrorText(message: "Los PIN no coinciden.", identifier: "signup.pinMismatch")
            }
            ErrorText(message: vm.errorMessage, identifier: "signup.error")
          }
        }
      }
    }
  }

  private func submit() {
    Task {
      if let auth = await vm.submit() { model.didAuthenticate(auth) }
    }
  }
}
