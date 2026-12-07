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
  public static let unexpected = "engine.unexpected"
  public static let macFull = "space.mac-full"

  public let message: String
  public let code: String?
  public let fields: [String: String]
  public let output: [String]

  public init(message: String, code: String? = nil, fields: [String: String] = [:], output: [String] = []) {
    self.message = message
    self.code = code
    self.fields = fields
    self.output = output
  }

  public init(stderr: [String], status: Int32) {
    let prefix = "apps-in-drive: "
    let errors = stderr.filter { $0.hasPrefix("@error ") }.map { line in
      line.dropFirst("@error ".count).split(separator: " ").map(String.init)
    }
    let chosen = errors.last { $0.first != Self.unexpected } ?? errors.last
    var fields: [String: String] = [:]
    for field in chosen?.dropFirst() ?? [] {
      guard let equals = field.firstIndex(of: "=") else { continue }
      let value = String(field[field.index(after: equals)...])
      fields[String(field[..<equals])] = value.removingPercentEncoding ?? value
    }
    let said = stderr.last { !$0.hasPrefix("@") }.map {
      $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : $0
    }
    let code = chosen?.first == Self.unexpected && fields["cause"] == "mac-full" ? Self.macFull : chosen?.first
    self.init(
      message: said ?? "failed (code \(status))", code: code, fields: fields,
      output: stderr.filter { !$0.hasPrefix("@") })
  }

  public var errorDescription: String? { text(app: nil) }

  public func text(app: String?, names: [String: String] = [:]) -> String {
    EngineMessage.text(for: self, app: app, names: names) ?? message
  }

  public var details: String { ([code].compactMap { $0 } + output.suffix(30)).joined(separator: "\n") }
}

public struct AppsInDriveEngine: Sendable {
  public let script: URL
  public let tasks: URL?
  public let environment: @Sendable () -> [String: String]

  public init(script: URL, tasks: URL? = nil, environment: @escaping @Sendable () -> [String: String]) {
    self.script = script
    self.tasks = tasks
    self.environment = environment
  }

  public func output(_ arguments: [String]) async throws -> String {
    var stdout = ""
    for try await event in events(arguments) {
      if case .stdout(let line) = event { stdout += line + "\n" }
    }
    return stdout
  }

  public func lines(_ arguments: [String], context: [String: String] = [:]) -> AsyncThrowingStream<String, Error> {
    guard tasks != nil else { return pipedLines(arguments) }
    do {
      return follow(try start(arguments, context: context), replays: false)
    } catch {
      return AsyncThrowingStream { $0.finish(throwing: error) }
    }
  }

  public func running() -> [EngineTask] {
    guard let tasks else { return [] }
    let folders = (try? FileManager.default.contentsOfDirectory(at: tasks, includingPropertiesForKeys: nil)) ?? []
    return folders.compactMap { EngineTask.read(from: $0) }.sorted { $0.startedAt < $1.startedAt }
  }

  public func start(_ arguments: [String], context: [String: String]) throws -> EngineTask {
    guard let tasks else { throw CocoaError(.fileNoSuchFile) }
    let id = UUID().uuidString
    let folder = tasks.appendingPathComponent(id)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let files = EngineTask.Files(folder: folder)
    FileManager.default.createFile(atPath: files.out.path, contents: nil)
    FileManager.default.createFile(atPath: files.err.path, contents: nil)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", #"/bin/bash "$0" "$@"; s=$?; printf '%s\n' "$s" >"$APPS_IN_DRIVE_TASK_EXIT"; exit "$s""#, script.path] + arguments
    var env = environment()
    env["APPS_IN_DRIVE_TASK_EXIT"] = files.exit.path
    process.environment = env
    process.standardOutput = try FileHandle(forWritingTo: files.out)
    process.standardError = try FileHandle(forWritingTo: files.err)
    process.standardInput = FileHandle.nullDevice
    process.terminationHandler = { Spawned.shared.remove($0) }
    Spawned.shared.add(process)
    try process.run()
    let task = EngineTask(
      id: id, pid: process.processIdentifier, arguments: arguments, context: context, startedAt: Date(), folder: folder)
    try task.save()
    return task
  }

  public func stop(_ task: EngineTask) {
    if getpgid(task.pid) == task.pid { kill(-task.pid, SIGTERM) } else { kill(task.pid, SIGTERM) }
    try? FileManager.default.removeItem(at: task.folder)
  }

  public func attach(_ task: EngineTask) -> AsyncThrowingStream<String, Error> {
    follow(task, replays: true)
  }

  private func follow(_ task: EngineTask, replays: Bool) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
      let files = EngineTask.Files(folder: task.folder)
      let outReader = LineReader { continuation.yield($0) }
      let errReader = LineReader(keepsLines: true) { continuation.yield($0) }
      let reader = Task.detached {
        var outAt: UInt64 = 0
        var errAt: UInt64 = 0
        var caughtUp = !replays
        while !Task.isCancelled {
          let status = EngineTask.status(in: files, pid: task.pid)
          outReader.feed(Self.read(files.out, from: &outAt))
          errReader.feed(Self.read(files.err, from: &errAt))
          if !caughtUp {
            caughtUp = true
            continuation.yield("@attached")
          }
          if let status {
            outReader.flush()
            errReader.flush()
            try? FileManager.default.removeItem(at: task.folder)
            if status == 0 {
              continuation.finish()
            } else {
              continuation.finish(throwing: EngineError(stderr: errReader.lines, status: status))
            }
            return
          }
          try? await Task.sleep(for: .milliseconds(150))
        }
      }
      continuation.onTermination = { reason in
        reader.cancel()
        guard case .cancelled = reason else { return }
        stop(task)
      }
    }
  }

  private static func read(_ file: URL, from offset: inout UInt64) -> Data {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return Data() }
    defer { try? handle.close() }
    guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd() else { return Data() }
    offset += UInt64(data.count)
    return data
  }

  private func pipedLines(_ arguments: [String]) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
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
      continuation.onTermination = { _ in task.cancel() }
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
      let errReader = LineReader(keepsLines: true) { continuation.yield(.stderr($0)) }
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
          continuation.finish(throwing: EngineError(stderr: errReader.lines, status: proc.terminationStatus))
        }
      }
      continuation.onTermination = { reason in
        guard case .cancelled = reason, process.isRunning else { return }
        let pid = process.processIdentifier
        if getpgid(pid) == pid { kill(-pid, SIGTERM) } else { process.terminate() }
      }
      do {
        try process.run()
      } catch {
        continuation.finish(throwing: error)
      }
    }
  }
}

public struct EngineTask: Codable, Equatable, Sendable {
  public let id: String
  public let pid: Int32
  public let arguments: [String]
  public let context: [String: String]
  public let startedAt: Date
  public private(set) var folder: URL

  private enum CodingKeys: String, CodingKey {
    case id, pid, arguments, context, startedAt
  }

  init(id: String, pid: Int32, arguments: [String], context: [String: String], startedAt: Date, folder: URL) {
    self.id = id
    self.pid = pid
    self.arguments = arguments
    self.context = context
    self.startedAt = startedAt
    self.folder = folder
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try values.decode(String.self, forKey: .id), pid: try values.decode(Int32.self, forKey: .pid),
      arguments: try values.decode([String].self, forKey: .arguments),
      context: try values.decode([String: String].self, forKey: .context),
      startedAt: try values.decode(Date.self, forKey: .startedAt), folder: URL(fileURLWithPath: "/"))
  }

  struct Files {
    let out: URL
    let err: URL
    let exit: URL
    let record: URL

    init(folder: URL) {
      out = folder.appendingPathComponent("out")
      err = folder.appendingPathComponent("err")
      exit = folder.appendingPathComponent("exit")
      record = folder.appendingPathComponent("task.json")
    }
  }

  public var hasEnded: Bool { Self.status(in: Files(folder: folder), pid: pid) != nil }

  public var withoutDrive: [String] {
    arguments.first == "--drive" ? Array(arguments.dropFirst(2)) : arguments
  }

  func save() throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(self).write(to: Files(folder: folder).record, options: .atomic)
  }

  static func read(from folder: URL) -> EngineTask? {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let data = try? Data(contentsOf: Files(folder: folder).record),
      var task = try? decoder.decode(EngineTask.self, from: data)
    else { return nil }
    task.folder = folder
    return task
  }

  static func status(in files: Files, pid: Int32) -> Int32? {
    if let text = try? String(contentsOf: files.exit, encoding: .utf8),
      let code = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    {
      return code
    }
    if kill(pid, 0) == 0 || errno == EPERM { return nil }
    return (try? String(contentsOf: files.exit, encoding: .utf8)).flatMap {
      Int32($0.trimmingCharacters(in: .whitespacesAndNewlines))
    } ?? 143
  }
}

final class Spawned: @unchecked Sendable {
  static let shared = Spawned()
  private let lock = NSLock()
  private var processes: [ObjectIdentifier: Process] = [:]

  func add(_ process: Process) {
    lock.lock()
    defer { lock.unlock() }
    processes[ObjectIdentifier(process)] = process
  }

  func remove(_ process: Process) {
    lock.lock()
    defer { lock.unlock() }
    processes[ObjectIdentifier(process)] = nil
  }
}

final class LineReader: @unchecked Sendable {
  private let lock = NSLock()
  private var buffer = Data()
  private let emit: (String) -> Void
  private let keepsLines: Bool
  private(set) var lines: [String] = []

  init(keepsLines: Bool = false, emit: @escaping (String) -> Void) {
    self.keepsLines = keepsLines
    self.emit = emit
  }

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
    if keepsLines {
      lines.append(line)
      if lines.count > 400 { lines.removeFirst(lines.count - 300) }
    }
    emit(line)
  }
}

public struct FollowedLines: AsyncSequence {
  public typealias Element = String
  let source: AsyncThrowingStream<String, Error>
  let caughtUp: @MainActor () -> Void

  public init(source: AsyncThrowingStream<String, Error>, caughtUp: @escaping @MainActor () -> Void) {
    self.source = source
    self.caughtUp = caughtUp
  }

  public struct AsyncIterator: AsyncIteratorProtocol {
    var inner: AsyncThrowingStream<String, Error>.AsyncIterator
    let caughtUp: @MainActor () -> Void

    public mutating func next() async throws -> String? {
      while let line = try await inner.next() {
        if line == "@attached" {
          await caughtUp()
          continue
        }
        return line
      }
      return nil
    }
  }

  public func makeAsyncIterator() -> AsyncIterator {
    AsyncIterator(inner: source.makeAsyncIterator(), caughtUp: caughtUp)
  }
}
