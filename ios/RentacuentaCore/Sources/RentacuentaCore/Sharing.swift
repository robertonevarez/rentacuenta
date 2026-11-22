import Foundation

/// The text a tenant accepts before creating a lender link, from `shareLinks.consent`.
public struct ShareConsent: Decodable, Sendable, Equatable {
  public let version: String
  public let text: String

  public init(version: String, text: String) {
    self.version = version
    self.text = text
  }
}

public enum ShareLinkStatus: String, Decodable, Sendable {
  case active, expired, revoked

  public var label: String {
    switch self {
    case .active: return "Activo"
    case .expired: return "Vencido"
    case .revoked: return "Desactivado"
    }
  }

  public var tone: StatusTone { self == .active ? .success : .neutral }
}

/// A lender link (`/r/<token>`), from `shareLinks.listMine`, newest first.
public struct ShareLinkItem: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let label: String?
  public let token: String
  public let url: String
  public let status: ShareLinkStatus
  public let createdAt: Date
  public let expiresAt: Date
  public let revokedAt: Date?
  public let viewCount: Int
  public let lastViewedAt: Date?

  public init(
    id: String, label: String? = nil, token: String, url: String, status: ShareLinkStatus, createdAt: Date,
    expiresAt: Date, revokedAt: Date? = nil, viewCount: Int = 0, lastViewedAt: Date? = nil
  ) {
    self.id = id
    self.label = label
    self.token = token
    self.url = url
    self.status = status
    self.createdAt = createdAt
    self.expiresAt = expiresAt
    self.revokedAt = revokedAt
    self.viewCount = viewCount
    self.lastViewedAt = lastViewedAt
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", label, token, url, status, createdAt, expiresAt, revokedAt, viewCount, lastViewedAt
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    label = try c.decodeIfPresent(String.self, forKey: .label)
    token = try c.decode(String.self, forKey: .token)
    url = try c.decode(String.self, forKey: .url)
    // A status this build doesn't know can't be trusted to work, so it reads as unavailable.
    status = ShareLinkStatus(rawValue: try c.decode(String.self, forKey: .status)) ?? .revoked
    createdAt = try c.wireDateIfPresent(.createdAt) ?? Date(timeIntervalSince1970: 0)
    expiresAt = try c.wireDateIfPresent(.expiresAt) ?? Date(timeIntervalSince1970: 0)
    revokedAt = try c.wireDateIfPresent(.revokedAt)
    viewCount = try c.wireIntIfPresent(.viewCount) ?? 0
    lastViewedAt = try c.wireDateIfPresent(.lastViewedAt)
  }

  /// The tenant's label ("Banco X"), or "Enlace del 20 nov".
  public var title: String {
    if let label, !label.isEmpty { return label }
    return "Enlace del \(MXDate.short(MXDate.string(from: createdAt)))"
  }

  /// "Vence el 20 dic · 3 vistas", "Venció el 20 dic · 1 vista", "Desactivado · Sin vistas".
  public var detail: String {
    let expiry = MXDate.short(MXDate.string(from: expiresAt))
    switch status {
    case .active: return "Vence el \(expiry) · \(viewsText)"
    case .expired: return "Venció el \(expiry) · \(viewsText)"
    case .revoked: return "Desactivado · \(viewsText)"
    }
  }

  /// "Sin vistas", "1 vista", "3 vistas"
  public var viewsText: String {
    switch viewCount {
    case 0: return "Sin vistas"
    case 1: return "1 vista"
    default: return "\(viewCount) vistas"
    }
  }
}

/// The result of `shareLinks.create`.
public struct ShareLinkCreated: Decodable, Sendable, Equatable {
  public let shareLinkId: String
  public let token: String
  public let url: String
  public let expiresAt: Date

  public init(shareLinkId: String, token: String, url: String, expiresAt: Date) {
    self.shareLinkId = shareLinkId
    self.token = token
    self.url = url
    self.expiresAt = expiresAt
  }

  enum CodingKeys: String, CodingKey { case shareLinkId, token, url, expiresAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    shareLinkId = try c.decode(String.self, forKey: .shareLinkId)
    token = try c.decode(String.self, forKey: .token)
    url = try c.decode(String.self, forKey: .url)
    expiresAt = try c.wireDateIfPresent(.expiresAt) ?? Date(timeIntervalSince1970: 0)
  }
}

/// The tenant page of a lease (`/t/<token>`), from `tenantLinks.getForLease` and `regenerate`.
public struct TenantLink: Decodable, Sendable, Equatable {
  public let token: String
  public let url: String
  public let createdAt: Date

  public init(token: String, url: String, createdAt: Date) {
    self.token = token
    self.url = url
    self.createdAt = createdAt
  }

  enum CodingKeys: String, CodingKey { case token, url, createdAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    token = try c.decode(String.self, forKey: .token)
    url = try c.decode(String.self, forKey: .url)
    createdAt = try c.wireDateIfPresent(.createdAt) ?? Date(timeIntervalSince1970: 0)
  }
}
