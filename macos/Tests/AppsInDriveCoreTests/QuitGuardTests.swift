import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct QuitGuardTests {
  @Test func letsTheAppQuitWhenNothingWritesToTheDrive() {
    #expect(QuitGuard.alert(for: []) == nil)
  }

  @Test func namesTheAppThatIsMoving() throws {
    let alert = try #require(QuitGuard.alert(for: [RunningWrite(appName: "GoLand", kind: .move)]))
    #expect(alert.title == "Quit while GoLand moves to the drive?")
    #expect(alert.text.contains("start it again"))
  }

  @Test func countsSeveralTasksAndNamesTheirApps() throws {
    let alert = try #require(
      QuitGuard.alert(for: [
        RunningWrite(appName: "Xcode", kind: .keepChanges), RunningWrite(appName: "GoLand", kind: .move),
      ]))
    #expect(alert.title == "Quit while 2 tasks write to the drive?")
    #expect(alert.text.hasPrefix(ListFormatter.localizedString(byJoining: ["GoLand", "Xcode"])))
  }

  @Test(arguments: [
    (["pack", "/Applications/GoLand.app", "--name", "goland"], RunningWrite.Kind.move),
    (["--drive", "nas", "pack", "/Applications/GoLand.app"], .move),
    (["keep-changes", "lol"], .keepChanges),
    (["rollback", "lol"], .rollback),
    (["remove", "lol"], .remove),
    (["run", "lol", "--update"], .update),
    (["move", "lol", "--to", "nas"], .relocate),
  ])
  func readsWhichEngineCommandsWriteToTheDrive(arguments: [String], kind: RunningWrite.Kind) {
    #expect(RunningWrite.Kind(arguments: arguments) == kind)
  }

  @Test(arguments: [
    ["run", "lol", "--wait"], ["run", "lol", "--attach"], ["evict", "lol"], ["verify", "lol"], ["eject", "lol", "--force"],
    ["set", "lol", "cache", "all"], ["move", "lol", "--cancel"],
  ])
  func leavesTasksThatCanStopAnyTime(arguments: [String]) {
    #expect(RunningWrite.Kind(arguments: arguments) == nil)
  }
}
