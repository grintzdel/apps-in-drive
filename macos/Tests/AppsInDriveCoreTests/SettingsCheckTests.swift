import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct SettingsCheckTests {
  @Test func aPassedTestSaysWhatItFound() {
    let status = SettingsCheck.status(CheckReport(kind: "ok", milliseconds: 120, appCount: 3))
    #expect(status.ok)
    #expect(status.text == "Connected: read and write, 3 apps, answered in 120 ms")
    #expect(status.detail == nil)
  }

  @Test(arguments: [
    ("readonly", "The keys can read the storage but not write to it. Moving apps and saving updates need writing: make a token with the Object Read & Write permission and enter its keys."),
    ("keys", "The storage refused the keys. Copy both keys again from the page where the token was made, or make a new token."),
    ("nokeys", "No keys are saved on this Mac. Enter the Access Key ID and the Secret Access Key."),
    ("nobucket", "The bucket or folder was not found. Create it, or correct its name."),
    ("unreachable", "The storage does not answer. The address may have a typo, or the network blocks it."),
    ("offline", "This Mac is not connected to the internet. Connect to a network, then test again."),
    ("norclone", "rclone is not on this Mac. Install it with Homebrew (brew install rclone), then test again."),
  ])
  func aFailureSaysWhatToDo(kind: String, text: String) {
    let status = SettingsCheck.status(CheckReport(kind: kind, detail: "AccessDenied: 403"))
    #expect(!status.ok)
    #expect(status.text == text)
  }

  @Test func theEngineTextIsOnlyADetail() {
    let status = SettingsCheck.status(CheckReport(kind: "keys", detail: "AccessDenied: 403"))
    #expect(status.detail == "AccessDenied: 403")
    #expect(SettingsCheck.status(CheckReport(kind: "keys")).detail == nil)
  }

  @Test func anUnknownStopSaysTheTestStopped() {
    let status = SettingsCheck.status(CheckReport(kind: "error", detail: "rclone: exit 7"))
    #expect(status.text == "The test stopped before the end. Try again in a moment.")
    #expect(status.detail == "rclone: exit 7")
  }
}
