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
      .primaryActionStyle()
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

  /// A pushed form whose centered `ScreenHeader` names the screen: the bar keeps only the back
  /// button, and the title stays in the navigation stack for VoiceOver and the back menu.
  fileprivate func headerTitled(_ title: String) -> some View {
    navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar(removing: .title)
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
        ScreenHeader(title: "Entrar", message: "Con tu teléfono y tu PIN.")
      }
      .listRowBackground(Color.clear)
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
      } footer: {
        ErrorText(message: vm.errorMessage, identifier: "login.error")
      }
      .paletteRows()
      Section {
        Button {
          showForgotPin = true
        } label: {
          Text("¿Olvidaste tu PIN?").frame(maxWidth: .infinity)
        }
        .buttonFont()
      }
      .listRowBackground(Color.clear)
    }
    .paletteGroupedBackground()
    .scrollDismissesKeyboard(.interactively)
    .headerTitled("Entrar")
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
      Section {
        ScreenHeader(title: "Crear cuenta", message: "Entras con tu teléfono y un PIN. Sin SMS.")
      }
      .listRowBackground(Color.clear)
      Section {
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
      .paletteRows()
      Section {
        SecureField("PIN", text: $vm.pin, prompt: Text("Crea un PIN de 6 dígitos"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pin")
        SecureField("Confirma tu PIN", text: $vm.pinConfirmation, prompt: Text("Confirma tu PIN"))
          .keyboardType(.numberPad)
          .accessibilityIdentifier("signup.pinConfirmation")
      } footer: {
        VStack(alignment: .leading) {
          if vm.pinMismatch {
            ErrorText(message: "Los PIN no coinciden.", identifier: "signup.pinMismatch")
          }
          ErrorText(message: vm.errorMessage, identifier: "signup.error")
        }
      }
      .paletteRows()
    }
    .paletteGroupedBackground()
    .scrollDismissesKeyboard(.interactively)
    .headerTitled("Crear cuenta")
    .submitBar("Crear cuenta", isLoading: vm.isSubmitting, isEnabled: vm.canSubmit, identifier: "signup.submit") {
      Task {
        if let auth = await vm.submit() { model.didAuthenticate(auth) }
      }
    }
  }
}
