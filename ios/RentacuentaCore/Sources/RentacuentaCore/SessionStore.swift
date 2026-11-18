import Foundation

public protocol SessionStore: Sendable {
  func load() -> String?
  func save(_ token: String) throws
  func clear()
}

public final class InMemorySessionStore: SessionStore, @unchecked Sendable {
  private let lock = NSLock()
  private var token: String?

  public init(token: String? = nil) { self.token = token }

  public func load() -> String? { lock.withLock { token } }
  public func save(_ token: String) throws { lock.withLock { self.token = token } }
  public func clear() { lock.withLock { token = nil } }
}
