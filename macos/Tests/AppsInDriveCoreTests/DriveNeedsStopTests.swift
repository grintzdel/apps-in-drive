import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct DriveNeedsStopTests {
  private func needsStop(task: String, why: String, open: String) -> EngineError {
    EngineError(
      stderr: ["@error drive.needs-stop name=hello task=\(task) why=\(why) open=\(open)", "apps-in-drive: busy"], status: 1)
  }

  @Test func aLaunchNamesTheAppsToQuit() {
    let text = needsStop(task: "launch", why: "apps", open: "lol").text(app: "TFT", names: ["lol": "League of Legends"])
    #expect(
      text
        == "TFT was updated from another Mac. To open the new version, the drive must stop for a moment: quit League of Legends, then try again.")
  }

  @Test func aRemovalNamesEveryOpenApp() {
    let text = needsStop(task: "remove", why: "apps", open: "lol,goland")
      .text(app: "TFT", names: ["lol": "League of Legends", "goland": "GoLand"])
    #expect(text.hasPrefix("To remove TFT, the drive must stop for a moment: quit "))
    #expect(text.contains("League of Legends") && text.contains("GoLand"))
  }

  @Test func aRollbackWithoutKnownNamesUsesTheEngineNames() {
    let text = needsStop(task: "rollback", why: "apps", open: "goland").text(app: "TFT")
    #expect(text == "To roll TFT back, the drive must stop for a moment: quit goland, then try again.")
  }

  @Test func withNoOpenAppListedItSaysTheOtherApps() {
    let text = needsStop(task: "remove", why: "apps", open: "").text(app: "TFT")
    #expect(text == "To remove TFT, the drive must stop for a moment: quit the other apps open from the drive, then try again.")
  }

  @Test func anotherCommandAsksToWait() {
    #expect(
      needsStop(task: "launch", why: "command", open: "").text(app: "TFT")
        == "Another task is using the drive, and TFT needs it stopped for a moment. Try again once that task ends.")
  }

  @Test func aDriveThatDidNotStopAsksToTryAgain() {
    #expect(
      needsStop(task: "rollback", why: "stuck", open: "").text(app: "TFT")
        == "The drive did not stop when TFT needed it to. Try again in a moment.")
  }

  @Test func itIsAnAttentionWithTryAgain() {
    #expect(EngineMessage.tone(for: "drive.needs-stop") == .attention)
    #expect(EngineMessage.actions(for: "drive.needs-stop") == [.tryAgain])
  }
}
