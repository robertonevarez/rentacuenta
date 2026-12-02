import Foundation
import Observation

/// Phone sign-in. The phone gets an SMS code; a known phone is signed in by the code, a new one adds
/// a name and gets an account. "Empezar" (`start`) is that one flow for new and returning people;
/// "Iniciar sesión" (`signIn`) stops at the phone step when the celular has no account and offers
/// "Crear cuenta" instead of sending the person on to a name step they didn't ask for.
@MainActor
@Observable
public final class PhoneSignInViewModel {
  public enum Mode: Hashable, Sendable {
    case start, signIn
  }

  public enum Next: Equatable, Sendable {
    case signedIn(AuthSuccess)
    case needsName
  }

  public let mode: Mode

  public var phone = "" {
    didSet { if phone != Phone.input(phone) { phone = Phone.input(phone) } }
  }
  public var code = "" {
    didSet { if code != Digits.sanitize(code, max: SMSCode.length) { code = Digits.sanitize(code, max: SMSCode.length) } }
  }
  public var name = ""
  public private(set) var isWorking = false
  public private(set) var errorMessage: String?
  /// Failed submits (a wrong or expired code, a server error); signing in needs no confirm.
  public private(set) var outcomes = SubmitOutcomes()
  public private(set) var isNewUser = false
  /// The fixed code while the backend runs in static (demo) SMS mode; nil once real SMS is on.
  public private(set) var demoCode: String?
  public private(set) var resendAvailableAt: Date?
  /// "Te mandamos un código nuevo." after a resend worked, until the next error or step.
  public private(set) var notice: String?
  /// Sign-in mode: the celular the server said has no account. Editing the celular clears it.
  private var noAccountPhone: String?

  private var signupToken: String?
  /// The code that produced `signupToken`. Coming back to the code step with it unchanged reuses the
  /// token, since the server has already spent the code.
  private var verifiedCode: String?
  /// Attempts left after the last wrong code, to tell "too many tries" from a code that timed out.
  private var lastAttemptsLeft: Int?
  private let api: any RentacuentaAPI
  private let now: () -> Date
  private let usesInviteCodes: Bool

  public init(
    api: any RentacuentaAPI, mode: Mode = .start, phone: String = "", usesInviteCodes: Bool = false,
    now: @escaping () -> Date = { Date() }
  ) {
    self.api = api
    self.usesInviteCodes = usesInviteCodes
    self.mode = mode
    self.now = now
    self.phone = Phone.input(phone)
  }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var canRequestCode: Bool { Phone.isValid(phone) && !isWorking && !hasNoAccount }
  /// Sign-in mode, after "Enviar código": this celular has no account, so the phone step says so and
  /// its action becomes "Crear cuenta" (the Empezar flow with this celular).
  public var hasNoAccount: Bool { mode == .signIn && noAccountPhone == phone }
  public var noAccountMessage: String? { hasNoAccount ? Messages.noAccount : nil }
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
      if mode == .signIn && request.isNewUser {
        noAccountPhone = phone
        return false
      }
      isNewUser = request.isNewUser
      demoCode = request.demoCode
      resendAvailableAt = now().addingTimeInterval(TimeInterval(request.resendAfterSeconds))
      if code == codeBefore { code = "" }
      signupToken = nil
      verifiedCode = nil
      lastAttemptsLeft = nil
      if isResend && !usesInviteCodes { notice = Messages.codeResent }
      return true
    } catch {
      errorMessage = Messages.forError(error)
      outcomes.fail()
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
        outcomes.fail()
        return nil
      case .expired:
        // The server says "expired" both for an old code and after the last wrong try. Either way
        // the only way on is a new code, so the countdown stops standing in the way.
        errorMessage =
          usesInviteCodes
          ? (lastAttemptsLeft == 1 ? Messages.inviteTooManyAttempts : Messages.inviteCodeExpired)
          : (lastAttemptsLeft == 1 ? Messages.tooManyAttempts : Messages.codeExpired)
        lastAttemptsLeft = nil
        resendAvailableAt = now()
        code = ""
        outcomes.fail()
        return nil
      case .unknown:
        errorMessage = Messages.verify(outcome)
        code = ""
        outcomes.fail()
        return nil
      }
    } catch {
      errorMessage = Messages.forError(error)
      outcomes.fail()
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
      outcomes.fail()
      return nil
    }
  }
}

/// "Iniciar sesión" while the backend runs static SMS (the demo): the seeded accounts, each signed in
/// with one tap through the same \`requestCode\` and \`verifyCode\` as the phone flow, with the code the
/// backend returns. Without accounts (live SMS, prod, or the list failed to load) the app shows the
/// phone flow in sign-in mode instead.
@MainActor
@Observable
public final class DemoSignInViewModel {
  public enum Next: Equatable, Sendable {
    case signedIn(AuthSuccess)
    /// The account can't be entered in one tap (it has no account yet, or no demo code came back):
    /// the phone flow takes over with this celular filled in.
    case phoneFlow(PhoneSignInViewModel.Mode, phone: String)
  }

  /// nil until the first answer arrives.
  public private(set) var accounts: [DemoAccount]?
  /// The account being signed in, for the progress on its row.
  public private(set) var workingPhone: String?
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()

  public var isWorking: Bool { workingPhone != nil }

  private let api: any RentacuentaAPI

  public init(api: any RentacuentaAPI) {
    self.api = api
  }

  /// Follows \`auth.demoAccounts\` until the caller's task is cancelled. A failure counts as no
  /// accounts, so sign-in falls back to the phone flow.
  public func watch() async {
    do {
      for try await list in api.demoAccounts() { accounts = list }
    } catch {}
    if accounts == nil { accounts = [] }
  }

  public func signIn(_ account: DemoAccount) async -> Next? {
    guard !isWorking else { return nil }
    workingPhone = account.phone
    errorMessage = nil
    defer { workingPhone = nil }
    do {
      let request = try await api.requestCode(phone: account.phone)
      if request.isNewUser { return .phoneFlow(.start, phone: account.phone) }
      guard let code = request.demoCode else { return .phoneFlow(.signIn, phone: account.phone) }
      let outcome = try await api.verifyCode(phone: account.phone, code: code)
      switch outcome {
      case .signedIn(let auth): return .signedIn(auth)
      case .needsName: return .phoneFlow(.start, phone: account.phone)
      case .wrongCode, .expired, .unknown:
        errorMessage = Messages.verify(outcome)
        outcomes.fail()
        return nil
      }
    } catch {
      errorMessage = Messages.forError(error)
      outcomes.fail()
      return nil
    }
  }
}
