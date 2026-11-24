import RentacuentaCore
import UIKit
import UserNotifications

/// Connects iOS notifications to `AppModel`: asks for permission, hands the APNs device token over,
/// shows notifications as banners while the app is open and routes a tapped one. The device token
/// and a tap can arrive before the model is attached or signed in, so both wait here until then.
@MainActor
final class PushCenter: NSObject {
  static let shared = PushCenter()

  /// Debug builds are signed with the development `aps-environment` (sandbox tokens), Release with production.
  static var environment: PushEnvironment {
    #if DEBUG
      PushEnvironment.forBuild(debug: true)
    #else
      PushEnvironment.forBuild(debug: false)
    #endif
  }

  private weak var model: AppModel?
  private var deviceToken: String?
  private var pendingRoute: PushRoute?

  func attach(_ model: AppModel) {
    self.model = model
    if let deviceToken { model.didReceivePushToken(deviceToken, environment: Self.environment) }
    if let pendingRoute { open(pendingRoute) }
    Task { await registerIfAuthorized() }
  }

  func authorizationStatus() async -> PushAuthorization {
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    switch settings.authorizationStatus {
    case .notDetermined: return .notDetermined
    case .denied: return .denied
    default: return .authorized
    }
  }

  /// The system permission prompt; on yes, registers for the device token.
  @discardableResult
  func requestAuthorization() async -> Bool {
    let granted =
      (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    if granted { UIApplication.shared.registerForRemoteNotifications() }
    return granted
  }

  /// Asks iOS for the device token again at every launch, since it can change.
  func registerIfAuthorized() async {
    if await authorizationStatus() == .authorized {
      UIApplication.shared.registerForRemoteNotifications()
    }
  }

  func didRegister(deviceToken data: Data) {
    let token = PushToken.hex(data)
    deviceToken = token
    model?.didReceivePushToken(token, environment: Self.environment)
  }

  func open(_ route: PushRoute) {
    if let model, model.phase == .signedIn {
      pendingRoute = nil
      model.openPush(route)
    } else {
      pendingRoute = route
    }
  }

  /// A tap that arrived during launch, once the session is restored.
  func flushPendingRoute() {
    if let pendingRoute { open(pendingRoute) }
  }
}

extension PushCenter: UNUserNotificationCenterDelegate {
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard let route = PushRoute(userInfo: response.notification.request.content.userInfo) else { return }
    await MainActor.run { PushCenter.shared.open(route) }
  }
}

/// UIKit callbacks SwiftUI has no equivalent for: the notification delegate must be set before
/// launch finishes, and the device token arrives here.
final class AppDelegate: NSObject, UIApplicationDelegate {
  func application(
    _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = PushCenter.shared
    return true
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    PushCenter.shared.didRegister(deviceToken: deviceToken)
  }

  /// No token (simulator without APNs, no network): notifications just don't arrive; the next launch tries again.
  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}
