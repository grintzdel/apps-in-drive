import Foundation

public struct DriveInfo: Equatable, Identifiable, Sendable {
  public static let mainID = "main"

  public let id: String
  public let provider: String
  public let location: String
  public let cacheMax: String
  public let isMounted: Bool
  public let name: String?
  public let storage: String?

  public init(
    id: String, provider: String, location: String, cacheMax: String, isMounted: Bool, name: String?,
    storage: String? = nil
  ) {
    self.id = id
    self.provider = provider
    self.location = location
    self.cacheMax = cacheMax
    self.isMounted = isMounted
    self.name = name
    self.storage = storage
  }

  public var displayName: String {
    if let name { return name }
    guard id == Self.mainID else { return id }
    switch provider {
    case "r2": return "Cloudflare R2"
    case "s3": return "S3 storage"
    case "icloud": return "iCloud Drive"
    default:
      guard let colon = location.firstIndex(of: ":"), !location.hasPrefix("/") else { return "rclone remote" }
      return String(location[..<colon])
    }
  }

  public var symbol: String {
    switch provider {
    case "icloud": "icloud"
    case "rclone": "server.rack"
    default: "cloud"
    }
  }
}

extension Porcelain {
  public static func drives(_ output: String) -> [DriveInfo] {
    output.split(separator: "\n").compactMap { line in
      let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard f.count >= 5, f[1] != "none" else { return nil }
      func value(_ i: Int) -> String? { i < f.count && !f[i].isEmpty ? f[i] : nil }
      return DriveInfo(
        id: f[0], provider: f[1], location: f[2], cacheMax: f[3], isMounted: f[4] == "1", name: value(5),
        storage: value(6))
    }
  }
}

public enum DriveKeys {
  public static func variablePrefix(for drive: String) -> String {
    guard drive != DriveInfo.mainID else { return "APPS_IN_DRIVE" }
    return "APPS_IN_DRIVE_" + drive.replacingOccurrences(of: "-", with: "_").uppercased()
  }

  public static func accountPrefix(for drive: String) -> String {
    drive == DriveInfo.mainID ? "" : "\(drive)/"
  }
}

public enum DriveScan {
  public static func merge(_ apps: [DriveApp], drive: String, listed: [DriveApp]?) -> [DriveApp] {
    guard let listed else { return apps }
    return apps.filter { $0.drive != drive } + listed.map { $0.on(drive) }
  }

  public static func keep(_ apps: [DriveApp], drives: [String]) -> [DriveApp] {
    let known = Set(drives)
    return apps.filter { known.contains($0.drive) }
  }
}

public enum SizesLine {
  public static func text(for app: DriveApp, driveName: String?, isUnreachable: Bool = false) -> String {
    let here = "\(Bytes.text(kb: app.localKB)) on this Mac"
    if isUnreachable, let driveName {
      return "\(driveName) does not answer · \(Bytes.text(kb: app.driveKB)) · \(here)"
    }
    return "\(Bytes.text(kb: app.driveKB)) on \(driveName ?? "the drive") · \(here)"
  }
}

public enum TimeLimit {
  public struct Exceeded: LocalizedError, Sendable {
    public let seconds: Double
    public var errorDescription: String? { "No answer after \(Int(seconds)) seconds" }
  }

  public static func run<T: Sendable>(
    seconds: Double, _ work: @escaping @Sendable () async throws -> T
  ) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
      group.addTask { try await work() }
      group.addTask {
        try await Task.sleep(for: .seconds(seconds))
        throw Exceeded(seconds: seconds)
      }
      defer { group.cancelAll() }
      guard let first = try await group.next() else { throw Exceeded(seconds: seconds) }
      return first
    }
  }
}

public enum DriveID {
  public static func make(name: String, taken: Set<String>) -> String {
    var base = Slug.make(name)
    if base.isEmpty { base = "drive" }
    var id = base
    var number = 2
    while id == DriveInfo.mainID || taken.contains(id) {
      id = "\(base)-\(number)"
      number += 1
    }
    return id
  }
}

public enum DriveRemovalChoice: String, CaseIterable, Identifiable, Sendable {
  case move, keep, delete

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .move: "Move them to another drive first"
    case .keep: "Keep them in the bucket"
    case .delete: "Delete them from the bucket"
    }
  }

  public var note: String {
    switch self {
    case .move: "Each app is copied, checked and switched to the drive you choose. The drive is removed once they are all there."
    case .keep: "This Mac forgets them, and they stay on the drive. Adding the drive again brings them back."
    case .delete: "They are deleted from the drive, for every Mac. This cannot be undone."
    }
  }

  public var engineArguments: [String] {
    switch self {
    case .move: []
    case .keep: ["--keep-apps"]
    case .delete: ["--delete-apps"]
    }
  }

  public func confirmTitle(appCount: Int) -> String {
    let apps = appCount == 1 ? "1 App" : "\(appCount) Apps"
    switch self {
    case .move: return "Move \(apps) and Remove"
    case .keep: return "Remove Drive"
    case .delete: return "Delete \(apps) and Remove"
    }
  }
}

public enum DriveRemoval {
  public static func blocker(id: String) -> String? {
    id == DriveInfo.mainID ? "The main drive cannot be removed. Set up another one in its place instead." : nil
  }

  public static func confirmBlocker(
    choice: DriveRemovalChoice?, apps: [DriveApp], targets: [DriveMoveTarget], target: String?
  ) -> String? {
    let open = apps.filter(\.isMounted).map(\.displayName)
    if let last = open.last {
      let names = open.count == 1 ? last : open.dropLast().joined(separator: ", ") + " and " + last
      return "Quit \(names) first."
    }
    guard let choice else { return "Choose what happens to its apps." }
    if choice != .delete, let changed = apps.first(where: { $0.shadowKB > 0 }) {
      return "Put the changes \(changed.displayName) made on this Mac on the drive first, or roll them back."
    }
    guard choice == .move else { return nil }
    if !targets.contains(where: { $0.reason == nil }) { return "No other drive answers." }
    return target == nil ? "Choose a drive." : nil
  }
}

extension CheckReport {
  public var passed: Bool { kind == "ok" }

  public var summary: String {
    switch kind {
    case "ok":
      let apps = appCount.map { $0 == 0 ? "no apps yet" : $0 == 1 ? "1 app" : "\($0) apps" }
      let parts = ["read and write", apps, milliseconds.map { "answered in \($0) ms" }].compactMap { $0 }
      return "Connected: " + parts.joined(separator: ", ")
    case "readonly": return "Read only: the keys cannot write"
    case "keys": return "Keys refused"
    case "nokeys": return "No keys on this Mac"
    case "nobucket": return "Bucket not found"
    case "unreachable": return "Does not answer"
    case "offline": return "This Mac is offline"
    default: return detail.isEmpty ? "The test stopped" : detail
    }
  }
}

extension SetupPlace {
  public static var newDriveChoices: [SetupPlace] { allCases.filter { $0 != .icloud } }
}

extension DriveSettings {
  public func sameStorage(as other: DriveSettings) -> Bool {
    func trimmed(_ text: String) -> String {
      var text = text.trimmingCharacters(in: .whitespaces).lowercased()
      while text.hasSuffix("/") { text.removeLast() }
      return text
    }
    switch (provider, other.provider) {
    case (.r2, .r2), (.s3, .s3), (.r2, .s3), (.s3, .r2):
      return trimmed(endpoint) == trimmed(other.endpoint) && bucket == other.bucket
    case (.rclone, .rclone): return trimmed(remote) == trimmed(other.remote)
    case (.icloud, .icloud): return true
    default: return false
    }
  }
}
