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

  init(session: SessionContext) {
    self.session = session
    _accounts = State(initialValue: AccountsViewModel(session: session))
  }

  var body: some View {
    NavigationStack {
      List {
        if let user = model.me?.user {
          Section {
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
        Section {
          Button("Cerrar sesión", role: .destructive) { confirmLogout = true }
            .buttonFont()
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
      .background(Palette.canvas)
      .navigationTitle("Cuenta")
      .confirmationDialog("¿Cerrar sesión?", isPresented: $confirmLogout, titleVisibility: .visible) {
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
    }
    .task { accounts.start() }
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
    Section {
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
    } header: {
      SectionLabel("Cuenta para cobrar")
    } footer: {
      ErrorText(message: accounts.errorMessage)
    }
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}
