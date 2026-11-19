import RentacuentaCore
import SwiftUI

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      VStack(spacing: Spacing.sectionGap) {
        Spacer()
        VStack(spacing: Spacing.sectionGap) {
          Image(systemName: "house.fill")
            .font(Typography.welcomeSymbol)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
          VStack(spacing: Spacing.stackRegular) {
            Text("rentacuenta")
              .font(Typography.display)
            Text("Tu renta ya es tu historial crediticio.")
              .font(Typography.body)
              .foregroundStyle(.secondary)
          }
          .multilineTextAlignment(.center)
        }
        if let notice = model.notice {
          InfoBox(notice, systemImage: "info.circle")
            .accessibilityIdentifier("welcome.notice")
        }
        Spacer()
        VStack(spacing: Spacing.buttonStackGap) {
          NavigationLink("Entrar") {
            LoginView(api: model.api)
          }
          .buttonStyle(.primary)
          .accessibilityIdentifier("welcome.login")

          NavigationLink("Crear cuenta") {
            SignUpView(api: model.api)
          }
          .buttonStyle(.secondary)
          .accessibilityIdentifier("welcome.signup")

          if model.isDemo {
            FieldHelp("Modo demo: los datos se borran al cerrar la app.")
              .multilineTextAlignment(.center)
          }
        }
      }
      .padding(.horizontal, Spacing.screenMargin)
      .padding(.bottom, Spacing.sectionGap)
      .frame(maxWidth: .infinity)
      .background(Color(.systemGroupedBackground))
    }
  }
}

struct LoginView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: LoginViewModel
  @State private var showForgotPin = false
  @FocusState private var focus: Field?

  enum Field { case phone, pin }

  init(api: any RentacuentaAPI) {
    _vm = State(initialValue: LoginViewModel(api: api))
  }

  var body: some View {
    @Bindable var vm = vm
    ScreenContainer {
      FormSection("Tu teléfono y tu PIN") {
        FormField("Teléfono") {
          TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused($focus, equals: .phone)
            .accessibilityIdentifier("login.phone")
        }
        FormField("PIN") {
          SecureField("PIN", text: $vm.pin, prompt: Text("PIN de 6 dígitos"))
            .keyboardType(.numberPad)
            .focused($focus, equals: .pin)
            .accessibilityIdentifier("login.pin")
        } footer: {
          ErrorText(message: vm.errorMessage, identifier: "login.error")
        }
      }
      Button("¿Olvidaste tu PIN?") { showForgotPin = true }
        .frame(minHeight: Size.minTapTarget)
    }
    .navigationTitle("Entrar")
    .safeAreaInset(edge: .bottom) {
      PrimaryActionButton(title: "Entrar", isLoading: vm.isSubmitting, isEnabled: vm.canSubmit, identifier: "login.submit") {
        submit()
      }
    }
    .onAppear { focus = .phone }
    .onChange(of: vm.phone) { _, phone in
      if phone.count == Phone.length, focus == .phone { focus = .pin }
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

  init(api: any RentacuentaAPI) {
    _vm = State(initialValue: SignUpViewModel(api: api))
  }

  var body: some View {
    @Bindable var vm = vm
    ScreenContainer {
      FormSection("Tus datos") {
        FormField("Nombre") {
          TextField("Nombre", text: $vm.name, prompt: Text("Tu nombre completo"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .accessibilityIdentifier("signup.name")
        }
        FormField("Teléfono") {
          TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .accessibilityIdentifier("signup.phone")
        }
      }
      FormSection("Tu PIN") {
        FormField("PIN") {
          SecureField("PIN", text: $vm.pin, prompt: Text("Crea un PIN de 6 dígitos"))
            .keyboardType(.numberPad)
            .accessibilityIdentifier("signup.pin")
        }
        FormField("Confirma tu PIN") {
          SecureField("Confirma tu PIN", text: $vm.pinConfirmation, prompt: Text("Escríbelo otra vez"))
            .keyboardType(.numberPad)
            .accessibilityIdentifier("signup.pinConfirmation")
        } footer: {
          if vm.pinMismatch {
            ErrorText(message: "Los PIN no coinciden.", identifier: "signup.pinMismatch")
          }
          ErrorText(message: vm.errorMessage, identifier: "signup.error")
          FieldHelp("Entrarás con tu teléfono y este PIN. No te enviamos SMS.")
        }
      }
    }
    .navigationTitle("Crear cuenta")
    .safeAreaInset(edge: .bottom) {
      PrimaryActionButton(
        title: "Crear cuenta", isLoading: vm.isSubmitting, isEnabled: vm.canSubmit, identifier: "signup.submit"
      ) {
        Task {
          if let auth = await vm.submit() { model.didAuthenticate(auth) }
        }
      }
    }
  }
}
