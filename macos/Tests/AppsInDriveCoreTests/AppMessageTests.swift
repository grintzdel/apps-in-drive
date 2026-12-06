import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct AppMessageTests {
  @Test func aMoveThatEndedSaysHowMuchUninstallingFrees() {
    #expect(
      AppMessage.moved(app: "GoLand", place: "the drive", sizeBytes: 9_800_000_000)
        == "GoLand is on the drive and its image is checked. Uninstall it from this Mac to free \(Bytes.text(9_800_000_000)).")
    #expect(
      AppMessage.moved(app: "GoLand", place: "NAS", sizeBytes: 0)
        == "GoLand is on NAS and its image is checked. Uninstall it from this Mac to free its space.")
  }

  @Test func aLauncherNotSetKeepsTheMoveApart() {
    #expect(
      AppMessage.launcherNotSet(app: "League of Legends", launcher: "Riot Client", found: false)
        == "League of Legends is on the drive and checked, but Riot Client, chosen to open it, was not found. Choose the app that opens it again.")
    #expect(
      AppMessage.launcherNotSet(app: "League of Legends", launcher: "Riot Client", found: true)
        == "League of Legends is on the drive and checked, but Riot Client could not be set to open it. Choose the app that opens it again.")
  }

  @Test func aPassedCheckSaysWhichCheckPassed() {
    #expect(AppMessage.checked(app: "GoLand", full: false) == "GoLand is checked: every part of its image on the drive matches.")
    #expect(AppMessage.checked(app: "GoLand", full: true) == "The full check of GoLand passed. Later checks will be quick.")
  }

  @Test func keptChangesSayEveryMacGetsThem() {
    #expect(
      AppMessage.changesKept(app: "League of Legends")
        == "The changes League of Legends made on this Mac are on the drive, for every Mac. Roll back returns to the version before.")
  }

  @Test func anUninstallThatFailedSaysWhatIsLeft() {
    #expect(
      AppMessage.trashFailed(app: "GoLand")
        == "GoLand could not be moved to the Trash, so it is still installed. Quit it if it is open and try again, or move it to the Trash in Finder.")
    #expect(
      AppMessage.linkFailed(app: "GoLand", folder: "Applications")
        == "GoLand is in the Trash, but no link to it could be left in Applications. GoLand still opens from Apps in Drive.")
  }
}

@Suite struct UpdateConfirmationTests {
  @Test func asksBeforeTheUpdateStarts() {
    #expect(UpdateConfirmation.title(app: "GoLand") == "Update GoLand on the drive?")
  }

  @Test func saysWhatOpensWhereItIsWrittenAndWhatIsDropped() {
    #expect(
      UpdateConfirmation.message(app: "GoLand", launcher: nil, drive: "Cloudflare R2", changesKB: 0)
        == "GoLand opens so it can update itself. What it writes goes into its image on Cloudflare R2. Quit it once the update is done. The version on the drive now is kept, so Roll back returns to it.")
    let withChanges = UpdateConfirmation.message(
      app: "League of Legends", launcher: "Riot Client", drive: "Cloudflare R2", changesKB: 2_300_000)
    #expect(withChanges.hasPrefix("League of Legends opens with Riot Client so it can update itself."))
    #expect(
      withChanges.hasSuffix(
        "The \(Bytes.text(kb: 2_300_000)) of changes made on this Mac are dropped first: if they are an update, put them on the drive instead."))
  }
}
