import Foundation
import Observation

/// Phone sign-in: one flow for new and returning people. The phone gets an SMS code; a known phone
/// is signed in by the code, a new one adds a name and gets an account.
@MainActor
@Observable
public final class PhoneSignInViewModel {
  public enum Next: Equatable, Sendable {
    case signedIn(AuthSuccess)
    case needsName
  }

  public var phone = "" {
    didSet { if phone != Phone.input(phone) { phone = Phone.input(phone) } }
  }
  public var code = "" {
    didSet { if code != Digits.sanitize(code, max: SMSCode.length) { code = Digits.sanitize(code, max: SMSCode.length) } }
  }
  public var name = ""
  public private(set) var isWorking = false
  public private(set) var errorMessage: String?
  public private(set) var isNewUser = false
  /// The fixed code while the backend runs in static (demo) SMS mode; nil once real SMS is on.
  public private(set) var demoCode: String?
  public private(set) var resendAvailableAt: Date?

  private var signupToken: String?
  /// The code that produced `signupToken`. Coming back to the code step with it unchanged reuses the
  /// token, since the server has already spent the code.
  private var verifiedCode: String?
  private let api: any RentacuentaAPI
  private let now: () -> Date

  public init(api: any RentacuentaAPI, now: @escaping () -> Date = { Date() }) {
    self.api = api
    self.now = now
  }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var canRequestCode: Bool { Phone.isValid(phone) && !isWorking }
  public var canVerify: Bool { SMSCode.isValid(code) && !isWorking }
  public var isNameValid: Bool { !trimmedName.isEmpty && trimmedName.count <= 120 }
  public var canCompleteSignUp: Bool { isNameValid && signupToken != nil && !isWorking }
  public func canResend(at date: Date) -> Bool {
    guard let resendAvailableAt else { return false }
    return date >= resendAvailableAt && !isWorking
  }

  /// Errors belong to the step that caused them; each step clears them when it appears.
  public func clearError() { errorMessage = nil }

  /// Asks for a code for `phone`. Clears any code typed for an earlier request.
  public func requestCode() async -> Bool {
    guard canRequestCode else { return false }
    isWorking = true
    errorMessage = nil
    defer { isWorking = false }
    do {
      let request = try await api.requestCode(phone: Phone.normalize(phone))
      isNewUser = request.isNewUser
      demoCode = request.demoCode
      resendAvailableAt = now().addingTimeInterval(TimeInterval(request.resendAfterSeconds))
      code = ""
      signupToken = nil
      verifiedCode = nil
      return true
    } catch {
      errorMessage = Messages.forError(error)
      return false
    }
  }

  public func verify() async -> Next? {
    guard canVerify else { return nil }
    if signupToken != nil && code == verifiedCode {
      errorMessage = nil
      return .needsName
    }
    isWorking = true
    errorMessage = nil
    defer { isWorking = false }
    do {
      let outcome = try await api.verifyCode(phone: Phone.normalize(phone), code: code)
      switch outcome {
      case .signedIn(let auth):
        return .signedIn(auth)
      case .needsName(let token):
        signupToken = token
        verifiedCode = code
        return .needsName
      case .wrongCode, .expired, .unknown:
        errorMessage = Messages.verify(outcome)
        code = ""
        return nil
      }
    } catch {
      errorMessage = Messages.forError(error)
      return nil
    }
  }

  public func completeSignUp() async -> AuthSuccess? {
    guard canCompleteSignUp, let signupToken else { return nil }
    isWorking = true
    errorMessage = nil
    defer { isWorking = false }
    do {
      return try await api.completeSignUp(signupToken: signupToken, name: trimmedName)
    } catch {
      errorMessage = Messages.forError(error)
      return nil
    }
  }
}
