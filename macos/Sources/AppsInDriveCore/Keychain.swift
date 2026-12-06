import Foundation
import Security

public enum Keychain {
  public static let service = "apps-in-drive"
  public static let legacyService = "AppDrive"
  static let accessKeyAccount = "access_key_id"
  static let secretAccount = "secret_access_key"

  public static func storageKeys(service: String = service) -> StorageKeys? {
    guard let key = read(accessKeyAccount, service: service), let secret = read(secretAccount, service: service)
    else { return nil }
    return StorageKeys(accessKeyID: key, secretAccessKey: secret)
  }

  public static func storageKeys(drive: String, service: String = service) -> StorageKeys? {
    let prefix = DriveKeys.accountPrefix(for: drive)
    guard let key = read(prefix + accessKeyAccount, service: service),
      let secret = read(prefix + secretAccount, service: service)
    else { return nil }
    return StorageKeys(accessKeyID: key, secretAccessKey: secret)
  }

  public static func save(_ keys: StorageKeys, drive: String, service: String = service) throws {
    let prefix = DriveKeys.accountPrefix(for: drive)
    try write(keys.accessKeyID, account: prefix + accessKeyAccount, service: service)
    try write(keys.secretAccessKey, account: prefix + secretAccount, service: service)
  }

  public static func deleteStorageKeys(drive: String, service: String = service) {
    let prefix = DriveKeys.accountPrefix(for: drive)
    for account in [accessKeyAccount, secretAccount] {
      SecItemDelete(query(prefix + account, service: service) as CFDictionary)
    }
  }

  public static func otherDriveKeys(home: URL, service: String = service) -> [String: StorageKeys] {
    let folder = home.appendingPathComponent("drives")
    let ids = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    var keys: [String: StorageKeys] = [:]
    for id in ids where FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(id)/drive.conf").path) {
      keys[id] = storageKeys(drive: id, service: service)
    }
    return keys
  }

  public static func save(_ keys: StorageKeys, service: String = service) throws {
    try write(keys.accessKeyID, account: accessKeyAccount, service: service)
    try write(keys.secretAccessKey, account: secretAccount, service: service)
  }

  public static func deleteStorageKeys(service: String = service) {
    for account in [accessKeyAccount, secretAccount] {
      SecItemDelete(query(account, service: service) as CFDictionary)
    }
  }

  public static func migrate(from legacy: String = legacyService, to current: String = service) {
    guard let keys = storageKeys(service: legacy) else { return }
    if storageKeys(service: current) == nil {
      guard (try? save(keys, service: current)) != nil else { return }
    }
    deleteStorageKeys(service: legacy)
  }

  private static func query(_ account: String, service: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
  }

  private static func read(_ account: String, service: String) -> String? {
    var q = query(account, service: service)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func write(_ value: String, account: String, service: String) throws {
    SecItemDelete(query(account, service: service) as CFDictionary)
    var q = query(account, service: service)
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrLabel as String] = "Apps in Drive (\(account))"
    let status = SecItemAdd(q as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw KeychainError(status: status)
    }
  }
}

public struct KeychainError: LocalizedError, Sendable {
  public let status: OSStatus

  public init(status: OSStatus) { self.status = status }

  public var errorDescription: String? {
    status == errSecInteractionNotAllowed
      ? String(
        localized:
          "The keychain is locked, so the keys could not be saved. Unlock it (log in again, or open Keychain Access), then save again.")
      : String(
        localized:
          "The keys could not be saved in the keychain (error \(String(status))). Open Keychain Access to check the login keychain, then save again.")
  }
}
