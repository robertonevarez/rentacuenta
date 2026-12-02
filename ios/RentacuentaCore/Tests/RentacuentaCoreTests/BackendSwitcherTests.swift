import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct BackendSwitcherTests {
  private func defaults() -> UserDefaults {
    let name = "switcher-\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
  }

  private func make(_ defaults: UserDefaults, hasDemo: Bool = true) -> BackendSwitcher {
    BackendSwitcher(hasDemo: hasDemo, defaults: defaults) { mode in
      AppModel(api: FakeAPI(seed: .landlord), store: InMemorySessionStore(), usesInviteCodes: mode == .production)
    }
  }

  @Test func startsInProductionAndRemembersTheDemo() {
    let saved = defaults()
    let switcher = make(saved)
    #expect(switcher.mode == .production)
    #expect(switcher.model.usesInviteCodes)
    switcher.enterDemo()
    #expect(switcher.mode == .demo)
    #expect(!switcher.model.usesInviteCodes)
    #expect(make(saved).mode == .demo)
    switcher.leaveDemo()
    #expect(make(saved).mode == .production)
  }

  @Test func withoutADemoBackendThereIsNoDemo() {
    let saved = defaults()
    saved.set(BackendMode.demo.rawValue, forKey: BackendSwitcher.defaultsKey)
    let switcher = make(saved, hasDemo: false)
    #expect(switcher.mode == .production)
    switcher.enterDemo()
    #expect(switcher.mode == .production)
  }
}
