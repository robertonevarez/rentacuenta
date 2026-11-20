import Foundation
import Observation

/// The "Cobrar ahora" sheet (landlord: CoDi request to the tenant's celular, or a QR code to show)
/// and the "Pagar" sheet (tenant: CoDi request to your own celular). After sending, it watches the
/// attempt live until it is paid, expires or fails.
@MainActor
@Observable
public final class PaymentSheetViewModel {
  public enum Role: Sendable, Equatable { case collect, pay }

  public enum Phase: Sendable, Equatable {
    /// Landlord: choosing push or QR. Tenant: confirming the request to their celular.
    case ready
    /// The request is being created, or Pey hasn't accepted it yet.
    case sending
    /// Waiting for the payer; has a countdown.
    case pending
    case paid
    case expired
    /// CoDi refused the request; the message says why.
    case failed(String)
  }

  public let role: Role
  public let target: PaymentTarget
  /// The backend runs fake Pey: "Simular pago" is offered while a request is pending.
  public let fakePey: Bool
  public private(set) var method: AttemptKind?
  public private(set) var attempt: PaymentAttempt?
  public private(set) var isSending = false
  public private(set) var isSimulating = false
  /// A mutation or subscription error ("Esta renta ya está pagada."), shown under the actions.
  public private(set) var errorMessage: String?
  private var attemptId: String?

  private let session: SessionContext
  private let now: @Sendable () -> Date
  @ObservationIgnored private let queries = LiveQueries()

  public init(
    session: SessionContext, role: Role, target: PaymentTarget, fakePey: Bool = false,
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.session = session
    self.role = role
    self.target = target
    self.fakePey = fakePey
    self.now = now
  }

  // MARK: State

  public func phase(at date: Date) -> Phase {
    if isSending { return .sending }
    guard attemptId != nil else { return .ready }
    guard let attempt else { return .sending }
    if attempt.isPaid { return .paid }
    switch attempt.status {
    case .paid: return .paid
    case .failed: return .failed(Messages.attemptFailure(attempt.failureCode))
    case .expired: return .expired
    case .created: return .sending
    case .pending:
      // The backend's expiry job may run a little after the deadline; the countdown shouldn't sit at 0:00.
      if let expiresAt = attempt.expiresAt, expiresAt <= date { return .expired }
      return .pending
    }
  }

  public var phase: Phase { phase(at: now()) }

  /// Seconds left on the pending request, never negative; nil before Pey gives a deadline.
  public func remainingSeconds(at date: Date) -> Int? {
    guard let expiresAt = attempt?.expiresAt else { return nil }
    return max(0, Int(expiresAt.timeIntervalSince(date).rounded(.up)))
  }

  /// "Vence en 9:42"
  public func countdownText(at date: Date) -> String? {
    remainingSeconds(at: date).map { "Vence en \(Self.clock($0))" }
  }

  /// 582 -> "9:42"
  nonisolated public static func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
  }

  public var amountText: String { Money.format(centavos: attempt?.amountCentavos ?? target.amountCentavos) }

  /// "Ana" from "Ana López", for the sentences of the sheet.
  public var firstName: String {
    let name = attempt.map(\.tenantName).flatMap { $0.isEmpty ? nil : $0 } ?? target.name
    return name.split(separator: " ").first.map(String.init) ?? name
  }

  /// The QR to show the payer, once Pey has made it.
  public var qrString: String? { attempt?.kind == .qr ? attempt?.qrString : nil }

  /// The question at the top while choosing; status phases speak through their own heading.
  public var question: String {
    role == .collect ? "¿Cómo quieres cobrar?" : "¿Te enviamos la solicitud?"
  }

  /// The main line of each phase.
  public func headline(for phase: Phase) -> String {
    switch phase {
    case .ready: return question
    case .sending: return method == .qr ? "Preparando el código…" : "Enviando la solicitud…"
    case .pending:
      switch (role, method) {
      case (.collect, .qr?): return "Muéstrale este código. Lo escanea con la app de su banco."
      case (.collect, _): return "Le enviamos la solicitud a \(firstName)."
      case (.pay, _): return "Abre la app de tu banco para aprobar el pago."
      }
    case .paid: return "Pagado"
    case .expired: return "La solicitud venció."
    case .failed(let message): return message
    }
  }

  /// One quiet line under a finished request.
  public func detail(for phase: Phase) -> String? {
    switch phase {
    case .paid: return role == .collect ? "\(firstName) pagó \(amountText)." : "Tu renta de \(amountText) quedó pagada."
    case .expired:
      return role == .collect && method != .qr
        ? "\(firstName) no la aprobó a tiempo." : nil
    default: return nil
    }
  }

  /// The button that tries again after an expired or failed request.
  public var retryTitle: String {
    switch (role, method) {
    case (.collect, .qr?): return "Mostrar otro código"
    default: return "Enviar de nuevo"
    }
  }

  public func canSimulate(at date: Date) -> Bool { fakePey && phase(at: date) == .pending }

  // MARK: Actions

  /// Resumes the charge's open request, if it has one, instead of sending another.
  public func start() {
    guard attemptId == nil, let latest = target.latestAttempt, latest.isOpen(at: now()),
      let kind = AttemptKind(rawValue: latest.kind)
    else { return }
    // A tenant's sheet only follows requests to their own celular, never the landlord's QR.
    if role == .pay && kind != .push { return }
    method = kind
    watch(latest.id)
  }

  public func stop() { queries.cancel() }

  /// Sends the request: \`push\` or \`qr\` when collecting; the tenant's sheet always sends a push.
  public func send(_ kind: AttemptKind = .push) async {
    guard !isSending else { return }
    let kind: AttemptKind = role == .pay ? .push : kind
    isSending = true
    errorMessage = nil
    method = kind
    defer { isSending = false }
    do {
      let id =
        role == .collect
        ? try await session.api.cobrarAhora(token: session.token, chargeId: target.chargeId, kind: kind)
        : try await session.api.pagarPush(token: session.token, chargeId: target.chargeId)
      watch(id)
    } catch {
      errorMessage = session.onError(error)
      if role == .collect { method = nil }
    }
  }

  /// After an expired or failed request: the same way again.
  public func retry() async {
    await send(method ?? .push)
  }

  /// Back to the choice of push or QR.
  public func reset() {
    queries.cancel()
    attemptId = nil
    attempt = nil
    method = nil
    errorMessage = nil
  }

  public func simulate() async {
    guard let attemptId, !isSimulating else { return }
    isSimulating = true
    errorMessage = nil
    defer { isSimulating = false }
    do {
      try await session.api.simulatePayment(token: session.token, attemptId: attemptId)
    } catch {
      errorMessage = session.onError(error)
    }
  }

  private func watch(_ id: String) {
    queries.cancel()
    attemptId = id
    attempt = nil
    queries.add(
      session.api.attempt(token: session.token, attemptId: id),
      onValue: { [weak self] value in
        guard let self, self.attemptId == value.id else { return }
        self.attempt = value
        self.method = value.kind
      },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }
}
