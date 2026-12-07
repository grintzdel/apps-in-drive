import Foundation

public enum StorageSort: String, CaseIterable, Sendable {
  case sizeHere, lastUsed, name

  public var title: String {
    switch self {
    case .sizeHere: String(localized: "Size on this Mac")
    case .lastUsed: String(localized: "Last used")
    case .name: String(localized: "Name")
    }
  }
}

public enum StorageLimit: Hashable, Sendable {
  case none, atMost(Int64), wholeApp

  public init(_ app: DriveApp) {
    if app.keepsWholeApp {
      self = .wholeApp
    } else if let kb = app.cacheLimitKB {
      self = .atMost(kb)
    } else {
      self = .none
    }
  }
}

public enum Storage {
  public static let idleDays = 30
  public static let worthFreeingKB: Int64 = 1_048_576

  public static func sorted(_ apps: [DriveApp], by sort: StorageSort) -> [DriveApp] {
    switch sort {
    case .sizeHere:
      return apps.sorted { $0.localKB != $1.localKB ? $0.localKB > $1.localKB : byName($0, $1) }
    case .lastUsed:
      return apps.sorted {
        switch ($0.lastUsed, $1.lastUsed) {
        case let (a?, b?) where a != b: a > b
        case (.some, nil): true
        case (nil, .some): false
        default: $0.localKB > $1.localKB
        }
      }
    case .name:
      return apps.sorted(by: byName)
    }
  }

  public static func idle(_ apps: [DriveApp], now: Date) -> [DriveApp] {
    let limit = now.addingTimeInterval(-Double(idleDays) * 86_400)
    return apps.filter { app in
      guard let used = app.lastUsed else { return false }
      return used <= limit && app.localKB > 0 && !app.isMounted
    }
  }

  public static func worthFreeing(_ idle: [DriveApp]) -> Bool {
    idle.reduce(0) { $0 + $1.localKB } >= worthFreeingKB
  }

  public static func nearlyFull(usedBytes: Int64, limitBytes: Int64) -> Bool {
    limitBytes > 0 && Double(usedBytes) >= Double(limitBytes) * 0.9
  }

  public static func keptDoNotFit(keptBytes: Int64, limitBytes: Int64) -> String? {
    guard limitBytes > 0, keptBytes > limitBytes else { return nil }
    return String(
      localized:
        "The apps kept whole on this Mac need \(Bytes.text(keptBytes)), more than the \(Bytes.text(limitBytes)) limit, so parts of them will be removed. Raise the limit, or keep fewer apps whole."
    )
  }

  public static func lastUsedText(
    of app: DriveApp, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    if app.isMounted { return String(localized: "Now") }
    if app.lastUsed == nil && app.localKB > 0 { return String(localized: "Unknown") }
    return lastUsedText(app.lastUsed, now: now, calendar: calendar, locale: locale)
  }

  public static func lastUsedText(
    _ date: Date?, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    guard let date else { return String(localized: "Not on this Mac yet") }
    if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Today") }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
      return String(localized: "Yesterday")
    }
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = locale
    let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    formatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMMd" : "MMMMdyyyy")
    return formatter.string(from: date)
  }

  private static func byName(_ a: DriveApp, _ b: DriveApp) -> Bool {
    a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
  }
}
