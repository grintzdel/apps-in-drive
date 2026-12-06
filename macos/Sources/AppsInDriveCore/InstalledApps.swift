import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
  public var id: URL { url }
  public let url: URL
  public let name: String
  public let bundleID: String?
  public let version: String?

  public init(url: URL, name: String, bundleID: String?, version: String?) {
    self.url = url
    self.name = name
    self.bundleID = bundleID
    self.version = version
  }
}

public enum MoveAvailability: Equatable, Sendable {
  case driveNotConfigured
  case driveListLoading
  case moving
  case onDrive(DriveApp)
  case available
}

public enum InstalledApps {
  public static func driveCopy(of app: InstalledApp, in driveApps: [DriveApp]) -> DriveApp? {
    guard let id = app.bundleID else { return nil }
    return driveApps.first { $0.bundleID == id }
  }

  public static func moveAvailability(
    of app: InstalledApp, driveApps: [DriveApp], driveListLoaded: Bool, isConfigured: Bool, movingNames: Set<String>
  ) -> MoveAvailability {
    guard isConfigured else { return .driveNotConfigured }
    if movingNames.contains(Slug.make(app.url.lastPathComponent)) { return .moving }
    guard driveListLoaded else { return .driveListLoading }
    if let copy = driveCopy(of: app, in: driveApps) { return .onDrive(copy) }
    return .available
  }

  public static func nameProblem(_ name: String, driveApps: [DriveApp]) -> String? {
    if name.isEmpty { return String(localized: "Give it a name for the drive") }
    if name.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) == nil {
      return String(localized: "Use lowercase letters, digits and dashes")
    }
    if driveApps.contains(where: { $0.name == name }) { return String(localized: "\"\(name)\" is already used on the drive") }
    return nil
  }

  public static let defaultFolders = [
    URL(fileURLWithPath: "/Applications"),
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
  ]

  public static func scan(_ folders: [URL]) -> [InstalledApp] {
    let fm = FileManager.default
    var apps: [InstalledApp] = []
    for folder in folders {
      let entries = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
      for url in entries where url.pathExtension == "app" {
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
        guard !isLink, let app = read(url), app.bundleID?.hasPrefix("com.apple.") != true else { continue }
        apps.append(app)
      }
    }
    return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  public static func read(_ url: URL) -> InstalledApp? {
    guard url.pathExtension == "app" else { return nil }
    let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
    return InstalledApp(
      url: url, name: url.deletingPathExtension().lastPathComponent,
      bundleID: info["CFBundleIdentifier"] as? String, version: info["CFBundleShortVersionString"] as? String)
  }

  public static func allocatedSize(of url: URL) -> Int64 {
    let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
    guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
    var total: Int64 = 0
    for case let file as URL in walker {
      guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
      total += Int64(values.totalFileAllocatedSize ?? 0)
    }
    return total
  }
}

public struct DriveListTracker: Sendable {
  public private(set) var ticket = 0
  public private(set) var isKnown = false

  public init() {}

  public mutating func driveChanged() {
    ticket += 1
    isKnown = false
  }

  public mutating func loaded(ticket: Int) -> Bool {
    guard ticket == self.ticket else { return false }
    isKnown = true
    return true
  }

  public mutating func failed(ticket: Int) {
    if ticket == self.ticket { isKnown = false }
  }
}
