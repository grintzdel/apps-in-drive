import Foundation

public struct LibraryApp: Identifiable, Equatable, Sendable {
  public enum Place: Equatable, Sendable { case mac, drive, both, moving }

  public let name: String
  public let installed: InstalledApp?
  public let drive: DriveApp?
  public let place: Place

  public var id: String { drive.map { "drive:\($0.name)" } ?? "mac:\(installed?.url.path ?? name)" }

  public var version: String { installed?.version ?? drive?.version ?? "" }

  public var needsAttention: Bool {
    drive.map { AppAttention.title(for: $0) != nil } ?? false
  }

  public func isBusy(_ busy: Set<String>) -> Bool {
    place == .moving || drive.map { busy.contains($0.name) } == true
  }
}

public enum LibraryFilter: String, CaseIterable, Hashable, Sendable {
  case all, drive, mac, progress, attention

  public func waitsForTheDrive(hasLoaded: Bool, total: Int) -> Bool {
    guard !hasLoaded else { return false }
    switch self {
    case .mac: return false
    case .all: return total == 0
    case .drive, .progress, .attention: return true
    }
  }

  public func showsCount(_ column: DriveColumn) -> Bool { column == .known || self == .mac }

  public var title: String {
    switch self {
    case .all: String(localized: "All")
    case .drive: String(localized: "On the drive")
    case .mac: String(localized: "On this Mac")
    case .progress: String(localized: "In progress")
    case .attention: String(localized: "Needs attention")
    }
  }
}

public enum LibrarySort: Equatable, Sendable {
  case name
  case sizeHere([URL: Int64])
}

public enum LibraryRow: Equatable, Sendable {
  case installed(URL)
  case drive(String)
}

public enum Library {
  public static func driveDoesNotAnswer(listFailed: Bool, drives: [String], unreachable: Set<String>, shown: String?) -> Bool {
    if listFailed { return true }
    if let shown { return unreachable.contains(shown) }
    return !drives.isEmpty && drives.allSatisfy(unreachable.contains)
  }

  public static func rowID(of row: LibraryRow, in items: [LibraryApp]) -> String? {
    switch row {
    case .installed(let url): items.first { $0.installed?.url == url }?.id
    case .drive(let name): items.first { $0.drive?.name == name }?.id
    }
  }

  public static func items(
    installed: [InstalledApp], driveApps: [DriveApp], moving: Set<String>, ownBundleID: String? = nil
  ) -> [LibraryApp] {
    var items: [LibraryApp] = []
    var matched = Set<String>()
    for app in installed where ownBundleID == nil || app.bundleID != ownBundleID {
      if let copy = InstalledApps.driveCopy(of: app, in: driveApps) {
        matched.insert(copy.name)
        items.append(LibraryApp(name: app.name, installed: app, drive: copy, place: .both))
      } else {
        items.append(LibraryApp(name: app.name, installed: app, drive: nil, place: moving.contains(app.name) ? .moving : .mac))
      }
    }
    for copy in driveApps where !matched.contains(copy.name) {
      items.append(LibraryApp(name: copy.displayName, installed: nil, drive: copy, place: .drive))
    }
    return items.sorted(by: byName)
  }

  public static func matches(_ item: LibraryApp, _ filter: LibraryFilter, busy: Set<String>) -> Bool {
    switch filter {
    case .all: true
    case .drive: item.place == .drive || item.place == .both
    case .mac: item.place != .drive
    case .progress: item.isBusy(busy)
    case .attention: item.needsAttention
    }
  }

  public static func counts(_ items: [LibraryApp], busy: Set<String>) -> [LibraryFilter: Int] {
    Dictionary(uniqueKeysWithValues: LibraryFilter.allCases.map { filter in
      (filter, items.filter { matches($0, filter, busy: busy) }.count)
    })
  }

  public static func visible(
    _ items: [LibraryApp], filter: LibraryFilter, query: String, sort: LibrarySort, busy: Set<String>,
    drive: String? = nil
  ) -> [LibraryApp] {
    let query = query.trimmingCharacters(in: .whitespaces)
    let shown = items.filter {
      matches($0, filter, busy: busy) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        && (drive == nil || $0.drive?.drive == drive)
    }
    switch sort {
    case .name:
      return shown.sorted(by: byName)
    case .sizeHere(let sizes):
      func here(_ item: LibraryApp) -> Int64 {
        if let url = item.installed?.url { return sizes[url] ?? 0 }
        return (item.drive?.localKB ?? 0) * 1024
      }
      return shown.sorted { here($0) != here($1) ? here($0) > here($1) : byName($0, $1) }
    }
  }

  private static func byName(_ a: LibraryApp, _ b: LibraryApp) -> Bool {
    a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
  }
}

public enum DriveColumn: Equatable, Sendable {
  case known, reading, unknown

  public static func state(hasNoDrive: Bool, hasLoaded: Bool, listLoaded: Bool) -> DriveColumn {
    if hasNoDrive || listLoaded { return .known }
    return hasLoaded ? .unknown : .reading
  }
}
