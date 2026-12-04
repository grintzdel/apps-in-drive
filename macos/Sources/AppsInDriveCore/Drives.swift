import Foundation

public struct DriveInfo: Equatable, Identifiable, Sendable {
  public static let mainID = "main"

  public let id: String
  public let provider: String
  public let location: String
  public let cacheMax: String
  public let isMounted: Bool
  public let name: String?

  public init(id: String, provider: String, location: String, cacheMax: String, isMounted: Bool, name: String?) {
    self.id = id
    self.provider = provider
    self.location = location
    self.cacheMax = cacheMax
    self.isMounted = isMounted
    self.name = name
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
      let name = f.count > 5 && !f[5].isEmpty ? f[5] : nil
      return DriveInfo(id: f[0], provider: f[1], location: f[2], cacheMax: f[3], isMounted: f[4] == "1", name: name)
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
