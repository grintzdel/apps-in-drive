import Foundation
import Testing

@testable import AppsInDriveCore

private func error(_ line: String) -> EngineError {
  EngineError(stderr: ["@error \(line)", "apps-in-drive: failed"], status: 1)
}

@Suite struct RepairLinkFailureTests {
  @Test func somethingAlreadyWhereTheLinkGoesAsksToMoveItAway() {
    #expect(
      error("link.not-a-link name=goland path=/Applications/GoLand.app").text(app: "GoLand")
        == "The link to GoLand was not repaired: something else is already where it goes. Move that item to the Trash, then try again. GoLand still opens from Apps in Drive.")
    #expect(EngineMessage.actions(for: "link.not-a-link") == [.showInFinder, .tryAgain])
    #expect(EngineMessage.tone(for: "link.not-a-link") == .attention)
  }

  @Test func aFolderThatRefusesTheLinkSaysTheAppStillOpens() {
    #expect(
      error("link.failed name=goland path=/Applications/GoLand.app").text(app: "GoLand")
        == "The link to GoLand could not be repaired: macOS did not allow a change in that folder. GoLand still opens from Apps in Drive.")
    #expect(EngineMessage.actions(for: "link.failed") == [.tryAgain, .showInFinder])
  }

  @Test func aLinkFailureShowsWhereTheLinkGoes() {
    #expect(EngineMessage.revealPath(for: error("link.not-a-link name=goland path=/Applications/GoLand%20EAP.app")) == "/Applications/GoLand EAP.app")
    #expect(EngineMessage.revealPath(for: error("link.failed name=goland path=/Applications/GoLand.app")) == "/Applications/GoLand.app")
    #expect(EngineMessage.revealPath(for: error("move.copy-failed name=goland")) == nil)
  }
}

@Suite struct MoveCancelFailureTests {
  @Test func aMoveNoLongerUnderWayHasNothingToRemove() {
    #expect(
      error("move.not-under-way name=goland").text(app: "GoLand")
        == "The move of GoLand to another drive is no longer under way, so there is no copy to remove.")
    #expect(EngineMessage.actions(for: "move.not-under-way") == [.refreshList])
    #expect(EngineMessage.tone(for: "move.not-under-way") == .attention)
    #expect(DriveMove.afterCancel(failedWith: "move.not-under-way") == .forget)
  }

  @Test func aMoveThatAlreadySwitchedOffersToFinishIt() {
    #expect(
      error("move.already-switched name=goland to=work").text(app: "GoLand")
        == "GoLand already opens from its new drive, so the copy there stays. Try again to finish the move and remove its old copy.")
    #expect(EngineMessage.actions(for: "move.already-switched") == [.tryAgain])
    #expect(DriveMove.afterCancel(failedWith: "move.already-switched") == .finish)
  }

  @Test func aCopyThatCouldNotBeRemovedCanBeRemovedAgain() {
    #expect(
      error("move.copy-not-removed name=goland to=work").text(app: "GoLand")
        == "The copy of GoLand on the other drive could not be removed. GoLand stays where it was and opens from there as before. Try again.")
    #expect(EngineMessage.actions(for: "move.copy-not-removed") == [.tryAgain])
    #expect(DriveMove.afterCancel(failedWith: "move.copy-not-removed") == .keep)
  }
}

@Suite struct AddedDriveFailureTests {
  private var r2: SetupDraft {
    var draft = SetupDraft()
    draft.r2Address = "https://3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a.r2.cloudflarestorage.com/games"
    return draft
  }

  @Test func storageAnotherDriveUsesFailsTheBucketCheck() {
    #expect(SetupTest.failedCheck(kind: CheckReport.taken(by: "Games").kind, place: .r2) == .bucket)
    #expect(SetupTest.failedCheck(kind: CheckReport.taken(by: "Games").kind, place: .other) == .bucket)
  }

  @Test func storageAnotherDriveUsesNamesThatDrive() {
    #expect(
      SetupTest.failureText(.bucket, report: .taken(by: "Games"), draft: r2)
        == "The bucket games is already the drive Games. Choose another bucket, or keep using Games.")
  }

  @Test func anRcloneFolderAnotherDriveUsesIsCalledAFolder() {
    var draft = SetupDraft()
    draft.place = .other
    draft.usesRcloneRemote = true
    draft.remote = "nas:apps-in-drive"
    #expect(
      SetupTest.failureText(.bucket, report: .taken(by: "NAS"), draft: draft)
        == "The folder nas:apps-in-drive is already the drive NAS. Choose another folder, or keep using NAS.")
  }

  @Test func otherFailuresKeepTheirText() {
    let report = CheckReport(kind: "nobucket")
    #expect(SetupTest.failureText(.bucket, report: report, draft: r2) == SetupTest.failureText(.bucket, kind: "nobucket", draft: r2))
  }

  @Test func aDriveAddedFromTheCommandLineSaysWhyItWasNotAdded() {
    #expect(
      error("drives.storage-taken id=work by=main").text(app: nil)
        == "This storage is already one of the drives on this Mac. Choose another storage, or keep using that drive.")
    #expect(
      error("drives.unreachable id=work").text(app: nil)
        == "This storage does not answer, so the drive was not added. Check its address and that this Mac is online, then try again.")
    #expect(
      error("drives.icloud-not-main id=work").text(app: nil)
        == "iCloud Drive can only be the main drive. Choose another storage for this drive.")
  }

  @Test func aTestThatStopsKeepsTheCodeAndEngineLinesForDetails() {
    let failure = EngineError(stderr: ["@error engine.unexpected step=none", "mktemp: failed"], status: 1)
    let report = CheckReport(failure: failure)
    #expect(report.kind == "error")
    #expect(report.detail == "engine.unexpected\nmktemp: failed")
  }

  @Test func aTestWithoutRcloneAsksToInstallIt() {
    let failure = EngineError(stderr: ["@error setup.rclone-missing", "apps-in-drive: rclone not found (brew install rclone)"], status: 1)
    #expect(CheckReport(failure: failure).kind == "norclone")
  }
}

@Suite struct DiagnosticsHomeTests {
  @Test func showsTheHomeFolderAsATilde() {
    let text = Diagnostics.text(
      appVersion: "1", system: "macOS", provider: "R2", appCount: 1,
      log: ["open /Users/jane/Library/Application Support/apps-in-drive/rclone.log", "/Users/janet/notes", "/Users/jane"],
      secrets: [], home: "/Users/jane")
    #expect(text.contains("open ~/Library/Application Support/apps-in-drive/rclone.log\n"))
    #expect(text.contains("/Users/janet/notes\n"))
    #expect(text.hasSuffix("\n~"))
  }
}
