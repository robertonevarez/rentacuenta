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

/// The native tab bar, the same three tabs for everyone: whether you collect rent, pay it or both
/// only changes what each tab shows.
struct SignedInView: View {
  let session: SessionContext

  var body: some View {
    TabView {
      Tab("Inicio", image: IconName.house.rawValue) { InicioView(session: session) }
      Tab("Rentas", image: IconName.building.rawValue) { RentasView(session: session) }
      Tab("Cuenta", image: IconName.circleUser.rawValue) { CuentaView(session: session) }
    }
  }
}

/// Where a rental row leads: the rental's detail, as the landlord or as the one who pays it.
struct RentalRoute: Hashable {
  let leaseId: String
  var isPaying = false
}
