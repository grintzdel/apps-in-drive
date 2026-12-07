import Foundation

public struct FinishedTask: Codable, Equatable, Identifiable, Sendable {
  public enum Outcome: String, Codable, Sendable { case done, failed, stopped }

  public var id: UUID
  public var appName: String
  public var appID: String?
  public var title: String
  public var text: String
  public var outcome: Outcome
  public var endedAt: Date
  public var seconds: Int
  public var details: String?
  public var againTitle: String?

  public init(
    id: UUID = UUID(), appName: String, appID: String? = nil, title: String, text: String, outcome: Outcome,
    endedAt: Date, seconds: Int, details: String? = nil, againTitle: String? = nil
  ) {
    self.id = id
    self.appName = appName
    self.appID = appID
    self.title = title
    self.text = text
    self.outcome = outcome
    self.endedAt = endedAt
    self.seconds = seconds
    self.details = details
    self.againTitle = againTitle
  }

  public var showsApp: Bool { outcome == .done && appID != nil }
}

public struct ActivityLog: Codable, Equatable, Sendable {
  public static let keepCount = 30
  public static let keepDays = 7

  public private(set) var finished: [FinishedTask] = []
  public private(set) var hasUnseenFailure = false

  public init() {}

  public mutating func add(_ task: FinishedTask, now: Date) {
    finished.insert(task, at: 0)
    if task.outcome == .failed { hasUnseenFailure = true }
    prune(now: now)
  }

  public mutating func markSeen() { hasUnseenFailure = false }

  public mutating func clear() {
    finished = []
    hasUnseenFailure = false
  }

  public static func load(from url: URL, now: Date) -> ActivityLog {
    guard let data = try? Data(contentsOf: url), var log = try? decoder.decode(ActivityLog.self, from: data) else {
      return ActivityLog()
    }
    log.prune(now: now)
    return log
  }

  public func save(to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Self.encoder.encode(self).write(to: url, options: .atomic)
  }

  private mutating func prune(now: Date) {
    let oldest = now.addingTimeInterval(-Double(Self.keepDays) * 86_400)
    finished = Array(finished.filter { $0.endedAt >= oldest }.prefix(Self.keepCount))
    if !finished.contains(where: { $0.outcome == .failed }) { hasUnseenFailure = false }
  }

  private static let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }()

  private static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }()
}

public enum NotificationRule {
  public static let minimumSeconds = 60

  public static func shouldNotify(_ outcome: FinishedTask.Outcome, seconds: Int, inFront: Bool, quiet: Bool = false) -> Bool {
    guard !inFront, !quiet else { return false }
    switch outcome {
    case .done: return seconds >= minimumSeconds
    case .failed: return true
    case .stopped: return false
    }
  }
}

public enum ShortTask {
  public static let seconds: TimeInterval = 2

  public static func showsWhileRunning(startedAt: Date, now: Date) -> Bool {
    now.timeIntervalSince(startedAt) >= seconds
  }
}

public enum ActivityTime {
  public static func took(_ outcome: FinishedTask.Outcome, seconds: Int, locale: Locale = .current) -> String {
    let duration = duration(seconds, locale: locale)
    return outcome == .done ? String(localized: "took \(duration)") : String(localized: "after \(duration)")
  }

  static func duration(_ seconds: Int, locale: Locale = .current) -> String {
    if seconds < 60 { return String(localized: "under 1 min") }
    let minutes = (Double(seconds) / 60).rounded()
    return DurationText.short(seconds: minutes * 60, [.hours, .minutes], locale: locale)
  }
}

public enum LaunchActivity {
  public static func title(app: String, label: String?) -> String {
    isFirstLaunch(label) ? String(localized: "First launch of \(app)") : String(localized: "Opening \(app)")
  }

  public static func finished(app: String, label: String?, bytes: Int64) -> (title: String, text: String) {
    if isFirstLaunch(label) {
      return (
        String(localized: "\(app) is ready"), String(localized: "Its first launch on this Mac is done and it is open.")
      )
    }
    return (
      String(localized: "\(app) is open"), String(localized: "What it reads first is on this Mac (\(Bytes.text(bytes))).")
    )
  }

  public static func isFirstLaunch(_ label: String?) -> Bool { label?.hasPrefix("First launch") ?? false }

  public static func secondsLeft(download: DownloadProgress?, label: String?) -> Int? {
    guard let download, let left = download.secondsLeft else { return nil }
    return isFirstLaunch(label) ? left + CheckTime.onThisMac(bytes: download.totalBytes) : left
  }

  public static func step(_ label: String?) -> String {
    guard let label else { return String(localized: "Downloading what the app reads before it opens") }
    return switch label {
    case "Prefetching what the app reads at launch", "Prefetching startup bands":
      String(localized: "Downloading what the app reads before it opens")
    case "Keeping the whole app on this Mac": String(localized: "Downloading the whole app to keep it on this Mac")
    case "Full download", "Reading the whole image": String(localized: "Downloading the whole app")
    default: isFirstLaunch(label) ? String(localized: "Downloading the whole app") : String(localized: "Downloading the app")
    }
  }

  public static func canStop(_ download: DownloadProgress?) -> Bool {
    guard let download else { return false }
    return download.doneBytes < download.totalBytes
  }

  public static func whyItCannotStop(_ download: DownloadProgress?) -> String {
    download == nil
      ? String(localized: "The image is opening: this step cannot stop.")
      : String(localized: "macOS checks the app and opens it: this step cannot stop.")
  }

  public static func stopQuestion(app: String, label: String?) -> String {
    isFirstLaunch(label)
      ? String(localized: "Stop the first launch of \(app)? What is downloaded stays on this Mac. Open it again to go on from there.")
      : String(localized: "Stop opening \(app)? What is downloaded stays on this Mac. Open it again to go on from there.")
  }

  public static func stopped(app: String, label: String?) -> (title: String, text: String) {
    (
      isFirstLaunch(label) ? String(localized: "First launch of \(app) stopped") : String(localized: "Opening \(app) stopped"),
      String(localized: "What is downloaded stays on this Mac. Open it again to go on from there.")
    )
  }
}

public enum ActivityButtonText {
  public static func text(seconds: Int?, running: Bool, locale: Locale = .current) -> String {
    guard running else { return String(localized: "Activity") }
    guard let seconds else { return String(localized: "estimating…") }
    return TimeLeft.span(seconds: seconds, locale: locale)
  }
}

public enum TransferSpeed {
  public static func text(bytesPerSecond: Double, locale: Locale = .current) -> String {
    let value = (bytesPerSecond / 1_000_000).formatted(.number.precision(.fractionLength(1)).locale(locale))
    return String(localized: "\(value) MB/s")
  }
}
