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

/// The native tab bar. Each mode has three tabs; switching mode in Cuenta swaps the set and opens
/// the new mode's first tab.
struct SignedInView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext

  var body: some View {
    switch model.mode {
    case .landlord:
      TabView {
        Tab("Cobros", systemImage: "banknote") { CobrosView(session: session) }
        Tab("Rentas", systemImage: "house") { RentasView(session: session) }
        Tab("Cuenta", systemImage: "person.crop.circle") { CuentaView(session: session) }
      }
    case .tenant:
      TabView {
        Tab("Mi renta", systemImage: "house") { MiRentaView() }
        Tab("Historial", systemImage: "clock") { HistorialView() }
        Tab("Cuenta", systemImage: "person.crop.circle") { CuentaView(session: session) }
      }
    }
  }
}

/// Where a ledger row leads: the rental's detail.
struct RentalRoute: Hashable {
  let leaseId: String
}
