import Foundation

public struct FinishedTask: Codable, Equatable, Identifiable, Sendable {
  public enum Outcome: String, Codable, Sendable { case done, failed, stopped }

  public var id: UUID
  public var appName: String
  public var title: String
  public var text: String
  public var outcome: Outcome
  public var endedAt: Date
  public var seconds: Int
  public var details: String?

  public init(
    id: UUID = UUID(), appName: String, title: String, text: String, outcome: Outcome, endedAt: Date, seconds: Int,
    details: String? = nil
  ) {
    self.id = id
    self.appName = appName
    self.title = title
    self.text = text
    self.outcome = outcome
    self.endedAt = endedAt
    self.seconds = seconds
    self.details = details
  }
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

  public static func shouldNotify(_ outcome: FinishedTask.Outcome, seconds: Int, inFront: Bool) -> Bool {
    guard !inFront else { return false }
    switch outcome {
    case .done: return seconds >= minimumSeconds
    case .failed: return true
    case .stopped: return false
    }
  }
}

public enum ActivityTime {
  public static func took(_ outcome: FinishedTask.Outcome, seconds: Int) -> String {
    (outcome == .done ? "took " : "after ") + duration(seconds)
  }

  static func duration(_ seconds: Int) -> String {
    if seconds < 60 { return "under 1 min" }
    let minutes = Int((Double(seconds) / 60).rounded())
    if minutes < 60 { return "\(minutes) min" }
    let hours = minutes / 60, rest = minutes % 60
    return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
  }
}
