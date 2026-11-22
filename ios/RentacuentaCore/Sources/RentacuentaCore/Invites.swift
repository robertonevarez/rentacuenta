import Foundation

public enum InviteStatus: String, Decodable, Sendable {
  case pending, accepted, declined, revoked, expired

  public var label: String {
    switch self {
    case .pending: return "Pendiente"
    case .accepted: return "Aceptada"
    case .declined: return "Rechazada"
    case .revoked: return "Cancelada"
    case .expired: return "Vencida"
    }
  }

  public var tone: StatusTone {
    switch self {
    case .pending: return .warning
    case .accepted: return .success
    case .declined, .revoked, .expired: return .neutral
    }
  }
}

/// An invite the signed-in tenant sent to their landlord, from `invites.listMine`, newest first.
public struct SentInvite: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let landlordPhone: String
  public let landlordName: String?
  public let unitLabel: String
  public let rentCentavos: Int
  public let dueDay: Int
  public let startDate: String
  public let status: InviteStatus
  public let token: String
  public let url: String
  public let createdAt: Date
  public let expiresAt: Date
  public let respondedAt: Date?

  public init(
    id: String, landlordPhone: String, landlordName: String? = nil, unitLabel: String, rentCentavos: Int, dueDay: Int,
    startDate: String, status: InviteStatus, token: String, url: String, createdAt: Date, expiresAt: Date,
    respondedAt: Date? = nil
  ) {
    self.id = id
    self.landlordPhone = landlordPhone
    self.landlordName = landlordName
    self.unitLabel = unitLabel
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
    self.status = status
    self.token = token
    self.url = url
    self.createdAt = createdAt
    self.expiresAt = expiresAt
    self.respondedAt = respondedAt
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", landlordPhone, landlordName, unitLabel, rentCentavos, dueDay, startDate, status, token, url,
      createdAt, expiresAt, respondedAt
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    landlordPhone = try c.decode(String.self, forKey: .landlordPhone)
    landlordName = try c.decodeIfPresent(String.self, forKey: .landlordName)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    rentCentavos = try c.wireInt(.rentCentavos)
    dueDay = try c.wireInt(.dueDay)
    startDate = try c.decode(String.self, forKey: .startDate)
    status = InviteStatus(rawValue: try c.decode(String.self, forKey: .status)) ?? .expired
    token = try c.decode(String.self, forKey: .token)
    url = try c.decode(String.self, forKey: .url)
    createdAt = try c.wireDateIfPresent(.createdAt) ?? Date(timeIntervalSince1970: 0)
    expiresAt = try c.wireDateIfPresent(.expiresAt) ?? Date(timeIntervalSince1970: 0)
    respondedAt = try c.wireDateIfPresent(.respondedAt)
  }

  /// The landlord's name when the tenant gave it, else their celular.
  public var title: String {
    if let landlordName, !landlordName.isEmpty { return landlordName }
    return Phone.display(landlordPhone)
  }

  /// "Depto 3 · día 5"
  public var detail: String { "\(unitLabel) · día \(dueDay)" }
}

/// An invite to collect a tenant's rent, addressed to the signed-in person's celular, from
/// `invites.listForMe` (pending and unexpired only, newest first).
public struct ReceivedInvite: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let fromName: String
  public let fromPhone: String
  public let unitLabel: String
  public let rentCentavos: Int
  public let dueDay: Int
  public let startDate: String
  public let createdAt: Date
  public let expiresAt: Date

  public init(
    id: String, fromName: String, fromPhone: String, unitLabel: String, rentCentavos: Int, dueDay: Int,
    startDate: String, createdAt: Date, expiresAt: Date
  ) {
    self.id = id
    self.fromName = fromName
    self.fromPhone = fromPhone
    self.unitLabel = unitLabel
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
    self.createdAt = createdAt
    self.expiresAt = expiresAt
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", fromName, fromPhone, unitLabel, rentCentavos, dueDay, startDate, createdAt, expiresAt
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    fromName = try c.decode(String.self, forKey: .fromName)
    fromPhone = try c.decodeIfPresent(String.self, forKey: .fromPhone) ?? ""
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    rentCentavos = try c.wireInt(.rentCentavos)
    dueDay = try c.wireInt(.dueDay)
    startDate = try c.decode(String.self, forKey: .startDate)
    createdAt = try c.wireDateIfPresent(.createdAt) ?? Date(timeIntervalSince1970: 0)
    expiresAt = try c.wireDateIfPresent(.expiresAt) ?? Date(timeIntervalSince1970: 0)
  }
}

/// The result of `invites.create`.
public struct InviteCreated: Decodable, Sendable, Equatable {
  public let inviteId: String
  public let token: String
  public let url: String
  public let expiresAt: Date

  public init(inviteId: String, token: String, url: String, expiresAt: Date) {
    self.inviteId = inviteId
    self.token = token
    self.url = url
    self.expiresAt = expiresAt
  }

  enum CodingKeys: String, CodingKey { case inviteId, token, url, expiresAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    inviteId = try c.decode(String.self, forKey: .inviteId)
    token = try c.decode(String.self, forKey: .token)
    url = try c.decode(String.self, forKey: .url)
    expiresAt = try c.wireDateIfPresent(.expiresAt) ?? Date(timeIntervalSince1970: 0)
  }
}

/// The result of `invites.accept`.
public struct InviteAccepted: Decodable, Sendable, Equatable {
  public let leaseId: String
  public let unitId: String
  public let tenantId: String

  public init(leaseId: String, unitId: String, tenantId: String) {
    self.leaseId = leaseId
    self.unitId = unitId
    self.tenantId = tenantId
  }
}

public struct NewInvite: Sendable, Equatable {
  public var landlordPhone: String
  public var landlordName: String?
  public var unitLabel: String
  public var rentCentavos: Int
  public var dueDay: Int
  public var startDate: String

  public init(
    landlordPhone: String, landlordName: String? = nil, unitLabel: String, rentCentavos: Int, dueDay: Int,
    startDate: String
  ) {
    self.landlordPhone = landlordPhone
    self.landlordName = landlordName
    self.unitLabel = unitLabel
    self.rentCentavos = rentCentavos
    self.dueDay = dueDay
    self.startDate = startDate
  }
}
