import RentacuentaCore
import SwiftUI

/// The Cuenta tab: who is signed in, the CLABE (landlord mode), the mode switch and logout.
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
        if model.mode == .landlord { bankSection }
        Section {
          Picker("Usar como", selection: modeBinding) {
            Text("Casero").tag(AppMode.landlord)
            Text("Inquilino").tag(AppMode.tenant)
          }
          .pickerStyle(.segmented)
          .accessibilityIdentifier("cuenta.mode")
          .canvasBlock()
        } header: {
          SectionLabel("Usar como")
        }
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

  private var modeBinding: Binding<AppMode> {
    Binding(
      get: { model.mode },
      set: { newMode in
        guard newMode != model.mode else { return }
        Task { await model.switchMode(to: newMode) }
      })
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}

struct MiRentaView: View {
  var body: some View {
    NavigationStack {
      ContentUnavailableView {
        Label("Mi renta", systemImage: "house")
          .serifFont(Typography.title)
      } description: {
        Text("Pronto verás aquí tu renta, tus pagos y tu puntaje.")
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("mirenta.placeholder")
      .navigationTitle("Mi renta")
      .background(Palette.canvas)
    }
  }
}

struct HistorialView: View {
  var body: some View {
    NavigationStack {
      ContentUnavailableView {
        Label("Historial", systemImage: "clock")
          .serifFont(Typography.title)
      } description: {
        Text("Aquí verás cada pago y su recibo.")
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("historial.placeholder")
      .navigationTitle("Historial")
      .background(Palette.canvas)
    }
  }
}
