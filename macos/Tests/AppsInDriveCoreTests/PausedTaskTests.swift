import Foundation
import Testing

@testable import AppsInDriveCore

@Suite struct PausedTaskTests {
  private let file = FileManager.default.temporaryDirectory.appendingPathComponent("paused-\(UUID().uuidString).json")
  private let start = Date(timeIntervalSince1970: 1_796_500_000)

  @Test func pausedTasksAreReadBackAfterTheAppQuits() {
    defer { try? FileManager.default.removeItem(at: file) }
    let tasks = [
      PausedTask.launch(name: "lol", doneBytes: 300, totalBytes: 900, label: "First launch on this Mac", startedAt: start),
      PausedTask.move(
        name: "goland", source: "/Applications/GoLand.app", sizeBytes: 4_000, launcher: nil, target: "nas", step: .upload,
        startedAt: start),
    ]
    PausedTask.save(tasks, to: file)
    #expect(PausedTask.load(from: file) == tasks)
  }

  @Test func nothingIsPausedWithoutAFileOrWithABrokenOne() throws {
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(PausedTask.load(from: file).isEmpty)
    try "not json".write(to: file, atomically: true, encoding: .utf8)
    #expect(PausedTask.load(from: file).isEmpty)
  }

  @Test func savingNoPausedTaskRemovesTheFile() {
    PausedTask.save([PausedTask.launch(name: "lol", doneBytes: 0, totalBytes: 0, label: nil, startedAt: start)], to: file)
    PausedTask.save([], to: file)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }

  @Test func aPausedMoveComesBackAtTheStepItReached() {
    let task = PausedTask.move(
      name: "goland", source: "/A.app", sizeBytes: 1, launcher: "/Applications/Riot Client.app", target: "main",
      step: .verify, startedAt: start)
    #expect(task.moveProgress.step == .verify)
    #expect(task.launcherURL?.path == "/Applications/Riot Client.app")
  }

  @Test func aPausedLaunchComesBackWithWhatItHadDownloaded() {
    let task = PausedTask.launch(name: "lol", doneBytes: 300, totalBytes: 900, label: nil, startedAt: start)
    #expect(task.download?.doneBytes == 300)
    #expect(task.download?.totalBytes == 900)
    #expect(PausedTask.launch(name: "lol", doneBytes: 0, totalBytes: 0, label: nil, startedAt: start).download == nil)
  }
}
