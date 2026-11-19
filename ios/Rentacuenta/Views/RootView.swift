import RentacuentaCore
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      switch model.phase {
      case .launching:
        ProgressView().paletteBackground()
      case .signedOut:
        WelcomeView()
      case .signedIn:
        if let token = model.token {
          SignedInView(session: SessionContext(api: model.api, token: token, onError: { model.handle($0) }))
            .id(token)
        }
      }
    }
    .foregroundStyle(Palette.ink)
    .font(Typography.body)
    // The AccentColor asset alone left glass-prominent buttons system blue on iOS 26, so the
    // ink tint is set explicitly; sheets set it again because they are separate presentations.
    .tint(Palette.ink)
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
      Label("Cuenta", systemImage: "person")
    }
    .accessibilityIdentifier("toolbar.cuenta")
    .sheet(isPresented: $isPresented) { CuentaView() }
  }
}
