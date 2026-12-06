import Foundation
import Testing

@testable import AppsInDriveCore

@Suite struct EngineTaskTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("engine-tasks-\(UUID().uuidString)")

  private func engine(_ body: String) throws -> AppsInDriveEngine {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let script = folder.appendingPathComponent("engine.sh")
    try body.write(to: script, atomically: true, encoding: .utf8)
    return AppsInDriveEngine(script: script, tasks: folder.appendingPathComponent("tasks"), environment: { [:] })
  }

  private func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> [String] {
    var lines: [String] = []
    for try await line in stream { lines.append(line) }
    return lines
  }

  private func waitFor(_ file: URL) async throws {
    for _ in 0..<200 where !FileManager.default.fileExists(atPath: file.path) {
      try await Task.sleep(for: .milliseconds(100))
    }
  }

  private func waitUntilEnded(_ engine: AppsInDriveEngine) async throws {
    for _ in 0..<200 where engine.running().contains(where: { !$0.hasEnded }) {
      try await Task.sleep(for: .milliseconds(100))
    }
  }

  @Test func aTaskStartedByAnEarlierRunOfTheAppIsListedWithItsArguments() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try engine("sleep 2\n")
    let started = try first.start(["run", "lol", "--wait"], context: ["launcher": "/Applications/Riot Client.app"])
    let later = try engine("sleep 2\n")
    let found = try #require(later.running().first)
    #expect(found.id == started.id)
    #expect(found.arguments == ["run", "lol", "--wait"])
    #expect(found.context["launcher"] == "/Applications/Riot Client.app")
    #expect(!found.hasEnded)
    kill(-found.pid, SIGTERM)
  }

  @Test func attachingReplaysWhatTheTaskAlreadySaidThenFollowsItToTheEnd() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let said = folder.appendingPathComponent("said")
    let engine = try engine(
      "printf '@open\\n' >&2\nprintf 'listed\\n'\ntouch '\(said.path)'\nsleep 1\nprintf '@started\\n' >&2\n")
    let task = try engine.start([], context: [:])
    try await waitFor(said)
    let lines = try await collect(engine.attach(task))
    #expect(Set(lines.prefix(2)) == ["@open", "listed"])
    #expect(lines.dropFirst(2) == ["@attached", "@started"])
  }

  @Test func aTaskThatFailedWhileNobodyFollowedItEndsWithItsCode() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let engine = try engine("printf '@error drive.busy\\n' >&2\nprintf 'apps-in-drive: busy\\n' >&2\nexit 1\n")
    let task = try engine.start([], context: [:])
    try await waitUntilEnded(engine)
    #expect(engine.running().first?.hasEnded == true)
    await #expect {
      _ = try await collect(engine.attach(task))
    } throws: { error in
      (error as? EngineError)?.code == "drive.busy"
    }
  }

  @Test func aTaskFollowedToItsEndIsNoLongerListed() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let engine = try engine("printf 'done\\n'\n")
    #expect(try await collect(engine.lines(["check"])) == ["done"])
    #expect(engine.running().isEmpty)
  }

  @Test func aTaskKeepsRunningWhenItsReaderGoesAway() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let mark = folder.appendingPathComponent("reached")
    let engine = try engine("printf 'one\\n'\nsleep 1\nprintf 'two\\n'\ntouch '\(mark.path)'\n")
    _ = try engine.start(["pack"], context: [:])
    try await waitFor(mark)
    #expect(FileManager.default.fileExists(atPath: mark.path))
  }

  @Test func stoppingATaskNobodyFollowsEndsItsProcesses() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let engine = try engine("sleep 30\n")
    let task = try engine.start(["pack"], context: [:])
    engine.stop(task)
    var alive = true
    for _ in 0..<50 where alive {
      try await Task.sleep(for: .milliseconds(100))
      alive = kill(task.pid, 0) == 0
    }
    #expect(!alive)
    #expect(engine.running().isEmpty)
  }

  @Test func stoppingAnAttachedTaskEndsItsProcesses() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let engine = try engine("printf '@progress done=1 total=2\\n' >&2\nsleep 30\n")
    let task = try engine.start([], context: [:])
    let reader = Task {
      for try await line in engine.attach(task) where line == "@attached" {
        try await Task.sleep(for: .seconds(30))
      }
    }
    try await Task.sleep(for: .milliseconds(500))
    reader.cancel()
    var alive = true
    for _ in 0..<50 where alive {
      try await Task.sleep(for: .milliseconds(100))
      alive = kill(task.pid, 0) == 0
    }
    #expect(!alive)
    #expect(engine.running().isEmpty)
  }
}

@Suite struct ResumedTaskTests {
  @Test func aLaunchComesBackWithHowItWasStarted() {
    #expect(ResumedTask(arguments: ["run", "lol", "--wait"]) == .launch(name: "lol", launcherIsOpen: false, direct: false))
    #expect(ResumedTask(arguments: ["run", "lol", "--attach", "--direct"]) == .launch(name: "lol", launcherIsOpen: true, direct: true))
  }

  @Test func anUpdateSessionIsNotALaunch() {
    #expect(ResumedTask(arguments: ["run", "goland", "--update"]) == .update(name: "goland"))
  }

  @Test func aMoveToTheDriveKeepsItsDriveAndWhatItRetries() {
    #expect(ResumedTask(arguments: ["pack", "/Applications/GoLand.app", "--name", "goland"])
      == .move(name: "goland", target: DriveInfo.mainID, retry: .again))
    #expect(ResumedTask(arguments: ["--drive", "nas", "pack", "/Applications/GoLand.app", "--name", "goland", "--replace"])
      == .move(name: "goland", target: "nas", retry: .replacingCopy))
    #expect(ResumedTask(arguments: ["pack", "/A.app", "--name", "a", "--remove-leftover"]) == .move(name: "a", target: DriveInfo.mainID, retry: .removingLeftover))
    #expect(ResumedTask(arguments: ["pack", "--name", "a", "--check-upload"]) == .move(name: "a", target: DriveInfo.mainID, retry: .checkingUpload))
  }

  @Test func aCheckKeepsItsDepthAndTheCopyItComparesWith() {
    #expect(ResumedTask(arguments: ["verify", "goland"]) == .check(name: "goland", deep: false, against: nil))
    #expect(ResumedTask(arguments: ["verify", "goland", "--deep", "--against", "/Applications/GoLand.app"])
      == .check(name: "goland", deep: true, against: "/Applications/GoLand.app"))
  }

  @Test func otherTasksComeBackByTheirApp() {
    #expect(ResumedTask(arguments: ["keep-changes", "figma"]) == .keepChanges(name: "figma"))
    #expect(ResumedTask(arguments: ["rollback", "figma"]) == .rollback(name: "figma"))
    #expect(ResumedTask(arguments: ["evict", "figma"]) == .freeUp(name: "figma"))
    #expect(ResumedTask(arguments: ["set", "figma", "cache", "all"]) == .keepWhole(name: "figma", true))
    #expect(ResumedTask(arguments: ["move", "figma", "--to", "nas"]) == .other(name: "figma"))
  }

  @Test func aTaskWithoutAnAppIsNotResumed() {
    #expect(ResumedTask(arguments: ["list", "--porcelain"]) == nil)
    #expect(ResumedTask(arguments: []) == nil)
  }
}
