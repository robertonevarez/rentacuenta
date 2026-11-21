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
  /// "Te mandamos un código nuevo." after a resend worked, until the next error or step.
  public private(set) var notice: String?

  private var signupToken: String?
  /// The code that produced `signupToken`. Coming back to the code step with it unchanged reuses the
  /// token, since the server has already spent the code.
  private var verifiedCode: String?
  /// Attempts left after the last wrong code, to tell "too many tries" from a code that timed out.
  private var lastAttemptsLeft: Int?
  private let api: any RentacuentaAPI
  private let now: () -> Date

  public init(api: any RentacuentaAPI, now: @escaping () -> Date = { Date() }) {
    self.api = api
    self.now = now
  }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var canRequestCode: Bool { Phone.isValid(phone) && !isWorking }
  public var canVerify: Bool { SMSCode.isValid(code) && !isWorking }
  public var isNameValid: Bool { !trimmedName.isEmpty && TextLimit.fits(name, TextLimit.personName) }
  public var nameHint: String? { TextLimit.hint(name, TextLimit.personName) }

  /// Why "Enviar código" is off while the celular is incomplete or impossible.
  public var phoneHint: String? { Messages.phoneHint(for: phone) }
  public var canCompleteSignUp: Bool { isNameValid && signupToken != nil && !isWorking }
  public func canResend(at date: Date) -> Bool {
    guard let resendAvailableAt else { return false }
    return date >= resendAvailableAt && !isWorking
  }

  /// Errors belong to the step that caused them; each step clears them when it appears.
  public func clearError() {
    errorMessage = nil
    notice = nil
  }

  /// Asks for a code for `phone`. Clears a code typed for an earlier request, but not one typed or
  /// autofilled while this request was on its way.
  public func requestCode() async -> Bool {
    guard canRequestCode else { return false }
    let isResend = resendAvailableAt != nil
    let codeBefore = code
    isWorking = true
    errorMessage = nil
    notice = nil
    defer { isWorking = false }
    do {
      let request = try await api.requestCode(phone: Phone.normalize(phone))
      isNewUser = request.isNewUser
      demoCode = request.demoCode
      resendAvailableAt = now().addingTimeInterval(TimeInterval(request.resendAfterSeconds))
      if code == codeBefore { code = "" }
      signupToken = nil
      verifiedCode = nil
      lastAttemptsLeft = nil
      if isResend { notice = Messages.codeResent }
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
    notice = nil
    defer { isWorking = false }
    do {
      let outcome = try await api.verifyCode(phone: Phone.normalize(phone), code: code)
      switch outcome {
      case .signedIn(let auth):
        return .signedIn(auth)
      case .needsName(let token):
        signupToken = token
        verifiedCode = code
        lastAttemptsLeft = nil
        return .needsName
      case .wrongCode(let left):
        errorMessage = Messages.verify(outcome)
        lastAttemptsLeft = left
        code = ""
        return nil
      case .expired:
        // The server says "expired" both for an old code and after the last wrong try. Either way
        // the only way on is a new code, so the countdown stops standing in the way.
        errorMessage = lastAttemptsLeft == 1 ? Messages.tooManyAttempts : Messages.codeExpired
        lastAttemptsLeft = nil
        resendAvailableAt = now()
        code = ""
        return nil
      case .unknown:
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
      if (error as? APIError)?.code == "CODIGO_VENCIDO" {
        // Fixed only on the code step: the verified code is spent, so a new one is needed.
        self.signupToken = nil
        verifiedCode = nil
        resendAvailableAt = now()
        errorMessage = Messages.signupExpired
      } else {
        errorMessage = Messages.forError(error)
      }
      return nil
    }
  }
}
