import RentacuentaCore
import SwiftUI

/// Stays on screen the whole time the app is on the demo backend.
struct DemoBanner: View {
  var body: some View {
    Text("Demo · sin dinero real")
      .font(Typography.footnote)
      .foregroundStyle(Palette.inkSecondary)
      .frame(maxWidth: .infinity)
      .background(.bar)
      .accessibilityIdentifier("demo.banner")
  }
}

/// The demo before signing in: the account picker, with a way back to the real app.
struct DemoEntryView: View {
  @Environment(BackendSwitcher.self) private var switcher
  @State private var demo: DemoSignInViewModel

  init(api: any RentacuentaAPI) {
    _demo = State(initialValue: DemoSignInViewModel(api: api))
  }

  var body: some View {
    NavigationStack {
      Group {
        if let accounts = demo.accounts {
          if accounts.isEmpty {
            EmptyState(title: "La demo no está disponible", message: "Revisa tu conexión e inténtalo más tarde.",
              identifier: "demo.unavailable") {}
          } else {
            DemoAccountsView(demo: demo, accounts: accounts)
          }
        } else {
          LoadingState()
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Salir de la demo") { switcher.leaveDemo() }
            .buttonFont()
            .accessibilityIdentifier("demo.leave")
        }
      }
    }
    .task { await demo.watch() }
  }
}

struct WelcomeView: View {
  @Environment(AppModel.self) private var model
  @Environment(BackendSwitcher.self) private var switcher
  @State private var demo: DemoSignInViewModel

  init(api: any RentacuentaAPI) {
    _demo = State(initialValue: DemoSignInViewModel(api: api))
  }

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
            PhoneSignInView(api: model.api, usesInviteCodes: model.usesInviteCodes)
          } label: {
            Text("Empezar").foregroundStyle(Palette.onPrimary)
          }
          .primaryActionStyle()
          .accessibilityIdentifier("welcome.start")

          // After a forced sign-out the notice says "Vuelve a iniciar sesión", which names this button.
          NavigationLink {
            SignInView(demo: demo)
          } label: {
            Text("Iniciar sesión").foregroundStyle(Palette.ink)
          }
          .secondaryActionStyle()
          .accessibilityIdentifier("welcome.signIn")

          Text(
            model.usesInviteCodes
              ? "Por ahora, solo con invitación." : "Entra con tu celular. Sin contraseñas."
          )
          .font(Typography.footnote)
          .foregroundStyle(Palette.inkSecondary)
          .multilineTextAlignment(.center)

          if switcher.hasDemo {
            Divider()
            Button {
              switcher.enterDemo()
            } label: {
              Text("Explorar la demo (sin dinero real)").foregroundStyle(Palette.ink)
            }
            .secondaryActionStyle()
            .accessibilityIdentifier("welcome.demo")
          }
        }
      }
      .frame(maxWidth: .infinity)
      .scenePadding()
      .background(alignment: .top) { WelcomeBackdrop().ignoresSafeArea() }
      .canvasBackground()
    }
    // Loaded with the welcome screen, so "Iniciar sesión" knows at once whether to list accounts.
    .task { await demo.watch() }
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

/// "Iniciar sesión": the demo accounts while the backend lists them (static SMS only), otherwise the
/// phone flow in sign-in mode.
struct SignInView: View {
  @Environment(AppModel.self) private var model
  let demo: DemoSignInViewModel

  var body: some View {
    if let accounts = demo.accounts {
      if accounts.isEmpty {
        PhoneSignInView(api: model.api, mode: .signIn, usesInviteCodes: model.usesInviteCodes)
      } else {
        DemoAccountsView(demo: demo, accounts: accounts)
      }
    } else {
      LoadingState()
    }
  }
}

/// "¿Con qué cuenta entras?": one tap signs a demo account in; "Otro celular" opens the phone flow.
struct DemoAccountsView: View {
  @Environment(AppModel.self) private var model
  @Environment(BackendSwitcher.self) private var switcher
  let demo: DemoSignInViewModel
  let accounts: [DemoAccount]
  @State private var phoneFlow: PhoneFlowRoute?

  private let title = "¿Con qué cuenta entras?"

  struct PhoneFlowRoute: Hashable {
    let mode: PhoneSignInViewModel.Mode
    let phone: String
  }

  var body: some View {
    List {
      Section {
        ScreenHeader(title: title, message: "Elige una cuenta de la demo.")
          .canvasBlock()
      }
      CanvasSection {
        ForEach(accounts) { account in
          Button {
            signIn(account)
          } label: {
            AccountRow(
              name: account.name, detail: account.detail, phone: Phone.display(account.phone),
              isWorking: demo.workingPhone == account.phone)
          }
          .disabled(demo.isWorking)
          .canvasRows()
          .accessibilityIdentifier("signin.account.\(account.phone)")
        }
        // The demo is only its seeded accounts: no SMS exists to sign in another celular.
        if switcher.mode == .production {
          NavigationLink {
            PhoneSignInView(api: model.api, mode: .signIn)
          } label: {
            ChoiceRow(icon: .smartphone, title: "Otro celular", detail: "Te mandamos un código por SMS.")
          }
          .navigationLinkIndicatorVisibility(.hidden)
          .disabled(demo.isWorking)
          .canvasRows()
          .accessibilityIdentifier("signin.otherPhone")
        }
      } footer: {
        ErrorText(message: demo.errorMessage, identifier: "signin.accounts.error")
      }
    }
    .canvasList()
    .submitHaptics(demo.outcomes, confirms: false)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(removing: .title)
    .navigationDestination(item: $phoneFlow) { route in
      PhoneSignInView(api: model.api, mode: route.mode, phone: route.phone)
    }
  }

  private func signIn(_ account: DemoAccount) {
    Task {
      switch await demo.signIn(account) {
      case .signedIn(let auth)?: model.didAuthenticate(auth)
      case .phoneFlow(let mode, let phone)?: phoneFlow = PhoneFlowRoute(mode: mode, phone: phone)
      case nil: break
      }
    }
  }
}

/// Phone, SMS code, and a name only when the phone is new. "Empezar" (`.start`) runs it for new and
/// returning people; "Iniciar sesión" (`.signIn`) stops at the phone step for a celular without an
/// account and turns its action into "Crear cuenta", which opens Empezar with that celular.
struct PhoneSignInView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: PhoneSignInViewModel
  @State private var isCreatingAccount = false
  private let api: any RentacuentaAPI
  private let usesInviteCodes: Bool

  enum Step: CaseIterable { case phone, code, name }

  init(api: any RentacuentaAPI, mode: PhoneSignInViewModel.Mode = .start, phone: String = "", usesInviteCodes: Bool = false) {
    self.api = api
    self.usesInviteCodes = usesInviteCodes
    _vm = State(
      initialValue: PhoneSignInViewModel(api: api, mode: mode, phone: phone, usesInviteCodes: usesInviteCodes))
  }
  var body: some View {
    @Bindable var vm = vm
    QuestionFlow(steps: Step.allCases) { step, next in
      switch step {
      case .phone:
        QuestionStep(
          title: "¿Cuál es tu celular?",
          message: usesInviteCodes
            ? "Solo con invitación. Usa el celular que registramos." : "Te mandamos un código por SMS para entrar.",
          actionTitle: vm.hasNoAccount ? "Crear cuenta" : usesInviteCodes ? "Continuar" : "Enviar código", isLoading: vm.isWorking,
          canContinue: vm.hasNoAccount || vm.canRequestCode, identifier: "signin.phone.next",
          action: { if vm.hasNoAccount { isCreatingAccount = true } else { requestCode(then: next) } }
        ) { focus in
          TextField("Celular", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused(focus)
            .accessibilityIdentifier("signin.phone")
        } footer: {
          FooterStack {
            if let noAccount = vm.noAccountMessage { HelpText(noAccount).accessibilityIdentifier("signin.noAccount") }
            ErrorText(message: vm.phoneHint, identifier: "signin.phoneHint")
            ErrorText(message: vm.errorMessage, identifier: "signin.error")
          }
        }
        .onAppear { vm.clearError() }
        .submitHapticsWhileVisible(vm.outcomes, confirms: false)
        .navigationDestination(isPresented: $isCreatingAccount) {
          PhoneSignInView(api: api, mode: .start, phone: vm.phone, usesInviteCodes: usesInviteCodes)
        }
      case .code:
        QuestionStep(
          title: usesInviteCodes ? "¿Cuál es tu código de invitación?" : "¿Cuál es el código?",
          message: usesInviteCodes
            ? "Los 6 dígitos que te dimos para el \(Phone.display(vm.phone)). Sin invitación, explora la demo."
            : "Te lo mandamos por SMS al \(Phone.display(vm.phone)).",
          actionTitle: vm.isNewUser ? "Continuar" : "Entrar", isLoading: vm.isWorking, canContinue: vm.canVerify,
          identifier: "signin.code.next", action: { verify(then: next) }
        ) { focus in
          TextField("Código", text: $vm.code, prompt: Text("Código de 6 dígitos"))
            .keyboardType(.numberPad)
            .textContentType(usesInviteCodes ? nil : .oneTimeCode)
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
        .submitHapticsWhileVisible(vm.outcomes, confirms: false)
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
        .submitHapticsWhileVisible(vm.outcomes, confirms: false)
      }
    }
  }

  private func resendTitle(at date: Date) -> String {
    if usesInviteCodes { return "Intentar de nuevo" }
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
