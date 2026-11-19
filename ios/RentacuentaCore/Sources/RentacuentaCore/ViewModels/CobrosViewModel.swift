import Foundation
import Observation

/// Landlord home. Combines this month's charges with the setup data so the empty state can
/// show the next step.
@MainActor
@Observable
public final class CobrosViewModel {
  public enum Content: Equatable {
    case loading
    case setup([SetupStep])
    case list
  }

  public struct SetupStep: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case clabe, unit, tenant, lease }
    public let kind: Kind
    public let title: String
    public let done: Bool
    public var id: String { kind.rawValue }
  }

  public internal(set) var page: ChargesPage?
  public internal(set) var leases: [LeaseItem]?
  public internal(set) var units: [UnitItem]?
  public internal(set) var tenants: [TenantItem]?
  public internal(set) var accounts: [BankAccount]?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []

  public init(session: SessionContext) { self.session = session }

  public var content: Content {
    guard let leases, let units, let tenants, let accounts, page != nil else { return .loading }
    if leases.isEmpty {
      return .setup([
        SetupStep(kind: .clabe, title: "Agrega tu CLABE", done: accounts.contains { $0.status.isUsable }),
        SetupStep(kind: .unit, title: "Agrega una unidad", done: !units.isEmpty),
        SetupStep(kind: .tenant, title: "Agrega a tu inquilino", done: !tenants.isEmpty),
        SetupStep(kind: .lease, title: "Crea el contrato", done: false),
      ])
    }
    return .list
  }

  /// The step the empty state offers as its one primary action. A CLABE that is registered but
  /// still waiting for CoDi to validate it counts as handled, so the button moves on to the unit;
  /// a rejected one does not.
  public var nextStep: SetupStep? {
    guard case .setup(let steps) = content else { return nil }
    let clabeInProgress = (accounts ?? []).contains { $0.status != .registerFailed && $0.status != .error }
    return steps.first { !$0.done && !($0.kind == .clabe && clabeInProgress) }
  }

  public var rows: [ChargeRow] { page?.rows ?? [] }

  /// Active leases with no charge this month, for example ones that start next month.
  public var upcomingLeases: [LeaseItem] {
    let charged = Set(rows.map(\.leaseId))
    return (leases ?? []).filter { $0.status == "active" && !charged.contains($0.id) }
  }

  public var monthTitle: String { page.map { MXDate.monthTitle($0.period).capitalized(with: Money.locale) } ?? "" }

  public var totalCentavos: Int { rows.reduce(0) { $0 + $1.amountCentavos } }
  public var paidCentavos: Int { rows.filter { $0.status == .paid }.reduce(0) { $0 + $1.amountCentavos } }

  /// The account the home screen highlights: the newest one, since a retry creates a new row.
  public var primaryAccount: BankAccount? { accounts?.first }

  public func start() {
    guard tasks.isEmpty else { return }
    let api = session.api, token = session.token
    tasks = [
      Task { [weak self] in
        do { for try await v in api.charges(token: token, period: nil) { self?.page = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.leases(token: token) { self?.leases = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.units(token: token) { self?.units = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.tenants(token: token) { self?.tenants = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.bankAccounts(token: token) { self?.accounts = v } } catch { self?.fail(error) }
      },
    ]
  }

  public func stop() {
    tasks.forEach { $0.cancel() }
    tasks = []
  }

  private func fail(_ error: Error) {
    guard !(error is CancellationError) else { return }
    errorMessage = session.onError(error)
  }
}
