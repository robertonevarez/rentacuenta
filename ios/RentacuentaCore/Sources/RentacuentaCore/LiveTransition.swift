import Foundation

/// Counts the items on screen that reach a state while a screen watches them live: a charge that
/// turns paid, a CLABE that turns "Activa". Only ids that an earlier value showed still waiting
/// count, so the first value after a subscription starts (or restarts), a new month's charges and a
/// newly added item never do. A screen plays its haptic when `count` grows while it is on screen.
public struct LiveTransition: Equatable, Sendable {
  /// How many watched items reached the state since the screen was created.
  public private(set) var count = 0
  /// The ids the last value showed waiting; nil until a value arrives after `reset()`.
  private var waiting: Set<String>?

  public init() {}

  /// The next value is only a baseline. Call it whenever the subscriptions start again.
  public mutating func reset() { waiting = nil }

  /// - Parameters:
  ///   - waiting: the ids now shown in the earlier state (unpaid, in validation).
  ///   - reached: the ids now in the state that counts (paid with CoDi®, active).
  /// - Returns: how many of the ids waiting in the last value reached it in this one.
  @discardableResult
  public mutating func observe(waiting nowWaiting: Set<String>, reached: Set<String>) -> Int {
    defer { waiting = nowWaiting }
    guard let waiting else { return 0 }
    let arrived = waiting.intersection(reached).count
    count += arrived
    return arrived
  }
}

extension LiveTransition {
  /// Charges that turn paid with CoDi®. One the landlord marks paid without CoDi® is their own action,
  /// confirmed where they saved it, so it just stops waiting.
  @discardableResult
  public mutating func observe(charges: [ChargeRow]) -> Int {
    observe(
      waiting: Set(charges.filter { $0.status != .paid }.map(\.id)),
      reached: Set(charges.filter { $0.badgeKind == .paid }.map(\.id)))
  }

  /// A rental's months and extras that turn paid with CoDi®, as `observe(charges:)`.
  @discardableResult
  public mutating func observe(leaseCharges: [LeaseCharge]) -> Int {
    observe(
      waiting: Set(leaseCharges.filter { $0.status != .paid }.map(\.id)),
      reached: Set(leaseCharges.filter { $0.badge == .paid }.map(\.id)))
  }

  /// CLABEs that CoDi® validates: from registering or in validation to "Activa". One that fails just
  /// stops waiting.
  @discardableResult
  public mutating func observe(accounts: [BankAccount]) -> Int {
    observe(
      waiting: Set(accounts.filter { $0.status.isUsable && $0.status != .active }.map(\.id)),
      reached: Set(accounts.filter { $0.status == .active }.map(\.id)))
  }
}

/// The results of the submits a person makes on one screen or flow ("Crear cobro", "Guardar", the
/// SMS code), counted so the screen plays one confirm per success and one failure per error. Only a
/// submit the person started counts; live data and loading never do.
public struct SubmitOutcomes: Equatable, Sendable {
  public private(set) var successes = 0
  public private(set) var failures = 0

  public init() {}

  public mutating func succeed() { successes += 1 }
  public mutating func fail() { failures += 1 }
}
