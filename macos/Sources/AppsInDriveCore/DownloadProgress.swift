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
  private static let minimumSpan: TimeInterval = 5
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
  public mutating func read(_ line: String, at now: Date = Date()) -> Bool {
    guard let (done, total) = Self.parse(line) else { return false }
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

  public static func label(in line: String) -> String? {
    guard line.hasSuffix(" in parallel…"), let colon = line.range(of: ": ", options: .backwards),
      line[colon.upperBound...].contains(" bands, ")
    else { return nil }
    return String(line[..<colon.lowerBound])
  }

  static func parse(_ line: String) -> (Int64, Int64)? {
    guard line.hasPrefix("@progress ") else { return nil }
    var values: [String: Int64] = [:]
    for field in line.dropFirst("@progress ".count).split(separator: " ") {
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
  public static func text(seconds: Int?) -> String {
    guard let seconds else { return "estimating time left" }
    if seconds < 60 { return "less than a minute left" }
    if seconds >= tenHours { return "more than 10 h left" }
    let minutes = Double(seconds) / 60
    let rounded: Int
    if minutes < 20 {
      rounded = Int(minutes.rounded())
    } else if minutes < 60 {
      rounded = Int((minutes / 5).rounded()) * 5
    } else {
      rounded = Int((minutes / 10).rounded()) * 10
    }
    if rounded < 60 { return "about \(rounded) min left" }
    let hours = rounded / 60, rest = rounded % 60
    return rest == 0 ? "about \(hours) h left" : "about \(hours) h \(rest) min left"
  }

  public static func long(seconds: Int?) -> String {
    guard let seconds else { return "Estimating…" }
    if seconds < 45 { return "Less than a minute left" }
    if seconds < 90 { return "About 1 minute left" }
    if seconds >= tenHours { return "More than 10 hours left" }
    let minutes = Double(seconds) / 60
    var rounded: Int
    if minutes < 20 {
      rounded = Int(minutes.rounded())
    } else if minutes < 57.5 {
      rounded = Int((minutes / 5).rounded()) * 5
    } else {
      rounded = Int((minutes / 10).rounded()) * 10
    }
    if rounded < 60 { return "About \(rounded) minutes left" }
    let hours = rounded / 60, rest = rounded % 60
    let hourText = hours == 1 ? "1 hour" : "\(hours) hours"
    return rest == 0 ? "About \(hourText) left" : "About \(hourText) \(rest) minutes left"
  }

  private static let tenHours = 36_000
}
