import Foundation
import RentacuentaCore
import Security

/// Stores the raw session token. Never synced to iCloud and unavailable before first unlock.
struct KeychainSessionStore: SessionStore {
  private let service = "com.rentacuenta.session"
  /// One per backend mode, so the demo never overwrites the real session.
  var account = "sessionToken"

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

  /// Throws when the token can't be kept; `AppModel` then warns that the next launch asks to sign in.
  func save(_ token: String) throws {
    clear()
    var query = baseQuery
    query[kSecValueData as String] = Data(token.utf8)
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    var status = SecItemAdd(query as CFDictionary, nil)
    if status == errSecDuplicateItem {
      // The delete above can fail (for example while the device is locked); overwrite instead.
      let update: [String: Any] = [kSecValueData as String: Data(token.utf8)]
      status = SecItemUpdate(baseQuery as CFDictionary, update as CFDictionary)
    }
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }

  func clear() {
    SecItemDelete(baseQuery as CFDictionary)
  }
}
