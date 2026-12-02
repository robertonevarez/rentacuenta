import RentacuentaCore
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model
  @Environment(BackendSwitcher.self) private var switcher
  @Environment(\.scenePhase) private var scenePhase
  /// Launch also turns the scene active; only a return from the background renews the session again.
  @State private var wasInBackground = false

  var body: some View {
    Group {
      switch model.phase {
      case .launching:
        LoadingState()
      case .signedOut:
        if switcher.mode == .demo {
          DemoEntryView(api: model.api)
        } else {
          WelcomeView(api: model.api)
        }
      case .signedIn:
        if let token = model.token {
          SignedInView(session: SessionContext(api: model.api, token: token, onError: { model.handle($0, token: token) }))
            .id(token)
        }
      }
    }
    .safeAreaInset(edge: .top) {
      if switcher.mode == .demo { DemoBanner() }
    }
    .foregroundStyle(Palette.ink)
    .font(Typography.body)
    // The AccentColor asset alone left glass-prominent buttons system blue on iOS 26, so the
    // ink tint is set explicitly; sheets set it again because they are separate presentations.
    .tint(Palette.ink)
    .task {
      model.start()
      PushCenter.shared.attach(model)
    }
    .onChange(of: model.phase) { old, phase in
      if phase == .signedIn { PushCenter.shared.flushPendingRoute() }
      // Signing out of the demo goes back to the production welcome screen.
      if old == .signedIn, phase == .signedOut, switcher.mode == .demo { switcher.leaveDemo() }
    }
    .onChange(of: scenePhase) { _, phase in
      AppEnvironment.rpcTransport?.setActive(phase == .active)
      if phase == .background {
        wasInBackground = true
      } else if phase == .active, wasInBackground {
        wasInBackground = false
        model.didBecomeActive()
      }
    }
  }
}

/// The native tab bar, the same four tabs for everyone: whether you collect rent, pay it or both
/// only changes what each tab shows.
struct SignedInView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var tab = AppTab.inicio

  enum AppTab: Hashable { case inicio, rentas, puntaje, cuenta }

  var body: some View {
    TabView(selection: $tab) {
      // The badge counts invites to collect a tenant's rent that wait for an answer.
      Tab("Inicio", image: IconName.house.rawValue, value: AppTab.inicio) {
        InicioView(session: session)
      }
      .badge(model.me?.pendingInvites.count ?? 0)
      Tab("Rentas", image: IconName.building.rawValue, value: AppTab.rentas) { RentasView(session: session) }
      Tab("Puntaje", image: IconName.chartLine.rawValue, value: AppTab.puntaje) { PuntajeView(session: session) }
      Tab("Cuenta", image: IconName.circleUser.rawValue, value: AppTab.cuenta) { CuentaView(session: session) }
    }
    .onChange(of: model.pushOpenCount) { tab = .inicio }
  }
}

/// Where a rental row leads: the rental's detail, as the landlord or as the one who pays it.
/// The row already knows the title and subtitle, so the detail shows them before it loads.
struct RentalRoute: Hashable {
  let leaseId: String
  var isPaying = false
  var title = ""
  var subtitle = ""
}

/// A pending invite to collect a tenant's rent, shown as a sheet from Inicio.
struct InviteRoute: Identifiable, Hashable {
  let id: String
}
