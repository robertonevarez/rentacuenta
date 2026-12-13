import Foundation
import Observation

/// The "Cobrar ahora" sheet (landlord: CoDi® request to the tenant's celular, or a QR code to show)
/// and the "Pagar renta" sheet (tenant: CoDi® request to your own celular). After sending, it watches
/// the attempt live until it is paid, expires or fails. The header (month, property, amount and the
/// other person) stays the same in every phase; only the middle and the actions change.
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
    /// CoDi® refused the request; the message says why.
    case failed(String)
  }

  public let role: Role
  public let target: PaymentTarget
  /// The backend runs fake Pey: "Simular pago (prueba)" is offered while a request is pending.
  public let fakePey: Bool
  public private(set) var method: AttemptKind?
  public private(set) var attempt: PaymentAttempt?
  public private(set) var isSending = false
  public private(set) var isSimulating = false
  public private(set) var isLoadingReceipt = false
  /// A mutation or subscription error ("Esta renta ya está pagada."), shown under the middle area.
  public private(set) var errorMessage: String?
  /// A CoDi® request sent to the tenant's celular ("Cobrar ahora"), and every send or request that
  /// failed. A QR shows itself and the tenant's own bank app buzzes for theirs, so neither confirms.
  public private(set) var outcomes = SubmitOutcomes()
  /// When this sheet first saw the request paid, for backends that don't send `paidAt`.
  private var seenPaidAt: Date?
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

  /// The QR to show the payer, once Pey has made it.
  public var qrString: String? { attempt?.kind == .qr ? attempt?.qrString : nil }

  /// When the request was paid: CoDi®'s time when the backend sends it, otherwise when this sheet saw it.
  public var paidAt: Date? { attempt?.paidAt ?? seenPaidAt }

  // MARK: Header (the same in every phase)

  /// The inline navigation title.
  public var title: String {
    if role == .collect { return "Cobrar ahora" }
    return target.isExtra ? "Pagar cobro" : "Pagar renta"
  }

  public var amountText: String { Money.format(centavos: amountCentavos) }

  private var amountCentavos: Int { attempt?.amountCentavos ?? target.amountCentavos }

  private var unitLabel: String {
    target.unitLabel.isEmpty ? attempt?.unitLabel ?? "" : target.unitLabel
  }

  /// What is being paid: "Renta de noviembre", or the extra's name ("Agua").
  private var concept: String { target.extraLabel ?? "Renta de \(MXDate.monthName(target.period))" }

  /// "Renta de noviembre · Depto 3" or "Agua · Depto 3"
  public var contextLine: String {
    unitLabel.isEmpty ? concept : "\(concept) · \(unitLabel)"
  }

  /// The other person: "De Ana López" (who pays the landlord) or "Para Carlos Ramírez" (who receives it).
  public var counterpartLine: String? {
    guard !counterpartName.isEmpty else { return nil }
    return role == .collect ? "De \(counterpartName)" : "Para \(counterpartName)"
  }

  /// The header read as one sentence: "Renta de noviembre, Depto 3, 12,500 pesos, de Ana López".
  public var headerAccessibilityLabel: String {
    var parts = [concept]
    if !unitLabel.isEmpty { parts.append(unitLabel) }
    parts.append(Money.spoken(centavos: amountCentavos))
    if !counterpartName.isEmpty { parts.append((role == .collect ? "de " : "para ") + counterpartName) }
    return parts.joined(separator: ", ")
  }

  private var counterpartName: String {
    if role == .collect, let name = attempt?.tenantName, !name.isEmpty { return name }
    return target.name
  }

  /// "Ana" from "Ana López", for the sentences of the sheet.
  public var firstName: String {
    let name = attempt.map(\.tenantName).flatMap { $0.isEmpty ? nil : $0 } ?? target.name
    return name.split(separator: " ").first.map(String.init) ?? name
  }

  // MARK: Middle area

  /// The label over the landlord's two choices; the tenant has no choice to make.
  public var question: String? { role == .collect ? "¿Cómo quieres cobrar?" : nil }

  /// Under "Enviar a su celular".
  public var pushChoiceDetail: String {
    target.phone.isEmpty
      ? "Le llega una solicitud de CoDi® a su celular."
      : "Le llega una solicitud de CoDi® al \(Phone.display(target.phone))."
  }

  /// Under "Mostrar código QR".
  public let qrChoiceDetail = "Lo escanea aquí con la app de su banco."

  /// What the tenant confirms before sending.
  public var payPrompt: String {
    target.phone.isEmpty
      ? "Te llega una solicitud de CoDi® a tu celular y la apruebas en la app de tu banco."
      : "Te llega una solicitud de CoDi® al \(Phone.display(target.phone)) y la apruebas en la app de tu banco."
  }

  /// The main line of each phase.
  public func headline(for phase: Phase) -> String {
    switch phase {
    case .ready: return question ?? payPrompt
    case .sending: return method == .qr ? "Preparando el código…" : "Enviando la solicitud…"
    case .pending: return method == .qr ? "Muéstrale este código." : "Esperando el pago…"
    case .paid: return "Pagado"
    case .expired: return "La solicitud venció."
    case .failed(let message): return message
    }
  }

  /// The quiet line under the headline: the next step while waiting, who paid and when, why it expired.
  public func detail(for phase: Phase) -> String? {
    switch phase {
    case .pending:
      switch (role, method) {
      case (.collect, .qr?): return "Lo escanea con la app de su banco."
      case (.collect, _): return "Pídele a \(firstName) que la apruebe en la app de su banco."
      case (.pay, _): return "Abre la app de tu banco para aprobar el pago."
      }
    case .paid:
      let who = role == .collect ? "\(firstName) pagó" : "Pagaste"
      return paidAt.map { "\(who) · \(MXDate.dayAndTime($0))" } ?? who
    case .expired:
      return role == .collect && method != .qr ? "\(firstName) no la aprobó a tiempo." : nil
    default: return nil
    }
  }

  /// The reassurance under a pending request.
  public var waitingNote: String {
    guard role == .collect else { return target.isExtra ? "Puedes cerrar. Se marca pagado solo." : "Puedes cerrar. Se marca pagada sola." }
    return target.isExtra ? "Puedes cerrar. El cobro se marca pagado solo." : "Puedes cerrar. La renta se marca pagada sola."
  }

  /// What VoiceOver announces when the sheet reaches a phase; nil for the ones the person started.
  public func announcement(for phase: Phase) -> String? {
    switch phase {
    case .ready, .sending: return nil
    case .pending, .paid, .expired:
      return [headline(for: phase), detail(for: phase)].compactMap { $0 }.joined(separator: " ")
    case .failed(let message): return message
    }
  }

  // MARK: Actions after a request ends

  /// The primary button after an expired or failed request: the same way again.
  public func retryTitle(for phase: Phase) -> String {
    if case .failed = phase { return "Intentar de nuevo" }
    return role == .collect && method == .qr ? "Mostrar otro código" : "Enviar de nuevo"
  }

  /// The landlord's other way to collect after an expired or failed request; the tenant has only one.
  public func alternative(for phase: Phase) -> AttemptKind? {
    guard role == .collect, let method else { return nil }
    switch phase {
    case .expired, .failed: return method == .qr ? .push : .qr
    default: return nil
    }
  }

  /// "Mostrar código QR" or "Enviar a su celular".
  public func title(for kind: AttemptKind) -> String {
    kind == .qr ? "Mostrar código QR" : "Enviar a su celular"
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

  /// Sends the request: `push` or `qr` when collecting; the tenant's sheet always sends a push.
  public func send(_ kind: AttemptKind = .push) async {
    guard !isSending else { return }
    let kind: AttemptKind = role == .pay ? .push : kind
    let previous = method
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
      if role == .collect && kind == .push { outcomes.succeed() }
    } catch {
      errorMessage = session.onError(error)
      // The request on screen (if any) is still the one the sheet shows.
      method = previous
      outcomes.fail()
    }
  }

  /// After an expired or failed request: the same way again.
  public func retry() async {
    await send(method ?? .push)
  }

  /// After an expired or failed request: the landlord's other way.
  public func switchMethod() async {
    guard let other = alternative(for: phase) else { return }
    await send(other)
  }

  /// Back to the choice of push or QR.
  public func reset() {
    queries.cancel()
    attemptId = nil
    attempt = nil
    method = nil
    seenPaidAt = nil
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

  /// The paid charge's receipt, for "Ver recibo"; nil (with `errorMessage` set) when it fails.
  public func receipt() async -> Receipt? {
    guard phase == .paid, !isLoadingReceipt else { return nil }
    isLoadingReceipt = true
    errorMessage = nil
    defer { isLoadingReceipt = false }
    do {
      for try await receipt in session.api.receipt(token: session.token, chargeId: target.chargeId) {
        return receipt
      }
      errorMessage = Messages.generic
    } catch {
      errorMessage = session.onError(error)
    }
    return nil
  }

  private func watch(_ id: String) {
    queries.cancel()
    attemptId = id
    attempt = nil
    seenPaidAt = nil
    queries.add(
      session.api.attempt(token: session.token, attemptId: id),
      onValue: { [weak self] value in
        guard let self, self.attemptId == value.id else { return }
        if value.isPaid && self.seenPaidAt == nil { self.seenPaidAt = self.now() }
        if value.status == .failed && self.attempt?.status != .failed { self.outcomes.fail() }
        self.attempt = value
        // A late update from the request being replaced must not undo the method just chosen.
        if !self.isSending { self.method = value.kind }
      },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }
}
