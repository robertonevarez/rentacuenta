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
  /// Why `me` stopped updating, other than a dead session; `refreshMe()` clears it.
  public private(set) var errorMessage: String?
  /// Set when the session works now but could not be kept for the next launch.
  public private(set) var sessionWarning: String?
  /// A tapped notification waiting for Inicio to open it.
  public var pendingPushRoute: PushRoute?
  /// Counts taps on notifications, so the tab bar can switch to Inicio even after Inicio took the route.
  public private(set) var pushOpenCount = 0
  /// This device's APNs token (hex) and environment, once iOS hands it over.
  public private(set) var pushDevice: (token: String, environment: PushEnvironment)?
  /// The (session, device token) pair last sent to the backend, so a repeat is skipped.
  @ObservationIgnored private var registeredPush: (session: String, device: String)?

  public let api: any RentacuentaAPI
  public let isDemo: Bool
  /// Production signs in with a code handed out by invitation; no SMS is sent.
  public let usesInviteCodes: Bool
  private let store: any SessionStore
  @ObservationIgnored private var meTask: Task<Void, Never>?

  public init(api: any RentacuentaAPI, store: any SessionStore, isDemo: Bool = false, usesInviteCodes: Bool = false) {
    self.api = api
    self.store = store
    self.isDemo = isDemo
    self.usesInviteCodes = usesInviteCodes
  }

  public func start() {
    guard phase == .launching else { return }
    if let saved = store.load() {
      enter(token: saved)
      renewSession()
    } else {
      phase = .signedOut
    }
  }

  public func didAuthenticate(_ auth: AuthSuccess) {
    do {
      try store.save(auth.sessionToken)
      sessionWarning = nil
    } catch {
      sessionWarning = Messages.sessionNotSaved
    }
    notice = nil
    enter(token: auth.sessionToken)
  }

  private func enter(token: String) {
    self.token = token
    phase = .signedIn
    watchMe(token: token)
    registerPushDevice()
  }

  /// iOS gave this device an APNs token (at launch, after "Activar avisos", or when it changes).
  public func didReceivePushToken(_ deviceToken: String, environment: PushEnvironment) {
    pushDevice = (deviceToken, environment)
    registerPushDevice()
  }

  /// A notification was tapped.
  public func openPush(_ route: PushRoute) {
    guard phase == .signedIn else { return }
    pendingPushRoute = route
    pushOpenCount += 1
  }

  /// Saves the device token for the signed-in person; failures are retried on the next launch or
  /// token change, so they stay quiet.
  private func registerPushDevice() {
    guard phase == .signedIn, let token, let device = pushDevice else { return }
    if let registeredPush, registeredPush.session == token, registeredPush.device == device.token { return }
    registeredPush = (token, device.token)
    Task { [weak self, api] in
      do {
        try await api.registerPush(token: token, deviceToken: device.token, environment: device.environment)
      } catch {
        guard let self, self.registeredPush?.session == token, self.registeredPush?.device == device.token else { return }
        self.registeredPush = nil
        if error.isUnauthorized { self.handle(error, token: token) }
      }
    }
  }

  private func watchMe(token: String) {
    meTask?.cancel()
    errorMessage = nil
    meTask = Task { [weak self, api] in
      do {
        for try await info in api.me(token: token) {
          // A value already in flight when the session ended must not bring `me` back.
          guard !Task.isCancelled else { return }
          self?.me = info
        }
      } catch is CancellationError {
      } catch {
        guard let self else { return }
        let message = self.handle(error, token: token)
        if self.token == token { self.errorMessage = message }
      }
    }
  }

  /// The app came back to the foreground.
  public func didBecomeActive() {
    renewSession()
  }

  /// Keeps a session that is only read from alive. Only a dead session matters (it signs out as
  /// usual); any other failure is retried on the next launch or return to the foreground.
  private func renewSession() {
    guard phase == .signedIn, let token else { return }
    Task { [weak self, api] in
      do {
        _ = try await api.renewSession(token: token)
      } catch where error.isUnauthorized {
        self?.handle(error, token: token)
      } catch {}
    }
  }

  /// Reopens the `me` subscription, for example on pull to refresh after it failed.
  public func refreshMe() {
    guard phase == .signedIn, let token else { return }
    watchMe(token: token)
  }

  /// Signs out on the device first, so the screens stop before the server ends the session and none
  /// of them reads its own NO_AUTORIZADO as "Tu sesión terminó".
  public func logOut() async {
    let token = self.token
    let device = pushDevice?.token
    signOutLocally(notice: nil)
    guard let token else { return }
    // Before the session ends, so this phone stops getting the person's notifications.
    if let device { try? await api.unregisterPush(token: token, deviceToken: device) }
    try? await api.logOut(token: token)
  }

  /// Returns the message to show. NO_AUTORIZADO signs out and sends the person to login, unless it
  /// comes from a session that is no longer the current one (`token`), such as one just logged out.
  @discardableResult
  public func handle(_ error: Error, token: String? = nil) -> String {
    if error.isUnauthorized, phase == .signedIn, token == nil || token == self.token {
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
    errorMessage = nil
    sessionWarning = nil
    pendingPushRoute = nil
    registeredPush = nil
    self.notice = notice
    phase = .signedOut
  }
}
