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
  public static func long(seconds: Int?, pause: TransferPause?, locale: Locale = .current) -> String {
    pause?.longState ?? long(seconds: seconds, locale: locale)
  }

  public static func text(seconds: Int?, locale: Locale = .current) -> String {
    guard let seconds else { return String(localized: "estimating time left") }
    return switch short(seconds) {
    case .underAMinute: String(localized: "less than 1 min left")
    case .overTenHours: String(localized: "more than 10 h left")
    case let .minutes(minutes): String(localized: "about \(abbreviated(minutes, locale)) left")
    }
  }

  public static func span(seconds: Int, locale: Locale = .current) -> String {
    switch short(seconds) {
    case .underAMinute: String(localized: "less than 1 min")
    case .overTenHours: String(localized: "more than 10 h")
    case let .minutes(minutes): String(localized: "about \(abbreviated(minutes, locale))")
    }
  }

  public static func long(seconds: Int?, locale: Locale = .current) -> String {
    guard let seconds else { return String(localized: "Estimating…") }
    return switch short(seconds, fiveMinutesBelow: 57.5) {
    case .underAMinute: String(localized: "Less than a minute left")
    case .overTenHours: String(localized: "More than 10 hours left")
    case let .minutes(minutes):
      String(localized: "About \(DurationText.long(seconds: Double(minutes * 60), [.hours, .minutes], locale: locale)) left")
    }
  }

  private static func abbreviated(_ minutes: Int, _ locale: Locale) -> String {
    DurationText.short(seconds: Double(minutes * 60), [.hours, .minutes], locale: locale)
  }

  private enum Short {
    case underAMinute, overTenHours, minutes(Int)
  }

  private static func short(_ seconds: Int, fiveMinutesBelow: Double = 60) -> Short {
    if seconds < 45 { return .underAMinute }
    if seconds < 90 { return .minutes(1) }
    if seconds >= tenHours { return .overTenHours }
    let minutes = Double(seconds) / 60
    if minutes < 20 { return .minutes(Int(minutes.rounded())) }
    if minutes < fiveMinutesBelow { return .minutes(Int((minutes / 5).rounded()) * 5) }
    return .minutes(Int((minutes / 10).rounded()) * 10)
  }

  private static let tenHours = 36_000
}

public enum DownloadNumbers {
  public static func line(_ download: DownloadProgress, secondsLeft: Int?, pause: TransferPause?) -> String {
    let sizes = String(localized: "\(Bytes.text(kb: download.doneBytes / 1024)) of \(Bytes.text(kb: download.totalBytes / 1024))")
    guard pause == nil else { return sizes }
    return "\(sizes) · \(TimeLeft.text(seconds: secondsLeft))"
  }
}
