import RentacuentaCore
import SwiftUI

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      VStack(spacing: 20) {
        Spacer()
        Image(systemName: "house.fill")
          .font(.system(size: 64))
          .foregroundStyle(.tint)
          .accessibilityHidden(true)
        Text("rentacuenta")
          .font(.largeTitle.bold())
        Text("Tu renta ya es tu historial crediticio.")
          .font(.title3)
          .multilineTextAlignment(.center)
          .foregroundStyle(.secondary)
        if let notice = model.notice {
          Label(notice, systemImage: "info.circle")
            .font(.subheadline)
            .padding()
            .frame(maxWidth: .infinity)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("welcome.notice")
        }
        Spacer()
        NavigationLink {
          LoginView(api: model.api)
        } label: {
          Text("Entrar").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .accessibilityIdentifier("welcome.login")

        NavigationLink {
          SignUpView(api: model.api)
        } label: {
          Text("Crear cuenta").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityIdentifier("welcome.signup")

        if model.isDemo {
          Text("Modo demo: los datos se borran al cerrar la app.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .padding(24)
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
    Form {
      Section {
        TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
          .keyboardType(.numberPad)
          .textContentType(.telephoneNumber)
          .focused($focus, equals: .phone)
          .accessibilityIdentifier("login.phone")
        SecureField("PIN", text: $vm.pin, prompt: Text("PIN de 6 dígitos"))
          .keyboardType(.numberPad)
          .focused($focus, equals: .pin)
          .accessibilityIdentifier("login.pin")
      } header: {
        Text("Tu teléfono y tu PIN")
      } footer: {
        ErrorText(message: vm.errorMessage, identifier: "login.error")
      }
      Section {
        Button("¿Olvidaste tu PIN?") { showForgotPin = true }
          .frame(minHeight: 44)
      }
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
    Form {
      Section("Tus datos") {
        TextField("Nombre", text: $vm.name, prompt: Text("Tu nombre completo"))
          .textContentType(.name)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .accessibilityIdentifier("signup.name")
        TextField("Teléfono", text: $vm.phone, prompt: Text("Teléfono a 10 dígitos"))
          .keyboardType(.numberPad)
          .textContentType(.telephoneNumber)
          .accessibilityIdentifier("signup.phone")
      }
      Section {
        SecureField("PIN", text: $vm.pin, prompt: Text("Crea un PIN de 6 dígitos"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pin")
        SecureField("Confirma tu PIN", text: $vm.pinConfirmation, prompt: Text("Escríbelo otra vez"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pinConfirmation")
      } header: {
        Text("Tu PIN")
      } footer: {
        VStack(alignment: .leading, spacing: 8) {
          if vm.pinMismatch {
            ErrorText(message: "Los PIN no coinciden.", identifier: "signup.pinMismatch")
          }
          ErrorText(message: vm.errorMessage, identifier: "signup.error")
          Text("Entrarás con tu teléfono y este PIN. No te enviamos SMS.")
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
