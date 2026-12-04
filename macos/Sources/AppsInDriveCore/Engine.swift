import Foundation

public struct StorageKeys: Equatable, Sendable {
  public let accessKeyID: String
  public let secretAccessKey: String

  public init(accessKeyID: String, secretAccessKey: String) {
    self.accessKeyID = accessKeyID
    self.secretAccessKey = secretAccessKey
  }
}

public enum EngineEnvironment {
  public static func make(
    base: [String: String], keys: StorageKeys?, driveKeys: [String: StorageKeys] = [:]
  ) -> [String: String] {
    var env = base
    env["APPS_IN_DRIVE_REMOTE"] = nil
    env["APPS_IN_DRIVE_ROOT"] = nil
    env["APPS_IN_DRIVE_STEPS"] = "1"
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
    if let keys {
      env["APPS_IN_DRIVE_ACCESS_KEY_ID"] = keys.accessKeyID
      env["APPS_IN_DRIVE_SECRET_ACCESS_KEY"] = keys.secretAccessKey
    }
    for (drive, keys) in driveKeys {
      let prefix = DriveKeys.variablePrefix(for: drive)
      env["\(prefix)_ACCESS_KEY_ID"] = keys.accessKeyID
      env["\(prefix)_SECRET_ACCESS_KEY"] = keys.secretAccessKey
    }
    return env
  }
}

public struct EngineError: LocalizedError, Sendable {
  public let message: String

  public init(message: String) { self.message = message }
  public var errorDescription: String? { message }
}

public struct AppsInDriveEngine: Sendable {
  public let script: URL
  public let environment: @Sendable () -> [String: String]

  public init(script: URL, environment: @escaping @Sendable () -> [String: String]) {
    self.script = script
    self.environment = environment
  }

  public func output(_ arguments: [String]) async throws -> String {
    var stdout = ""
    for try await event in events(arguments) {
      if case .stdout(let line) = event { stdout += line + "\n" }
    }
    return stdout
  }

  public func lines(_ arguments: [String]) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
      Task {
        do {
          for try await event in events(arguments) {
            switch event {
            case .stdout(let line), .stderr(let line): continuation.yield(line)
            }
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
    }
  }

  enum Event: Sendable {
    case stdout(String)
    case stderr(String)
  }

  func events(_ arguments: [String]) -> AsyncThrowingStream<Event, Error> {
    AsyncThrowingStream { continuation in
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/bash")
      process.arguments = [script.path] + arguments
      process.environment = environment()
      let out = Pipe()
      let err = Pipe()
      process.standardOutput = out
      process.standardError = err
      process.standardInput = FileHandle.nullDevice
      let outReader = LineReader { continuation.yield(.stdout($0)) }
      let errReader = LineReader { continuation.yield(.stderr($0)) }
      out.fileHandleForReading.readabilityHandler = { outReader.feed($0.availableData) }
      err.fileHandleForReading.readabilityHandler = { errReader.feed($0.availableData) }
      process.terminationHandler = { proc in
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        outReader.feed(out.fileHandleForReading.readDataToEndOfFile())
        errReader.feed(err.fileHandleForReading.readDataToEndOfFile())
        outReader.flush()
        errReader.flush()
        if proc.terminationStatus == 0 {
          continuation.finish()
        } else {
          let message = errReader.lastLine.map { $0.replacingOccurrences(of: "apps-in-drive: ", with: "") }
          continuation.finish(throwing: EngineError(message: message ?? "failed (code \(proc.terminationStatus))"))
        }
      }
      continuation.onTermination = { reason in
        if case .cancelled = reason, process.isRunning { process.terminate() }
      }
      do {
        try process.run()
      } catch {
        continuation.finish(throwing: error)
      }
    }
  }
}

final class LineReader: @unchecked Sendable {
  private let lock = NSLock()
  private var buffer = Data()
  private let emit: (String) -> Void
  private(set) var lastLine: String?

  init(emit: @escaping (String) -> Void) { self.emit = emit }

  func feed(_ data: Data) {
    guard !data.isEmpty else { return }
    lock.lock()
    defer { lock.unlock() }
    buffer.append(data)
    while let newline = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
      let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
      buffer.removeSubrange(buffer.startIndex...newline)
      deliver(line)
    }
  }

  func flush() {
    lock.lock()
    defer { lock.unlock() }
    deliver(String(decoding: buffer, as: UTF8.self))
    buffer.removeAll()
  }

  private func deliver(_ line: String) {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    lastLine = line
    emit(line)
  }
}
