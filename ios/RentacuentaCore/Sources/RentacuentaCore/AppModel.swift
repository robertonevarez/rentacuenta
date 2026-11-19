import Foundation
import Observation

/// Owns the session and the signed-in person's roles (`me`).
@MainActor
@Observable
public final class AppModel {
  public enum Phase: Equatable, Sendable {
    case launching, signedOut, signedIn
  }

  public private(set) var phase: Phase = .launching
  public private(set) var token: String?
  public private(set) var me: MeInfo?
  /// Shown once on the welcome screen after a forced sign-out.
  public var notice: String?

  public let api: any RentacuentaAPI
  public let isDemo: Bool
  private let store: any SessionStore
  @ObservationIgnored private var meTask: Task<Void, Never>?

  public init(api: any RentacuentaAPI, store: any SessionStore, isDemo: Bool = false) {
    self.api = api
    self.store = store
    self.isDemo = isDemo
  }

  public func start() {
    guard phase == .launching else { return }
    if let saved = store.load() {
      enter(token: saved)
    } else {
      phase = .signedOut
    }
  }

  public func didAuthenticate(_ auth: AuthSuccess) {
    try? store.save(auth.sessionToken)
    notice = nil
    enter(token: auth.sessionToken)
  }

  private func enter(token: String) {
    self.token = token
    phase = .signedIn
    watchMe(token: token)
  }

  private func watchMe(token: String) {
    meTask?.cancel()
    meTask = Task { [weak self, api] in
      do {
        for try await info in api.me(token: token) {
          self?.me = info
        }
      } catch {
        self?.handle(error)
      }
    }
  }

  public func logOut() async {
    if let token { try? await api.logOut(token: token) }
    signOutLocally(notice: nil)
  }

  /// Returns the message to show. NO_AUTORIZADO signs out and sends the person to login.
  @discardableResult
  public func handle(_ error: Error) -> String {
    if error.isUnauthorized {
      signOutLocally(notice: Messages.forCode(APIError.unauthorizedCode))
    }
    return Messages.forError(error)
  }

  private func signOutLocally(notice: String?) {
    meTask?.cancel()
    meTask = nil
    store.clear()
    token = nil
    me = nil
    self.notice = notice
    phase = .signedOut
  }
}
