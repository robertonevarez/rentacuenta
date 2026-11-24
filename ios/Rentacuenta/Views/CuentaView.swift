import RentacuentaCore
import SwiftUI

/// The Cuenta tab: who is signed in, the CLABE (only for someone who collects rent) and logout.
struct CuentaView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var accounts: AccountsViewModel
  @State private var confirmLogout = false
  @State private var addsClabe = false
  @State private var invitesLandlord = false
  @State private var avisosStatus: PushAuthorization?
  @State private var showsAvisos = false
  /// The list is on screen (not behind "Invitaciones enviadas" or on another tab).
  @State private var isVisible = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  init(session: SessionContext) {
    self.session = session
    _accounts = State(initialValue: AccountsViewModel(session: session))
  }

  var body: some View {
    NavigationStack {
      List {
        if let user = model.me?.user {
          CanvasSection {
            LedgerRow(name: user.name, detail: Phone.display(user.phone), amount: "")
              .canvasRows()
          } footer: {
            ErrorText(message: model.sessionWarning, identifier: "cuenta.sessionWarning")
          }
        } else if let message = model.errorMessage {
          Section { ErrorText(message: message).canvasBlock() }
        }
        if let me = model.me { invitesSection(me) }
        if model.me?.isLandlord == true { bankSection }
        avisosSection
        Section {
          Button("Cerrar sesión", role: .destructive) { confirmLogout = true }
            .destructiveButtonFont()
            .accessibilityIdentifier("cuenta.logout")
            .canvasRows()
          LabeledContent("Versión", value: Self.version).canvasRows()
        }
      }
      .canvasList()
      .refreshable {
        model.refreshMe()
        accounts.stop()
        accounts.start()
      }
      // A CLABE turning "Activa" in "Cuenta para cobrar", only while it is what you see.
      .haptic(
        .money, whenGrows: accounts.activationTransition.count,
        isOn: isVisible && model.me?.isLandlord == true && !addsClabe && !invitesLandlord && !showsAvisos)
      .onAppear { isVisible = true }
      .onDisappear { isVisible = false }
      .canvasBackground()
      .navigationTitle("Cuenta")
      .alert("¿Cerrar sesión?", isPresented: $confirmLogout) {
        Button("Cerrar sesión", role: .destructive) {
          Task { await model.logOut() }
        }
        .accessibilityIdentifier("cuenta.logout.confirm")
        Button("Cancelar", role: .cancel) {}
      }
      .sheet(isPresented: $addsClabe) {
        AddClabeView(session: session, holderName: model.me?.user.name ?? "")
      }
      .sheet(isPresented: $invitesLandlord) {
        InviteLandlordView(session: session, ownPhone: model.me?.user.phone)
      }
      .sheet(isPresented: $showsAvisos, onDismiss: refreshAvisos) {
        AvisosSheet(message: Avisos.message(isLandlord: model.me?.isLandlord ?? false, isTenant: model.me?.isTenant ?? false))
      }
    }
    .task { accounts.start() }
    .task { refreshAvisos() }
    // Back from Settings, where the person may have just turned them on or off.
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { refreshAvisos() }
    }
    .onDisappear { accounts.stop() }
  }

  /// "Invitar a mi arrendador" for anyone (a rent you pay can start from your side at any time), and
  /// the invites already sent, once there is one.
  private func invitesSection(_ me: MeInfo) -> some View {
    Section {
      if me.sentInvitesTotal > 0 {
        NavigationLink {
          SentInvitesView(session: session)
        } label: {
          LedgerRow(
            name: "Invitaciones enviadas", detail: "Las invitaciones que mandaste a tu arrendador", amount: "",
            showsAvatar: false)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .accessibilityIdentifier("cuenta.invites")
        .canvasRows()
      }
      Button("Invitar a mi arrendador") { invitesLandlord = true }
        .buttonFont()
        .accessibilityIdentifier("cuenta.inviteLandlord")
        .canvasRows()
    }
  }

  @ViewBuilder private var bankSection: some View {
    CanvasSection("Cuenta para cobrar") {
      ForEach(accounts.accounts ?? []) { account in
        BankAccountRow(account: account, showsExplanation: true)
          .accessibilityIdentifier("account.status")
          .canvasRows()
      }
      // Until the accounts arrive the label can't tell "Agregar CLABE" from "Agregar otra CLABE".
      if let list = accounts.accounts {
        Button(list.isEmpty ? "Agregar CLABE" : "Agregar otra CLABE") { addsClabe = true }
          .buttonFont()
          .accessibilityIdentifier("cuenta.addClabe")
          .canvasRows()
      }
    } footer: {
      ErrorText(message: accounts.errorMessage)
    }
  }

  /// "Avisos" with "Activados" or "Desactivados": not asked yet opens the Avisos sheet; otherwise
  /// only Settings can change it, so the row opens the app's notification settings.
  private var avisosSection: some View {
    Section {
      Button { avisosTapped() } label: {
        LabeledContent(Avisos.rowTitle, value: avisosStatus.map(Avisos.statusLabel) ?? "")
      }
      .disabled(avisosStatus == nil)
      .accessibilityIdentifier("cuenta.avisos")
      .canvasRows()
    }
  }

  private func avisosTapped() {
    guard let avisosStatus else { return }
    switch Avisos.rowAction(for: avisosStatus) {
    case .presentPrompt:
      showsAvisos = true
    case .openSettings:
      if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
    }
  }

  private func refreshAvisos() {
    Task { avisosStatus = await PushCenter.shared.authorizationStatus() }
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}
