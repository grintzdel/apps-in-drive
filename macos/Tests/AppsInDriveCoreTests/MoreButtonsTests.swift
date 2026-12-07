import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct LauncherMissingTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func aDeletedLauncherIsNamedWithWhatToDo() {
    #expect(
      error("launch.launcher-missing name=lol launcher=Riot%20Client").text(app: "League of Legends")
        == "League of Legends opens with Riot Client, and Riot Client is no longer on this Mac. Choose the launcher, or open League of Legends directly.")
  }

  @Test func withoutItsNameTheLauncherIsStillExplained() {
    #expect(
      error("launch.launcher-missing name=lol").text(app: "League of Legends")
        == "The app that opens League of Legends is no longer on this Mac. Choose the launcher, or open League of Legends directly.")
  }

  @Test func aDeletedLauncherOffersToChooseOneOrOpenTheAppDirectly() {
    #expect(EngineMessage.actions(for: "launch.launcher-missing") == [.chooseLauncher, .openDirectly])
    #expect(ProblemAction.chooseLauncher.title == "Choose the launcher…")
    #expect(ProblemAction.openDirectly.title == "Open the app directly")
  }

  @Test func aDeletedLauncherIsAStepNotAFailure() {
    #expect(EngineMessage.tone(for: "launch.launcher-missing") == .attention)
  }

  @Test func openingDirectlySkipsTheLauncher() {
    #expect(LaunchArguments.make(name: "lol", launcherIsOpen: false, direct: true) == ["run", "lol", "--wait", "--direct"])
    #expect(LaunchArguments.make(name: "lol", launcherIsOpen: false, direct: false) == ["run", "lol", "--wait"])
    #expect(LaunchArguments.make(name: "lol", launcherIsOpen: true, direct: false) == ["run", "lol", "--attach"])
  }
}

@Suite struct MoveButtonTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func aCopyThatFailsItsCheckOnTheDriveOffersToRemoveItAndMoveAgain() {
    #expect(EngineMessage.actions(for: "move.verify-failed") == [.removeAndMoveAgain])
    #expect(ProblemAction.removeAndMoveAgain.title == "Remove and move again")
    #expect(MoveRetry.after("move.verify-failed") == .replacingCopy)
  }

  @Test func anInterruptedUploadSaysHowMuchIsOnTheDrive() {
    #expect(
      error("move.upload-interrupted name=goland uploaded=4200000000 total=9800000000").text(app: "GoLand")
        == "Moving GoLand stopped at step 3 of 4: the upload was interrupted with \(Bytes.text(4_200_000_000)) of \(Bytes.text(9_800_000_000)) on the drive. GoLand is unchanged on this Mac.")
  }

  @Test func anInterruptedUploadOffersToResumeOrRemoveWhatWasCopied() {
    #expect(EngineMessage.actions(for: "move.upload-interrupted") == [.resumeUpload, .removeCopied])
    #expect(ProblemAction.resumeUpload.title == "Resume the upload")
    #expect(ProblemAction.removeCopied.title == "Remove what was copied")
    #expect(MoveRetry.after("move.upload-interrupted") == .again)
  }

  @Test func anUploadNotListedYetOffersToCheckNow() {
    #expect(EngineMessage.actions(for: "move.not-listed-yet") == [.checkNow])
    #expect(ProblemAction.checkNow.title == "Check now")
    #expect(MoveRetry.after("move.not-listed-yet") == .checkingUpload)
  }

  @Test func anUploadNotListedYetSaysWhenItIsCheckedAgainByItself() {
    #expect(
      EngineMessage.notListedYet(app: "GoLand", checksAgain: true)
        == "GoLand is uploaded, but the drive does not list it yet. This can take a minute: Apps in Drive checks again in a few seconds.")
    #expect(
      error("move.not-listed-yet name=goland").text(app: "GoLand")
        == "GoLand is uploaded, but the drive does not list it yet. This can take a minute: check again in a moment.")
  }

  @Test func eachRetryOfAMoveGivesItsOwnPackArguments() {
    let source = "/Applications/GoLand.app"
    #expect(PackArguments.make(source: source, name: "goland", target: DriveInfo.mainID, retry: .again)
      == ["pack", source, "--name", "goland"])
    #expect(PackArguments.make(source: source, name: "goland", target: DriveInfo.mainID, retry: .removingLeftover)
      == ["pack", source, "--name", "goland", "--remove-leftover"])
    #expect(PackArguments.make(source: source, name: "goland", target: "spare", retry: .replacingCopy)
      == ["--drive", "spare", "pack", source, "--name", "goland", "--replace"])
    #expect(PackArguments.make(source: source, name: "goland", target: DriveInfo.mainID, retry: .checkingUpload)
      == ["pack", "--name", "goland", "--check-upload"])
    #expect(PackArguments.clean(name: "goland", target: "spare") == ["--drive", "spare", "clean", "goland"])
  }

  @Test func theLeftoverRetriesStillRemoveTheLeftover() {
    for code in ["move.leftover", "move.copy-failed", "move.copy-different", "move.copy-signature"] {
      #expect(MoveRetry.after(code) == .removingLeftover, "\(code)")
    }
    #expect(MoveRetry.after(nil) == .again)
  }

  @Test func anEmptyNameSaysWhyMoveIsDisabled() {
    #expect(InstalledApps.nameProblem("", driveApps: []) == "Give it a name for the drive")
  }
}

@Suite struct CheckButtonTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func aFailedCheckOffersToCheckAgainOrMoveTheAppAgain() {
    #expect(EngineMessage.actions(for: "check.failed") == [.checkAgain, .moveToDriveAgain])
    #expect(ProblemAction.checkAgain.title == "Check again")
    #expect(ProblemAction.moveToDriveAgain.title == "Move to drive again")
  }

  @Test func aCopyThatDiffersOffersAnotherCopyOrToMoveTheAppAgain() {
    #expect(EngineMessage.actions(for: "check.copy-differs") == [.chooseInstalledCopy, .moveToDriveAgain])
  }

  @Test func anImageThatChangedWhileCheckedAsksToCheckAgain() {
    #expect(
      error("check.changed-while-checking name=goland").text(app: "GoLand")
        == "The full check of GoLand passed, but its result could not be saved because the image changed during the check. Run the check again.")
    #expect(EngineMessage.actions(for: "check.changed-while-checking") == [.checkAgain])
  }
}

@Suite struct SilentRetryTests {
  private func answers(_ retry: SilentRetry, _ attempts: [(String, String?)]) -> [Bool] {
    var retry = retry
    return attempts.map { retry.shouldRetry($0.0, code: $0.1) }
  }

  @Test func aLostDriveLockIsRetriedOnceWithoutAMessage() {
    #expect(answers(.drive, [("goland", "drive.lock-lost"), ("goland", "drive.lock-lost")]) == [true, false])
  }

  @Test func aDriveStillStoppingIsRetriedOnceWithoutAMessage() {
    #expect(
      answers(.drive, [("goland", "drive.stopping"), ("goland", "drive.stopping"), ("goland", "drive.stopping")])
        == [true, false, true])
  }

  @Test func otherFailuresShowAtOnce() {
    #expect(answers(.drive, [("goland", "drive.busy"), ("goland", nil)]) == [false, false])
  }

  @Test func eachTaskHasItsOwnRetry() {
    #expect(answers(.drive, [("goland", "drive.stopping"), ("xcode", "drive.stopping")]) == [true, true])
  }

  @Test func aTaskThatEndedWellGetsItsSilentRetryBack() {
    var retry = SilentRetry.drive
    let first = retry.shouldRetry("goland", code: "drive.lock-lost")
    retry.ended("goland")
    let afterSuccess = retry.shouldRetry("goland", code: "drive.lock-lost")
    #expect(first && afterSuccess)
  }

  @Test func anUploadNotListedYetIsCheckedAgainOnceByItself() {
    #expect(
      answers(
        .notListed,
        [("move:goland", "move.not-listed-yet"), ("move:goland", "move.not-listed-yet"), ("move:goland", "drive.stopping")])
        == [true, false, false])
  }
}

@Suite struct DriveSilenceTests {
  @Test func aListThatFailedMeansTheDriveDoesNotAnswer() {
    #expect(Library.driveDoesNotAnswer(listFailed: true, drives: ["main"], unreachable: [], shown: nil))
  }

  @Test func aDriveThatListedAnswers() {
    #expect(!Library.driveDoesNotAnswer(listFailed: false, drives: ["main"], unreachable: [], shown: nil))
  }

  @Test func theShownDriveDoesNotAnswerWhenItIsUnreachable() {
    #expect(Library.driveDoesNotAnswer(listFailed: false, drives: ["main", "spare"], unreachable: ["spare"], shown: "spare"))
    #expect(!Library.driveDoesNotAnswer(listFailed: false, drives: ["main", "spare"], unreachable: ["spare"], shown: "main"))
  }

  @Test func allDrivesTogetherDoNotAnswerOnlyWhenNoneAnswers() {
    #expect(!Library.driveDoesNotAnswer(listFailed: false, drives: ["main", "spare"], unreachable: ["spare"], shown: nil))
    #expect(Library.driveDoesNotAnswer(listFailed: false, drives: ["main", "spare"], unreachable: ["main", "spare"], shown: nil))
  }
}

@Suite struct ReplaceConfirmationTests {
  @Test func asksBeforeReplacingTheCopyOnTheDrive() {
    #expect(ReplaceConfirmation.title(app: "Xcode") == "Replace Xcode on the drive with the copy on this Mac?")
  }

  @Test func saysWhatIsRemovedAndWhatStays() {
    #expect(ReplaceConfirmation.message(app: "Xcode", drive: "Cloudflare R2")
      == "The copy of Xcode on Cloudflare R2 is removed, with the previous version kept there, then the copy installed on this Mac is moved again. Every Mac gets the new copy. Xcode stays installed here until the new copy is checked.")
  }
}
