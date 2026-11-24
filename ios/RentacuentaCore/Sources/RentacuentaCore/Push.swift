import Foundation
import Observation

/// Which APNs environment a device token belongs to: Debug builds get sandbox tokens, Release
/// builds (TestFlight, App Store) production ones. The backend only sends to tokens of its own.
public enum PushEnvironment: String, Sendable, Equatable {
  case development, production

  public static func forBuild(debug: Bool) -> PushEnvironment {
    debug ? .development : .production
  }
}

public enum PushToken {
  /// The device token as lowercase hex, the form APNs and the backend expect.
  public static func hex(_ token: Data) -> String {
    token.map { String(format: "%02x", $0) }.joined()
  }
}

/// The app's view of `UNAuthorizationStatus`: provisional and ephemeral count as authorized.
public enum PushAuthorization: Sendable, Equatable {
  case notDetermined, denied, authorized
}

/// "Avisos": the copy and rules of the permission sheet and the Cuenta row.
public enum Avisos {
  public static let title = "Activa los avisos"
  public static let enableTitle = "Activar avisos"
  public static let laterTitle = "Ahora no"
  public static let rowTitle = "Avisos"
  /// How long Inicio is on screen before the sheet comes up, so it never lands on the sign-in transition.
  public static let promptDelay: Duration = .milliseconds(900)

  public static func message(isLandlord: Bool, isTenant: Bool) -> String {
    if isTenant && !isLandlord {
      return "Te recordamos un día antes de que venza tu renta y te avisamos de cobros nuevos."
    }
    return "Te avisamos cuando un inquilino pague, si una renta se atrasa y un día antes de cada vencimiento."
  }

  public static func statusLabel(_ status: PushAuthorization) -> String {
    status == .authorized ? "Activados" : "Desactivados"
  }

  public enum RowAction: Equatable, Sendable {
    /// Not asked yet: the same sheet as after sign-in.
    case presentPrompt
    /// Denied (or already on, to turn them off): iOS only lets Settings change it.
    case openSettings
  }

  public static func rowAction(for status: PushAuthorization) -> RowAction {
    status == .notDetermined ? .presentPrompt : .openSettings
  }

  /// The sheet shows once per install, only while iOS has not asked yet.
  public static func shouldPrompt(status: PushAuthorization, alreadyShown: Bool, suppressed: Bool) -> Bool {
    !suppressed && !alreadyShown && status == .notDetermined
  }
}

/// Remembers, per install, that the Avisos sheet was shown.
public final class AvisosPromptFlag: @unchecked Sendable {
  public static let key = "avisos.promptShown"
  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public var wasShown: Bool { defaults.bool(forKey: Self.key) }
  public func markShown() { defaults.set(true, forKey: Self.key) }
}

/// Decides when Inicio presents the Avisos sheet: `promptDelay` after it appears, if iOS has not
/// asked yet and the sheet never showed on this install. Cancelling the task (Inicio went away)
/// cancels the prompt.
@MainActor
@Observable
public final class AvisosPromptModel {
  public var isPresented = false
  @ObservationIgnored private let flag: AvisosPromptFlag
  @ObservationIgnored private let status: @Sendable () async -> PushAuthorization
  @ObservationIgnored private let suppressed: Bool
  @ObservationIgnored private let delay: Duration

  public init(
    flag: AvisosPromptFlag, suppressed: Bool, delay: Duration = Avisos.promptDelay,
    status: @escaping @Sendable () async -> PushAuthorization
  ) {
    self.flag = flag
    self.suppressed = suppressed
    self.delay = delay
    self.status = status
  }

  /// Returns whether the sheet is due; the caller presents it with `present()` when nothing else is up.
  public func isDueAfterDelay() async -> Bool {
    guard !suppressed, !flag.wasShown else { return false }
    do { try await Task.sleep(for: delay) } catch { return false }
    let current = await status()
    guard !Task.isCancelled else { return false }
    return Avisos.shouldPrompt(status: current, alreadyShown: flag.wasShown, suppressed: suppressed)
  }

  public func present() {
    flag.markShown()
    isPresented = true
  }
}

/// Where a tapped notification leads. Landlord notifications about a charge open its detail; the
/// tenant's open Inicio, where the charge is paid.
public struct PushRoute: Equatable, Sendable {
  public let kind: String
  public let chargeId: String?
  public let role: String?

  public init(kind: String, chargeId: String? = nil, role: String? = nil) {
    self.kind = kind
    self.chargeId = chargeId
    self.role = role
  }

  /// From the notification's payload (`kind`, `chargeId`, `role` next to `aps`); nil when it is not ours.
  public init?(userInfo: [AnyHashable: Any]) {
    guard let kind = userInfo["kind"] as? String else { return nil }
    self.init(kind: kind, chargeId: userInfo["chargeId"] as? String, role: userInfo["role"] as? String)
  }

  public var landlordChargeId: String? {
    role == "landlord" ? chargeId : nil
  }
}
