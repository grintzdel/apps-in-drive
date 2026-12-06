import Foundation

public struct AppSession: Equatable, Sendable {
  public enum Kind: String, Sendable {
    case first, normal, writable, prefetch

    public var title: String {
      switch self {
      case .first: String(localized: "First launch")
      case .normal: String(localized: "Launch")
      case .writable: String(localized: "Update")
      case .prefetch: String(localized: "Download")
      }
    }
  }

  public let start: Date
  public let kind: Kind
  public let launchSeconds: Double?
  public let durationSeconds: Double
  public let downloadedKB: Int64
}

public struct SessionSummary: Equatable, Sendable {
  public let sessions: Int
  public let averageLaunchSeconds: Double?
  public let downloadedKB: Int64
}

public enum SessionHistory {
  public static func parse(_ output: String) -> [AppSession] {
    let format = Date.ISO8601FormatStyle()
    return output.split(separator: "\n").compactMap { line -> AppSession? in
      let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard f.count >= 6, let start = try? format.parse(f[0]), let kind = AppSession.Kind(rawValue: f[1]) else { return nil }
      return AppSession(
        start: start, kind: kind, launchSeconds: Double(f[3]), durationSeconds: Double(f[4]) ?? 0,
        downloadedKB: Int64(f[5]) ?? 0)
    }.reversed()
  }

  public static func summary(_ sessions: [AppSession]) -> SessionSummary {
    let launches = sessions.compactMap(\.launchSeconds)
    return SessionSummary(
      sessions: sessions.filter { $0.kind != .prefetch }.count,
      averageLaunchSeconds: launches.isEmpty ? nil : launches.reduce(0, +) / Double(launches.count),
      downloadedKB: sessions.reduce(0) { $0 + $1.downloadedKB })
  }
}

public enum SessionTime {
  public static func text(seconds: Double, locale: Locale = .current) -> String {
    let whole = seconds.rounded()
    if whole < 3600 { return DurationText.short(seconds: whole, [.minutes, .seconds], locale: locale) }
    return DurationText.short(seconds: (whole / 60).rounded() * 60, [.hours, .minutes], locale: locale)
  }
}

public enum DetailAction: CaseIterable, Sendable {
  case freeUp, keepChanges, update, rollback, remove, check, chooseLauncher

  public func blocker(_ app: DriveApp) -> String? {
    let quit = app.launcher.map { String(localized: "Quit \(app.displayName) and \(Self.appName($0)) first.") }
      ?? String(localized: "Quit \(app.displayName) first.")
    let locked = app.writeLock.flatMap { lock in
      lock.state == .thisMac ? nil : String(localized: "\(lock.holder) is writing it. This waits until it is done.")
    }
    switch self {
    case .freeUp:
      if app.isMounted { return quit }
      return app.localKB <= 0 ? String(localized: "Nothing of it is on this Mac.") : nil
    case .keepChanges:
      if app.shadowKB <= 0 { return String(localized: "Nothing changed on this Mac.") }
      return app.isMounted ? quit : locked
    case .update, .remove:
      return app.isMounted ? quit : locked
    case .rollback:
      if !app.hasPreviousVersion { return String(localized: "No previous version is kept on the drive.") }
      return app.isMounted ? quit : locked
    case .check, .chooseLauncher:
      return locked
    }
  }

  static func appName(_ file: String) -> String {
    let base = (file as NSString).lastPathComponent
    return base.hasSuffix(".app") ? String(base.dropLast(4)) : base
  }
}
