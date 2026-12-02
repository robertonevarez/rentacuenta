import RentacuentaCore
import SwiftUI
import UIKit

@main
struct RentacuentaApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @State private var model = AppEnvironment.makeModel()

  init() {
    SystemChromeStyle.apply()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(model)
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
  static func makeModel() -> AppModel {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-useFakeBackend") {
      let seed = UserDefaults.standard.string(forKey: "fakeSeed").flatMap(FakeAPI.Seed.init(rawValue:)) ?? .landlord
      // Long enough that a UI test still sees "En validación" after the sheet dismisses on a slow simulator.
      let api = FakeAPI(seed: seed, bankActivationDelay: .seconds(5), latency: .milliseconds(150))
      return AppModel(api: api, store: InMemorySessionStore(), isDemo: true)
    }
    guard let string = Bundle.main.object(forInfoDictionaryKey: "API_URL") as? String, string.hasPrefix("https://"),
      let url = URL(string: string)
    else {
      return AppModel(api: FakeAPI(seed: .landlord), store: InMemorySessionStore(), isDemo: true)
    }
    let transport = RPCTransport(baseURL: url)
    rpcTransport = transport
    return AppModel(
      api: ConvexAPI(transport: transport, deviceLabel: UIDevice.current.model), store: KeychainSessionStore())
  }
}
