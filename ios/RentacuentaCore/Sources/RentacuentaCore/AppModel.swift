import Foundation
import Observation

/// Owns the session and which home screen ("Cobros" or "Mi renta") is showing.
@MainActor
@Observable
public final class AppModel {
  public enum Phase: Equatable, Sendable {
    case launching, signedOut, signedIn
  }

  public private(set) var phase: Phase = .launching
  public private(set) var token: String?
  public private(set) var me: MeInfo?
  public private(set) var mode: AppMode = .landlord
  /// Shown once on the welcome screen after a forced sign-out.
  public var notice: String?

  public let api: any RentacuentaAPI
  public let isDemo: Bool
  private let store: any SessionStore
  private var modeChosen = false
  @ObservationIgnored private var meTask: Task<Void, Never>?

  public init(api: any RentacuentaAPI, store: any SessionStore, isDemo: Bool = false) {
    self.api = api
    self.store = store
    self.isDemo = isDemo
  }

  public func start() {
    guard phase == .launching else { return }
    if let saved = store.load() {
      enter(token: saved, user: nil)
    } else {
      phase = .signedOut
    }
  }

  public func didAuthenticate(_ auth: AuthSuccess) {
    try? store.save(auth.sessionToken)
    notice = nil
    enter(token: auth.sessionToken, user: auth.user)
  }

  private func enter(token: String, user: UserSummary?) {
    self.token = token
    modeChosen = false
    if let lastMode = user?.lastMode {
      mode = lastMode
      modeChosen = true
    } else {
      mode = .landlord
    }
    phase = .signedIn
    watchMe(token: token)
  }

  private func watchMe(token: String) {
    meTask?.cancel()
    meTask = Task { [weak self, api] in
      do {
        for try await info in api.me(token: token) {
          self?.apply(me: info)
        }
      } catch {
        self?.handle(error)
      }
    }
  }

  func apply(me info: MeInfo) {
    me = info
    guard !modeChosen else { return }
    modeChosen = true
    mode = Self.initialMode(for: info)
  }

  /// lastMode wins; otherwise someone who is only a tenant opens "Mi renta" and everyone else "Cobros".
  public static func initialMode(for info: MeInfo) -> AppMode {
    if let last = info.user.lastMode { return last }
    return info.isTenant && !info.isLandlord ? .tenant : .landlord
  }

  public func switchMode(to newMode: AppMode) async {
    mode = newMode
    modeChosen = true
    guard let token else { return }
    do { try await api.setMode(token: token, mode: newMode) } catch { handle(error) }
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
    mode = .landlord
    modeChosen = false
    self.notice = notice
    phase = .signedOut
  }
}
