import RentacuentaCore
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      switch model.phase {
      case .launching:
        ProgressView()
      case .signedOut:
        WelcomeView()
      case .signedIn:
        if let token = model.token {
          SignedInView(session: SessionContext(api: model.api, token: token, onError: { model.handle($0) }))
            .id(token)
        }
      }
    }
    .task { model.start() }
  }
}

struct SignedInView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext

  var body: some View {
    switch model.mode {
    case .landlord: CobrosView(session: session)
    case .tenant: MiRentaView()
    }
  }
}

/// Toolbar button that opens the "Cuenta" menu (mode switch, logout).
struct CuentaToolbarButton: View {
  @State private var isPresented = false

  var body: some View {
    Button {
      isPresented = true
    } label: {
      Label("Cuenta", systemImage: "person.crop.circle")
    }
    .accessibilityIdentifier("toolbar.cuenta")
    .sheet(isPresented: $isPresented) { CuentaView() }
  }
}
