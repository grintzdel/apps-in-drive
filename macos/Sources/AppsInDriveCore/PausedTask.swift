import Foundation

public struct PausedTask: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case launch, move }

  public let kind: Kind
  public let name: String
  public let source: String?
  public let sizeBytes: Int64
  public let launcher: String?
  public let target: String
  public let step: String?
  public let doneBytes: Int64
  public let totalBytes: Int64
  public let label: String?
  public let startedAt: Date

  public static func launch(name: String, doneBytes: Int64, totalBytes: Int64, label: String?, startedAt: Date) -> PausedTask {
    PausedTask(
      kind: .launch, name: name, source: nil, sizeBytes: 0, launcher: nil, target: DriveInfo.mainID, step: nil,
      doneBytes: doneBytes, totalBytes: totalBytes, label: label, startedAt: startedAt)
  }

  public static func move(
    name: String, source: String, sizeBytes: Int64, launcher: String?, target: String, step: MoveProgress.Step,
    startedAt: Date
  ) -> PausedTask {
    PausedTask(
      kind: .move, name: name, source: source, sizeBytes: sizeBytes, launcher: launcher, target: target,
      step: step.rawValue, doneBytes: 0, totalBytes: 0, label: nil, startedAt: startedAt)
  }

  public var moveProgress: MoveProgress {
    var progress = MoveProgress()
    if let step { progress.read("@\(step)") }
    return progress
  }

  public var download: DownloadProgress? {
    guard totalBytes > 0 else { return nil }
    var progress = DownloadProgress()
    progress.record(done: doneBytes, total: totalBytes, at: startedAt)
    return progress
  }

  public var launcherURL: URL? { launcher.map { URL(fileURLWithPath: $0) } }

  public static func load(from file: URL) -> [PausedTask] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let data = try? Data(contentsOf: file) else { return [] }
    return (try? decoder.decode([PausedTask].self, from: data)) ?? []
  }

  public static func save(_ tasks: [PausedTask], to file: URL) {
    guard !tasks.isEmpty else {
      try? FileManager.default.removeItem(at: file)
      return
    }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? encoder.encode(tasks).write(to: file, options: .atomic)
  }
}
