import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct DriveStopWithoutAppTests {
  private func needsStop(_ fields: String) -> EngineError {
    EngineError(stderr: ["@error drive.needs-stop \(fields)", "apps-in-drive: apps are using the drive: eject them first"], status: 1)
  }

  @Test func savingTheSettingsNamesTheAppsToQuit() {
    let text = needsStop("task=stop why=apps open=lol").text(app: nil, names: ["lol": "League of Legends"])
    #expect(
      text == "To save the drive settings, the drive must stop for a moment: quit League of Legends, then save again. Nothing was changed.")
  }

  @Test func choosingAnotherStorageSaysTheSame() {
    let text = needsStop("task=use why=apps open=goland").text(app: nil, names: ["goland": "GoLand"])
    #expect(text == "To save the drive settings, the drive must stop for a moment: quit GoLand, then save again. Nothing was changed.")
  }

  @Test func removingADriveNamesTheAppsToQuit() {
    let text = needsStop("task=drive-remove why=apps open=").text(app: nil)
    #expect(text == "To remove this drive, it must stop first: quit the apps open from the drive, then try again.")
  }

  @Test func anotherTaskAsksToWaitForIt() {
    #expect(needsStop("task=stop why=command open=").text(app: nil) == "Another task is using the drive. Try again once that task ends.")
  }

  @Test func aDriveThatDidNotStopAsksToTryAgain() {
    #expect(needsStop("task=stop why=stuck open=").text(app: nil) == "The drive did not stop. Try again in a moment.")
  }

  @Test func freeingUpSpaceNamesTheOtherAppsToQuit() {
    let text = needsStop("name=tft task=evict why=apps open=lol").text(app: "TFT", names: ["lol": "League of Legends"])
    #expect(text == "To free up the space TFT takes, the drive must stop for a moment: quit League of Legends, then try again.")
  }
}

@Suite struct RemainingCodeTests {
  private func error(_ line: String) -> EngineError {
    EngineError(stderr: ["@error \(line)", "apps-in-drive: failed"], status: 1)
  }

  @Test func aPreviousVersionRemovedMeanwhileOffersToRefresh() {
    #expect(
      error("rollback.gone name=tft").text(app: "TFT")
        == "The previous version of TFT was removed from the drive meanwhile, maybe from another Mac. Nothing was changed.")
    #expect(EngineMessage.actions(for: "rollback.gone") == [.refreshList])
  }

  @Test func anAppAlreadyAtItsPreviousVersionIsOnlyANote() {
    #expect(error("rollback.already name=tft").text(app: "TFT") == "TFT already is its previous version, so there is nothing to roll back.")
    #expect(EngineMessage.tone(for: "rollback.already") == .attention)
  }

  @Test func anIncompletePreviousVersionSaysTheAppStaysAsItIs() {
    #expect(
      error("rollback.incomplete name=tft").text(app: "TFT")
        == "The previous version of TFT cannot be restored: an update was cut short after it was kept, so it is incomplete. TFT stays as it is.")
  }

  @Test func anUpdateThatCouldNotBePutBackAsksForAFullCheck() {
    #expect(
      error("update.restore-failed name=tft").text(app: "TFT")
        == "TFT did not change during the update, but its image on the drive could not be put back as it was. Run a full check before you launch it.")
    #expect(EngineMessage.actions(for: "update.restore-failed") == [.fullCheck])
  }

  @Test func aDriveWithBrokenSettingsOffersItsSettings() {
    #expect(
      error("drive.settings-invalid id=nas").text(app: nil)
        == "The settings of this drive cannot be used. Fix them in Settings, then try again.")
    #expect(EngineMessage.actions(for: "drive.settings-invalid") == [.driveSettings])
  }

  @Test func anEjectNamesWhatStillUsesTheImage() {
    #expect(
      error("eject.still-used name=lol by=Riot%20Client").text(app: "League of Legends")
        == "League of Legends cannot be ejected yet: its files are still in use by Riot Client. Quit Riot Client, then try again.")
  }

  @Test func anEjectHeldByTheAppItselfSaysItIsStillOpen() {
    #expect(
      error("eject.still-used name=lol by=League%20of%20Legends").text(app: "League of Legends")
        == "League of Legends is still open, so it cannot be ejected yet. Quit it, then try again.")
  }

  @Test func anEjectHeldBySeveralProcessesNamesThemAll() {
    let text = error("eject.still-used name=lol by=Riot%20Client,Terminal").text(app: "League of Legends")
    #expect(text.contains("Riot Client") && text.contains("Terminal"))
  }

  @Test func anUnexpectedStopOffersToCopyItsDetails() {
    #expect(EngineMessage.actions(for: EngineError.unexpected) == [.tryAgain, .copyDetails])
    #expect(ProblemAction.copyDetails.title == "Copy details")
  }
}

@Suite struct FreedSpaceTests {
  @Test func theEngineLineGivesWhatWasFreedAndWhatStays() {
    let freed = FreedSpace(line: "@freed kb=1024 left=2048")
    #expect(freed == FreedSpace(kb: 1024, leftKB: 2048))
    #expect(FreedSpace(line: "@paused reason=offline") == nil)
    #expect(FreedSpace(line: "@freed kb=x left=0") == nil)
  }

  @Test func spaceICloudStillHoldsIsAnAttentionWithTryAgain() {
    #expect(EngineMessage.tone(for: AppProblem.icloudPartial) == .attention)
    #expect(EngineMessage.actions(for: AppProblem.icloudPartial) == [.tryAgain])
  }

  @Test func aWholeEvictionSaysOnlyWhatWasFreed() {
    #expect(FreedSpace(kb: 1024, leftKB: 0).text(app: "GoLand") == "\(Bytes.text(kb: 1024)) freed on this Mac.")
  }

  @Test func aPartialEvictionSaysWhatStaysAndWhy() {
    #expect(
      FreedSpace(kb: 1024, leftKB: 2048).text(app: "GoLand")
        == "\(Bytes.text(kb: 1024)) freed on this Mac. \(Bytes.text(kb: 2048)) of GoLand stays on this Mac because iCloud has not finished uploading it. Free up space again once iCloud is done.")
  }
}

@Suite struct SettingsPageTests {
  @Test func saveIsOpenWhileNoAppIsInUse() {
    #expect(SettingsSave.blocker(openApps: []) == nil)
  }

  @Test func saveWaitsForTheOneOpenApp() {
    #expect(
      SettingsSave.blocker(openApps: ["GoLand"])
        == "The drive cannot change while GoLand is open from it. Quit GoLand to save.")
  }

  @Test func saveWaitsForEveryOpenApp() {
    let text = SettingsSave.blocker(openApps: ["GoLand", "Xcode"])
    #expect(text?.hasPrefix("The drive cannot change while these apps are open from it: ") == true)
    #expect(text?.hasSuffix(". Quit them to save.") == true)
    #expect(text?.contains("GoLand") == true && text?.contains("Xcode") == true)
  }

  @Test func refusedKeysOnR2OpenTheTokensPage() {
    let link = SettingsCheck.dashboardLink(kind: "keys", provider: .r2)
    #expect(link?.title == "Open R2 API tokens")
    #expect(link?.url.absoluteString == "https://dash.cloudflare.com/?to=/:account/r2/api-tokens")
  }

  @Test func aMissingBucketOnR2OpensR2() {
    let link = SettingsCheck.dashboardLink(kind: "nobucket", provider: .r2)
    #expect(link?.title == "Open R2")
    #expect(link?.url.absoluteString == "https://dash.cloudflare.com/?to=/:account/r2/overview")
  }

  @Test func otherStoragesAndOtherFailuresHaveNoDashboardLink() {
    #expect(SettingsCheck.dashboardLink(kind: "keys", provider: .s3) == nil)
    #expect(SettingsCheck.dashboardLink(kind: "nobucket", provider: .rclone) == nil)
    #expect(SettingsCheck.dashboardLink(kind: "offline", provider: .r2) == nil)
  }

  @Test func importOutcomesThatNeedNothingAreNotes() {
    #expect(RcloneImportOutcome.missing.isNote)
    #expect(RcloneImportOutcome.notS3.isNote)
    #expect(!RcloneImportOutcome.unreadable.isNote)
    #expect(!RcloneImportOutcome.noKeys.isNote)
  }

  @Test func aFolderInsideABucketIsExplained() {
    #expect(
      RcloneImport.folderNote(remote: "r2:media/apps")
        == "“r2:media/apps” is a folder inside a bucket. Only a whole bucket can keep its keys in the keychain, so this drive stays set up through rclone.")
  }

  @Test func aRemoteLeftInRcloneSaysTheKeysStayThere() {
    #expect(
      AppMessage.remoteNotRemoved(remote: "r2")
        == "The keys are in the keychain, but rclone still keeps a copy of them in its settings. Remove the “r2” remote again.")
  }
}
