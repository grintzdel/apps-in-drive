import Foundation
import Security

public enum Keychain {
  static let service = "AppDrive"
  static let accessKeyAccount = "access_key_id"
  static let secretAccount = "secret_access_key"

  public static func storageKeys() -> StorageKeys? {
    guard let key = read(accessKeyAccount), let secret = read(secretAccount) else { return nil }
    return StorageKeys(accessKeyID: key, secretAccessKey: secret)
  }

  public static func save(_ keys: StorageKeys) throws {
    try write(keys.accessKeyID, account: accessKeyAccount)
    try write(keys.secretAccessKey, account: secretAccount)
  }

  public static func deleteStorageKeys() {
    for account in [accessKeyAccount, secretAccount] {
      SecItemDelete(query(account) as CFDictionary)
    }
  }

  private static func query(_ account: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
  }

  private static func read(_ account: String) -> String? {
    var q = query(account)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func write(_ value: String, account: String) throws {
    SecItemDelete(query(account) as CFDictionary)
    var q = query(account)
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrLabel as String] = "AppDrive (\(account))"
    let status = SecItemAdd(q as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw EngineError(message: "trousseau : enregistrement impossible (\(status))")
    }
  }
}
