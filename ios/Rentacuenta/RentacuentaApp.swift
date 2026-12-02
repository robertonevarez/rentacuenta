import RentacuentaCore
import SwiftUI
import UIKit

@main
struct RentacuentaApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @State private var switcher = AppEnvironment.makeSwitcher()

  init() {
    SystemChromeStyle.apply()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        // A new backend is a new app state: every screen and its view models are rebuilt.
        .id(switcher.mode)
        .environment(switcher)
        .environment(switcher.model)
        .environment(\.locale, Money.locale)
    }
  }
}

enum AppEnvironment {
  /// The polling transport, paused while the app is not active (see RootView).
  @MainActor static var rpcTransport: RPCTransport?

  /// The Avisos sheet stays off with the in-memory backend (UI tests, demos), so it never covers
  /// what a test taps; `-showAvisosPrompt` turns it back on there.
  @MainActor
  static func suppressesAvisosPrompt(_ model: AppModel) -> Bool {
    model.isDemo && !ProcessInfo.processInfo.arguments.contains("-showAvisosPrompt")
  }

  /// `-useFakeBackend` (UI tests, demos without a network) swaps in the in-memory backend.
  /// `-fakeSeed <empty|landlord|landlordWithLease|tenant|both|landlordHistory>` picks its starting data.
  @MainActor
  static func makeSwitcher() -> BackendSwitcher {
    let fake = ProcessInfo.processInfo.arguments.contains("-useFakeBackend")
    let production = fake ? nil : url(forInfoKey: "API_URL")
    let demo = production == nil ? nil : url(forInfoKey: "DEMO_API_URL")
    return BackendSwitcher(hasDemo: demo != nil) { mode in
      guard let url = mode == .demo ? demo : production else { return makeFakeModel() }
      let transport = RPCTransport(baseURL: url)
      rpcTransport = transport
      return AppModel(
        api: ConvexAPI(transport: transport, deviceLabel: UIDevice.current.model),
        store: KeychainSessionStore(account: mode == .demo ? "sessionToken.demo" : "sessionToken"),
        usesInviteCodes: mode == .production)
    }
  }

  private static func url(forInfoKey key: String) -> URL? {
    guard let string = Bundle.main.object(forInfoDictionaryKey: key) as? String, string.hasPrefix("https://") else { return nil }
    return URL(string: string)
  }

  @MainActor
  private static func makeFakeModel() -> AppModel {
    guard ProcessInfo.processInfo.arguments.contains("-useFakeBackend") else {
      return AppModel(api: FakeAPI(seed: .landlord), store: InMemorySessionStore(), isDemo: true)
    }
    let seed = UserDefaults.standard.string(forKey: "fakeSeed").flatMap(FakeAPI.Seed.init(rawValue:)) ?? .landlord
    // Long enough that a UI test still sees "En validación" after the sheet dismisses on a slow simulator.
    let api = FakeAPI(seed: seed, bankActivationDelay: .seconds(5), latency: .milliseconds(150))
    return AppModel(api: api, store: InMemorySessionStore(), isDemo: true)
  }
}
