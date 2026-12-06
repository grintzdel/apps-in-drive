import Foundation

public struct DriveSpeeds: Codable, Equatable, Sendable {
  public enum Direction: String, Codable, Sendable { case upload, download }

  private var speeds: [String: Double] = [:]

  public init() {}

  public func bytesPerSecond(_ direction: Direction, drive: String) -> Double? {
    speeds[Self.key(direction, drive)]
  }

  public mutating func remember(_ bytesPerSecond: Double?, _ direction: Direction, drive: String) {
    guard let bytesPerSecond, bytesPerSecond > 0 else { return }
    speeds[Self.key(direction, drive)] = bytesPerSecond
  }

  public static func load(from url: URL) -> DriveSpeeds {
    guard let data = try? Data(contentsOf: url), let speeds = try? JSONDecoder().decode(DriveSpeeds.self, from: data)
    else { return DriveSpeeds() }
    return speeds
  }

  public func save(to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }

  private static func key(_ direction: Direction, _ drive: String) -> String { "\(drive) \(direction.rawValue)" }
}

public enum CheckTime {
  public static func onThisMac(bytes: Int64) -> Int { seconds(bytes, at: 500_000_000) }

  public static func onTheDrive(bytes: Int64) -> Int { seconds(bytes, at: 1_500_000_000) }

  private static func seconds(_ bytes: Int64, at bytesPerSecond: Double) -> Int {
    Int((Double(max(bytes, 0)) / bytesPerSecond).rounded(.up))
  }
}
