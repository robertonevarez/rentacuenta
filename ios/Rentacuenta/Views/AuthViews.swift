import RentacuentaCore
import SwiftUI

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: Spacing.sectionGap) {
        Text("rentacuenta")
          .font(Typography.title)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        VStack(alignment: .leading, spacing: Spacing.stackRegular) {
          Text("Tu renta ya es tu historial crediticio.")
            .font(Typography.display)
          Text("Cobra la renta con CoDi directo a tu cuenta. Cada pago queda confirmado por el banco.")
            .font(Typography.body)
            .foregroundStyle(Palette.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        if let notice = model.notice {
          Label(notice, systemImage: "info.circle")
            .font(Typography.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .accessibilityIdentifier("welcome.notice")
        }
        Spacer()
        VStack(spacing: Spacing.buttonStackGap) {
          NavigationLink {
            LoginView(api: model.api)
          } label: {
            Text("Entrar").foregroundStyle(Palette.onInk)
          }
          .buttonStyle(.glassProminent)
          .accessibilityIdentifier("welcome.login")

          NavigationLink("Crear cuenta") {
            SignUpView(api: model.api)
          }
          .buttonStyle(.glass)
          .accessibilityIdentifier("welcome.signup")

          if model.isDemo {
            Text("Modo demo: los datos se borran al cerrar la app.")
              .font(Typography.footnote)
              .foregroundStyle(Palette.inkSecondary)
              .multilineTextAlignment(.center)
          }
        }
        .controlSize(.large)
        .buttonSizing(.flexible)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .scenePadding()
      .warmBackground()
    }
  }
}
/// The form's main action in a bar under the scrolling content. The bar sits on the system's
/// scroll edge effect and rises with the keyboard.
private struct SubmitBar: ViewModifier {
  let title: String
  let isLoading: Bool
  let isEnabled: Bool
  let identifier: String
  let action: () -> Void

  func body(content: Content) -> some View {
    content.safeAreaBar(edge: .bottom) {
      Button(action: action) {
        ZStack {
          Text(title).opacity(isLoading ? 0 : 1)
          if isLoading { ProgressView().tint(Palette.onInk) }
        }
        .foregroundStyle(Palette.onInk)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
      .buttonSizing(.flexible)
      .disabled(!isEnabled || isLoading)
      .accessibilityIdentifier(identifier)
      .scenePadding()
    }
  }
}

extension View {
  fileprivate func submitBar(
    _ title: String, isLoading: Bool, isEnabled: Bool, identifier: String, action: @escaping () -> Void
  ) -> some View {
    modifier(SubmitBar(title: title, isLoading: isLoading, isEnabled: isEnabled, identifier: identifier, action: action))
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
      .warmRows()
      Section {
        Button("¿Olvidaste tu PIN?") { showForgotPin = true }
      }
      .warmRows()
    }
    .warmGroupedBackground()
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle("Entrar")
    .navigationBarTitleDisplayMode(.large)
    .submitBar("Entrar", isLoading: vm.isSubmitting, isEnabled: vm.canSubmit, identifier: "login.submit") {
      submit()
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
      .warmRows()
      Section {
        SecureField("PIN", text: $vm.pin, prompt: Text("Crea un PIN de 6 dígitos"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pin")
        SecureField("Confirma tu PIN", text: $vm.pinConfirmation, prompt: Text("Confirma tu PIN"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pinConfirmation")
      } header: {
        Text("Tu PIN")
      } footer: {
        VStack(alignment: .leading) {
          if vm.pinMismatch {
            ErrorText(message: "Los PIN no coinciden.", identifier: "signup.pinMismatch")
          }
          ErrorText(message: vm.errorMessage, identifier: "signup.error")
          Text("Entrarás con tu teléfono y este PIN. No te enviamos SMS.")
        }
      }
      .warmRows()
    }
    .warmGroupedBackground()
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle("Crear cuenta")
    .navigationBarTitleDisplayMode(.large)
    .submitBar("Crear cuenta", isLoading: vm.isSubmitting, isEnabled: vm.canSubmit, identifier: "signup.submit") {
      Task {
        if let auth = await vm.submit() { model.didAuthenticate(auth) }
      }
    }
  }
}
