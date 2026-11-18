import Foundation
import RentacuentaCore
import Security

/// Stores the raw session token. Never synced to iCloud and unavailable before first unlock.
struct KeychainSessionStore: SessionStore {
  private let service = "com.rentacuenta.session"
  private let account = "sessionToken"

  private var baseQuery: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
  }

  func load() -> String? {
    var query = baseQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  func save(_ token: String) throws {
    clear()
    var query = baseQuery
    query[kSecValueData as String] = Data(token.utf8)
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(query as CFDictionary, nil)
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }

  func clear() {
    SecItemDelete(baseQuery as CFDictionary)
  }
}
