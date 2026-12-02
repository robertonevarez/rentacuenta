import Foundation
import Observation

/// Which deployment the app talks to. Production moves real money; the demo is the dev backend, with
/// fake Pey and the seeded accounts.
public enum BackendMode: String, Sendable {
  case production, demo
}

/// Owns the `AppModel` of the current backend and swaps it for the other one. Each mode keeps its own
/// session, so entering the demo never touches a real sign-in. The mode is remembered across launches.
@MainActor
@Observable
public final class BackendSwitcher {
  public static let defaultsKey = "backendMode"

  public private(set) var mode: BackendMode
  public private(set) var model: AppModel
  /// False when the build has no demo backend: the welcome screen then offers no demo.
  public let hasDemo: Bool
  private let defaults: UserDefaults
  private let makeModel: @MainActor (BackendMode) -> AppModel

  public init(hasDemo: Bool, defaults: UserDefaults = .standard, makeModel: @escaping @MainActor (BackendMode) -> AppModel) {
    self.hasDemo = hasDemo
    self.defaults = defaults
    self.makeModel = makeModel
    let saved = defaults.string(forKey: Self.defaultsKey).flatMap(BackendMode.init(rawValue:))
    let mode: BackendMode = hasDemo ? saved ?? .production : .production
    self.mode = mode
    self.model = makeModel(mode)
  }

  public func enterDemo() {
    guard hasDemo else { return }
    switchTo(.demo)
  }

  public func leaveDemo() {
    switchTo(.production)
  }

  private func switchTo(_ next: BackendMode) {
    guard next != mode else { return }
    mode = next
    defaults.set(next.rawValue, forKey: Self.defaultsKey)
    model = makeModel(next)
  }
}
