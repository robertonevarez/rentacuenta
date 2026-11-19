import RentacuentaCore
import SwiftUI

/// The Cuenta tab: who is signed in, the CLABE (only for someone who collects rent) and logout.
struct CuentaView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var accounts: AccountsViewModel
  @State private var confirmLogout = false
  @State private var addsClabe = false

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
          }
        }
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
    }
    .task { accounts.start() }
    .onDisappear { accounts.stop() }
  }

  @ViewBuilder private var bankSection: some View {
    let list = accounts.accounts ?? []
    Section {
      ForEach(list) { account in
        BankAccountRow(account: account)
          .accessibilityIdentifier("account.status")
          .canvasRows()
      }
      Button(list.isEmpty ? "Agregar CLABE" : "Registrar otra CLABE") { addsClabe = true }
        .buttonFont()
        .accessibilityIdentifier("cuenta.addClabe")
        .canvasRows()
    } header: {
      SectionLabel("Cuenta para cobrar")
    } footer: {
      if let account = list.first {
        Text(account.errorMessage ?? account.status.explanation)
          .font(Typography.footnote)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}
