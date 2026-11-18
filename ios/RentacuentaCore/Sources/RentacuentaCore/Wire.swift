import Foundation

/// Argument values allowed over the wire. Numbers are always Double because Convex
/// `v.number()` rejects the int64 encoding a Swift `Int` would produce.
public enum WireValue: Sendable, Equatable {
  case string(String)
  case number(Double)
  case bool(Bool)
}

public typealias WireArgs = [String: WireValue]

public enum APIError: Error, Equatable, Sendable {
  /// A `ConvexError` code thrown by a backend function, for example "NO_AUTORIZADO".
  case app(code: String)
  case server(message: String)
  case decoding(String)
  case notConfigured

  public static let unauthorizedCode = "NO_AUTORIZADO"

  public var code: String? {
    if case .app(let code) = self { return code }
    return nil
  }

  public var isUnauthorized: Bool { code == Self.unauthorizedCode }
}

extension Error {
  public var isUnauthorized: Bool { (self as? APIError)?.isUnauthorized ?? false }
}

/// The minimal Convex surface the app needs. The app target implements it with ConvexMobile.
public protocol ConvexTransport: Sendable {
  func mutation<T: Decodable & Sendable>(_ name: String, args: WireArgs) async throws -> T
  func subscribe<T: Decodable & Sendable>(_ name: String, args: WireArgs) -> AsyncThrowingStream<T, Error>
}

/// Decodes JSON `null` (the result of backend functions that return nothing).
public struct WireNull: Decodable, Sendable {
  public init(from decoder: Decoder) throws {}
}

extension KeyedDecodingContainer {
  func wireInt(_ key: Key) throws -> Int {
    Money.centavos(fromWire: try decode(Double.self, forKey: key))
  }

  func wireIntIfPresent(_ key: Key) throws -> Int? {
    try decodeIfPresent(Double.self, forKey: key).map(Money.centavos(fromWire:))
  }

  func wireDateIfPresent(_ key: Key) throws -> Date? {
    try decodeIfPresent(Double.self, forKey: key).map { Date(timeIntervalSince1970: $0 / 1000) }
  }
}
