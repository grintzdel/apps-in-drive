import Foundation

public struct WriteLock: Equatable, Sendable {
  public enum State: String, Sendable {
    case thisMac = "mine"
    case otherMac = "other"
    case abandoned = "stale"
  }

  public let holder: String
  public let since: String
  public let state: State

  public init(holder: String, since: String, state: State) {
    self.holder = holder
    self.since = since
    self.state = state
  }
}

public struct DriveApp: Equatable, Identifiable, Sendable {
  public var id: String { name }
  public let name: String
  public let appFile: String
  public let version: String
  public let driveKB: Int64
  public let localKB: Int64
  public let shadowKB: Int64
  public let isMounted: Bool
  public let link: String?
  public let launcher: String?
  public let bundleID: String?
  public let lastCheck: String?
  public let hasFingerprint: Bool
  public let keepsWholeApp: Bool
  public let writeLock: WriteLock?
  public let cacheLimitKB: Int64?
  public let lastLaunchSeconds: Double?
  public let lastDownloadedKB: Int64?
  public let previousVersionKB: Int64?
  public let failedCheck: String?
  public let failedCheckFiles: Int?
  public let lastUsed: Date?
  public let shrinkPending: Bool
  public let linkLeadsElsewhere: Bool
  public private(set) var drive: String

  public init(
    name: String, appFile: String, version: String, driveKB: Int64, localKB: Int64, shadowKB: Int64,
    isMounted: Bool, link: String?, launcher: String?, bundleID: String?, lastCheck: String? = nil,
    hasFingerprint: Bool = false, keepsWholeApp: Bool = false, writeLock: WriteLock? = nil, cacheLimitKB: Int64? = nil,
    lastLaunchSeconds: Double? = nil, lastDownloadedKB: Int64? = nil, previousVersionKB: Int64? = nil,
    failedCheck: String? = nil, failedCheckFiles: Int? = nil, lastUsed: Date? = nil, shrinkPending: Bool = false,
    linkLeadsElsewhere: Bool = false, drive: String = DriveInfo.mainID
  ) {
    self.name = name
    self.appFile = appFile
    self.version = version
    self.driveKB = driveKB
    self.localKB = localKB
    self.shadowKB = shadowKB
    self.isMounted = isMounted
    self.link = link
    self.launcher = launcher
    self.bundleID = bundleID
    self.lastCheck = lastCheck
    self.hasFingerprint = hasFingerprint
    self.keepsWholeApp = keepsWholeApp
    self.writeLock = writeLock
    self.cacheLimitKB = cacheLimitKB
    self.lastLaunchSeconds = lastLaunchSeconds
    self.lastDownloadedKB = lastDownloadedKB
    self.previousVersionKB = previousVersionKB
    self.failedCheck = failedCheck
    self.failedCheckFiles = failedCheckFiles
    self.lastUsed = lastUsed
    self.shrinkPending = shrinkPending
    self.linkLeadsElsewhere = linkLeadsElsewhere
    self.drive = drive
  }

  public func on(_ drive: String) -> DriveApp {
    var copy = self
    copy.drive = drive
    return copy
  }

  public var hasPreviousVersion: Bool { previousVersionKB != nil }

  public var displayName: String {
    appFile.hasSuffix(".app") ? String(appFile.dropLast(4)) : appFile
  }
}

public struct DriveSummary: Equatable, Sendable {
  public let kind: String
  public let remote: String
  public let cacheKB: Int64
  public let cacheMax: String
  public let freeKB: Int64
  public let storage: String?
  public let migrationPending: Bool

  public var hasDrive: Bool { kind != "none" }

  public init(
    kind: String, remote: String, cacheKB: Int64, cacheMax: String, freeKB: Int64, storage: String? = nil,
    migrationPending: Bool = false
  ) {
    self.kind = kind
    self.remote = remote
    self.cacheKB = cacheKB
    self.cacheMax = cacheMax
    self.freeKB = freeKB
    self.storage = storage
    self.migrationPending = migrationPending
  }
}

public enum Porcelain {
  public static func apps(_ output: String) -> [DriveApp] {
    output.split(separator: "\n").compactMap { line in
      let f = fields(line)
      guard f.count >= 9, let drive = Int64(f[3]), let local = Int64(f[4]), let shadow = Int64(f[5]) else { return nil }
      return DriveApp(
        name: f[0], appFile: f[1], version: f[2], driveKB: drive, localKB: local, shadowKB: shadow,
        isMounted: f[6] == "1", link: nonEmpty(f[7]), launcher: nonEmpty(f[8]),
        bundleID: f.count > 9 ? nonEmpty(f[9]) : nil,
        lastCheck: f.count > 10 ? nonEmpty(f[10]) : nil,
        hasFingerprint: f.count > 11 && f[11] == "1",
        keepsWholeApp: f.count > 12 && f[12] == "all",
        writeLock: writeLock(f),
        cacheLimitKB: f.count > 16 ? Int64(f[16]) : nil,
        lastLaunchSeconds: f.count > 17 ? Double(f[17]) : nil,
        lastDownloadedKB: f.count > 18 ? Int64(f[18]) : nil,
        previousVersionKB: f.count > 19 ? Int64(f[19]) : nil,
        failedCheck: f.count > 20 ? nonEmpty(f[20]) : nil,
        failedCheckFiles: f.count > 21 ? Int(f[21]) : nil,
        lastUsed: f.count > 22 ? try? Date.ISO8601FormatStyle().parse(f[22]) : nil,
        shrinkPending: f.count > 23 && f[23] == "1",
        linkLeadsElsewhere: f.count > 24 && f[24] == "stale")
    }
  }

  private static func writeLock(_ f: [String]) -> WriteLock? {
    guard f.count > 15, let state = WriteLock.State(rawValue: f[15]) else { return nil }
    return WriteLock(holder: f[13], since: f[14], state: state)
  }

  public static func drive(_ output: String) -> DriveSummary? {
    guard let line = output.split(separator: "\n").first else { return nil }
    let f = fields(line)
    guard f.count >= 5 else { return nil }
    return DriveSummary(
      kind: f[0], remote: f[1], cacheKB: Int64(f[2]) ?? 0, cacheMax: f[3], freeKB: Int64(f[4]) ?? 0,
      storage: f.count > 5 ? nonEmpty(f[5]) : nil, migrationPending: f.count > 6 && f[6] == "legacy")
  }

  private static func fields(_ line: Substring) -> [String] {
    line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
  }

  private static func nonEmpty(_ s: String) -> String? { s.isEmpty ? nil : s }
}

public enum VerifyArguments {
  public static func make(for app: DriveApp, installedCopy: URL?, deep: Bool = false) -> [String] {
    if app.hasFingerprint && !deep { return ["verify", app.name] }
    guard let installedCopy else { return ["verify", app.name, "--deep"] }
    return ["verify", app.name, "--deep", "--against", installedCopy.path]
  }
}
