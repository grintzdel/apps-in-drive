import Foundation

public struct DownloadProgress: Equatable, Sendable {
  private struct Sample: Equatable, Sendable {
    let at: Date
    let bytes: Int64
  }

  public private(set) var doneBytes: Int64 = 0
  public private(set) var totalBytes: Int64 = 0
  private var samples: [Sample] = []
  private var shown: Double?
  private var shownAt: Date?

  private static let window: TimeInterval = 20
  private static let minimumSpan: TimeInterval = 10
  private static let steadyFor: TimeInterval = 10

  public init() {}

  public var fraction: Double? { totalBytes > 0 ? Double(doneBytes) / Double(totalBytes) : nil }
  public var secondsLeft: Int? { shown.map { Int($0.rounded()) } }

  public var bytesPerSecond: Double? {
    guard let first = samples.first, let last = samples.last else { return nil }
    let span = last.at.timeIntervalSince(first.at)
    guard span > 0, last.bytes > first.bytes else { return nil }
    return Double(last.bytes - first.bytes) / span
  }

  @discardableResult
  public mutating func read(_ line: String, at now: Date = Date(), tag: String = "progress") -> Bool {
    guard let (done, total) = Self.parse(line, tag: tag) else { return false }
    record(done: done, total: total, at: now)
    return true
  }

  public mutating func record(done: Int64, total: Int64, at now: Date = Date()) {
    doneBytes = done
    totalBytes = total
    samples.append(Sample(at: now, bytes: done))
    if let firstKept = samples.lastIndex(where: { $0.at < now.addingTimeInterval(-Self.window) }) {
      samples.removeFirst(firstKept)
    }
    show(estimate(at: now), at: now)
  }

  public mutating func restartEstimate() {
    samples = []
    shown = nil
    shownAt = nil
  }

  public static func label(in line: String) -> String? {
    guard line.hasSuffix(" in parallel…"), let colon = line.range(of: ": ", options: .backwards),
      line[colon.upperBound...].contains(" bands, ")
    else { return nil }
    return String(line[..<colon.lowerBound])
  }

  static func parse(_ line: String, tag: String = "progress") -> (Int64, Int64)? {
    let prefix = "@\(tag) "
    guard line.hasPrefix(prefix) else { return nil }
    var values: [String: Int64] = [:]
    for field in line.dropFirst(prefix.count).split(separator: " ") {
      let pair = field.split(separator: "=", maxSplits: 1)
      guard pair.count == 2, let value = Int64(pair[1]) else { return nil }
      values[String(pair[0])] = value
    }
    guard let done = values["done"], let total = values["total"], total >= 0 else { return nil }
    return (done, total)
  }

  private func estimate(at now: Date) -> Double? {
    guard let last = samples.last else { return nil }
    let recent = samples.filter { $0.at >= now.addingTimeInterval(-Self.window) }
    var base = recent.first
    if let first = base, last.at.timeIntervalSince(first.at) < Self.minimumSpan, samples.count > recent.count {
      base = samples[samples.count - recent.count - 1]
    }
    guard let base else { return nil }
    let span = last.at.timeIntervalSince(base.at)
    let moved = last.bytes - base.bytes
    guard span >= Self.minimumSpan, moved > 0 else { return nil }
    return Double(totalBytes - doneBytes) / (Double(moved) / span)
  }

  private mutating func show(_ raw: Double?, at now: Date) {
    if totalBytes > 0 && doneBytes >= totalBytes {
      shown = 0
      shownAt = now
      return
    }
    guard let raw else { return }
    if let current = shown, let since = shownAt {
      guard now.timeIntervalSince(since) >= Self.steadyFor, raw <= current || raw > current * 1.1 else { return }
    }
    shown = raw
    shownAt = now
  }
}

public enum TimeLeft {
  public static func text(seconds: Int?, pause: TransferPause?) -> String {
    pause?.state ?? text(seconds: seconds)
  }

  public static func long(seconds: Int?, pause: TransferPause?) -> String {
    pause?.longState ?? long(seconds: seconds)
  }

  public static func text(seconds: Int?) -> String {
    guard let seconds else { return String(localized: "estimating time left") }
    return switch short(seconds) {
    case .underAMinute: String(localized: "less than 1 min left")
    case .overTenHours: String(localized: "more than 10 h left")
    case let .minutes(minutes): String(localized: "about \(minutes) min left")
    case let .hours(hours, 0): String(localized: "about \(hours) h left")
    case let .hours(hours, minutes): String(localized: "about \(hours) h \(minutes) min left")
    }
  }

  public static func span(seconds: Int) -> String {
    switch short(seconds) {
    case .underAMinute: String(localized: "less than 1 min")
    case .overTenHours: String(localized: "more than 10 h")
    case let .minutes(minutes): String(localized: "about \(minutes) min")
    case let .hours(hours, 0): String(localized: "about \(hours) h")
    case let .hours(hours, minutes): String(localized: "about \(hours) h \(minutes) min")
    }
  }

  public static func long(seconds: Int?) -> String {
    guard let seconds else { return String(localized: "Estimating…") }
    if seconds < 45 { return String(localized: "Less than a minute left") }
    if seconds < 90 { return String(localized: "About 1 minute left") }
    if seconds >= tenHours { return String(localized: "More than 10 hours left") }
    let minutes = Double(seconds) / 60
    var rounded: Int
    if minutes < 20 {
      rounded = Int(minutes.rounded())
    } else if minutes < 57.5 {
      rounded = Int((minutes / 5).rounded()) * 5
    } else {
      rounded = Int((minutes / 10).rounded()) * 10
    }
    if rounded < 60 { return String(localized: "About \(rounded) minutes left") }
    let hours = rounded / 60, rest = rounded % 60
    return switch (hours, rest) {
    case (1, 0): String(localized: "About 1 hour left")
    case (_, 0): String(localized: "About \(hours) hours left")
    case (1, _): String(localized: "About 1 hour \(rest) minutes left")
    default: String(localized: "About \(hours) hours \(rest) minutes left")
    }
  }

  private enum Short {
    case underAMinute, overTenHours, minutes(Int), hours(Int, Int)
  }

  private static func short(_ seconds: Int) -> Short {
    if seconds < 45 { return .underAMinute }
    if seconds < 90 { return .minutes(1) }
    if seconds >= tenHours { return .overTenHours }
    let minutes = Double(seconds) / 60
    let rounded: Int
    if minutes < 20 {
      rounded = Int(minutes.rounded())
    } else if minutes < 60 {
      rounded = Int((minutes / 5).rounded()) * 5
    } else {
      rounded = Int((minutes / 10).rounded()) * 10
    }
    return rounded < 60 ? .minutes(rounded) : .hours(rounded / 60, rounded % 60)
  }

  private static let tenHours = 36_000
}
