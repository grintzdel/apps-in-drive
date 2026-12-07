import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct EngineErrorTests {
  @Test func readsTheCodeAndItsFields() {
    let error = EngineError(
      stderr: ["Checking…", "@error check.failed name=goland bad=3", "apps-in-drive: 3 image file(s) missing"],
      status: 1)
    #expect(error.code == "check.failed")
    #expect(error.fields == ["name": "goland", "bad": "3"])
    #expect(error.message == "3 image file(s) missing")
  }

  @Test func decodesSpacesInFieldValues() {
    let error = EngineError(stderr: ["@error launch.gone name=a%20b"], status: 1)
    #expect(error.fields["name"] == "a b")
  }

  @Test func prefersTheFailureItselfOverTheUnexpectedExitItCaused() {
    let error = EngineError(
      stderr: ["@error launch.image-not-opened name=goland", "apps-in-drive: could not open", "@error engine.unexpected step=open"],
      status: 1)
    #expect(error.code == "launch.image-not-opened")
  }

  @Test func anUnexpectedFailureKeepsItsStep() {
    let error = EngineError(stderr: ["@open", "@error engine.unexpected step=open"], status: 1)
    #expect(error.code == "engine.unexpected")
    #expect(error.fields["step"] == "open")
  }

  @Test func withoutACodeItSaysWhatTheEngineSaid() {
    let error = EngineError(stderr: ["apps-in-drive: something odd"], status: 1)
    #expect(error.code == nil)
    #expect(error.text(app: "GoLand") == "something odd")
    #expect(EngineError(stderr: [], status: 3).message == "failed (code 3)")
  }

  @Test func detailsHoldTheCodeAndTheEngineLinesButNotItsProgress() {
    let error = EngineError(
      stderr: ["@copy", "@progress done=1 total=2", "Copying…", "@error move.copy-failed", "apps-in-drive: copy failed"],
      status: 1)
    #expect(error.details == "move.copy-failed\nCopying…\napps-in-drive: copy failed")
  }

  @Test func namesTheAppInTheSentence() {
    let error = EngineError(stderr: ["@error launch.gone name=goland", "apps-in-drive: \"goland\" is not on the drive"], status: 1)
    #expect(error.text(app: "GoLand") == "GoLand is no longer on the drive. It may have been removed from another Mac.")
  }

  @Test func givesTheNumbersTheEngineSent() {
    let error = EngineError(stderr: ["@error check.failed name=goland bad=3"], status: 1)
    #expect(error.text(app: "GoLand").contains("3 parts"))
  }

  @Test func aSentenceAboutAnAppNeedsTheAppName() {
    let error = EngineError(stderr: ["@error launch.gone name=goland", "apps-in-drive: \"goland\" is not on the drive"], status: 1)
    #expect(error.errorDescription == "\"goland\" is not on the drive")
  }

  @Test func aSentenceAboutTheDriveNeedsNoAppName() {
    let error = EngineError(stderr: ["@error drive.unreachable", "apps-in-drive: could not mount the drive"], status: 1)
    #expect(error.errorDescription?.hasPrefix("The drive does not answer") == true)
  }

  @Test func everyCodeTheEngineSendsHasASentence() throws {
    let engine = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("bin/apps-in-drive")
    let text = try String(contentsOf: engine, encoding: .utf8)
    let regex = try NSRegularExpression(pattern: #"(?:\bfail |@error )([a-z]+\.[a-z-]+)"#)
    let codes = Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
      Range($0.range(at: 1), in: text).map { String(text[$0]) }
    })
    #expect(codes.count >= 20)
    for code in codes {
      let error = EngineError(stderr: ["@error \(code) name=goland bad=2 step=open"], status: 1)
      #expect(EngineMessage.text(for: error, app: "GoLand") != nil, "\(code)")
    }
  }

  @Test func theProcessFailureCarriesTheCode() async throws {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("engine-error-\(UUID().uuidString).sh")
    try "printf '@error drive.busy\\n' >&2\nprintf 'apps-in-drive: busy\\n' >&2\nexit 1\n"
      .write(to: script, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: script) }
    let engine = AppsInDriveEngine(script: script, environment: { [:] })
    await #expect {
      _ = try await engine.output([])
    } throws: { error in
      (error as? EngineError)?.code == "drive.busy" && (error as? EngineError)?.message == "busy"
    }
  }
}

@Suite struct ProblemActionTests {
  @Test func aDriveThatDoesNotAnswerOffersToTryAgainAndItsSettings() {
    #expect(EngineMessage.actions(for: "drive.unreachable") == [.tryAgain, .driveSettings])
  }

  @Test func anImageThatDoesNotOpenOffersACheck() {
    #expect(EngineMessage.actions(for: "launch.image-not-opened") == [.checkImage])
    #expect(EngineMessage.actions(for: "launch.open-failed") == [.tryAgain, .checkImage])
    #expect(EngineMessage.actions(for: "launch.app-missing") == [.fullCheck])
    #expect(EngineMessage.actions(for: "check.no-checksums") == [.fullCheck])
  }

  @Test func aListOutOfDateOffersARefresh() {
    for code in ["launch.gone", "move.source-gone"] {
      #expect(EngineMessage.actions(for: code) == [.refreshList], "\(code)")
    }
  }

  @Test func aMissingRcloneOffersItsInstallCommand() {
    #expect(EngineMessage.actions(for: "setup.rclone-missing") == [.copyInstallCommand, .tryAgain])
  }

  @Test func aMigrationLeftHalfWayOffersToFinishIt() {
    #expect(EngineMessage.actions(for: "legacy.migrate-blocked") == [.finishMigration])
    #expect(ProblemAction.finishMigration.title == "Finish")
  }

  @Test func passingFailuresOfferToTryAgain() {
    for code in ["drive.busy", "drive.lock-lost", "drive.stopping", "move.drive-unreachable"] {
      #expect(EngineMessage.actions(for: code) == [.tryAgain], "\(code)")
    }
  }

  @Test func withoutACodeOnlyRetryingIsOffered() {
    #expect(EngineMessage.actions(for: nil) == [.tryAgain])
  }

  @Test func aMoveLeftBehindOffersToRemoveItAndMoveAgain() {
    #expect(EngineMessage.actions(for: "move.leftover") == [.removeAndMove])
    #expect(ProblemAction.removeAndMove.title == "Remove and move")
  }

  @Test func saysHowMuchAnEarlierMoveLeftBehind() {
    let error = EngineError(stderr: ["@error move.leftover name=goland bytes=6200000000"], status: 1)
    #expect(error.text(app: "GoLand")
      == "An earlier move of GoLand did not finish and left \(Bytes.text(6_200_000_000)) of temporary files on this Mac. Remove them to move it again.")
  }

  @Test func aCopyThatStoppedOffersToRemoveItAndMoveAgain() {
    for code in ["move.copy-different", "move.copy-signature"] {
      #expect(EngineMessage.actions(for: code) == [.removeAndMove], "\(code)")
      #expect(EngineMessage.retryRemovesLeftover(code), "\(code)")
    }
    #expect(EngineMessage.retryRemovesLeftover("move.copy-failed"))
    #expect(EngineMessage.retryRemovesLeftover("move.leftover"))
    #expect(!EngineMessage.retryRemovesLeftover("move.upload-interrupted"))
    #expect(!EngineMessage.retryRemovesLeftover(nil))
  }

  @Test func anImageStillInUseOffersToTryAgain() {
    #expect(EngineMessage.actions(for: "eject.still-used") == [.tryAgain])
  }

  @Test func aLauncherNotSetAfterAMoveOffersToChooseIt() {
    #expect(EngineMessage.actions(for: AppProblem.launcherNotSet) == [.chooseLauncher])
    #expect(ProblemAction.chooseLauncher.title == "Choose the launcher…")
  }

  @Test func anUninstallThatFailedOffersToTryAgainAndShowTheApp() {
    for code in [AppProblem.trashFailed, AppProblem.linkFailed] {
      #expect(EngineMessage.actions(for: code) == [.tryAgain, .showInFinder], "\(code)")
    }
    #expect(ProblemAction.showInFinder.title == "Show in Finder")
  }

  @Test func eachActionHasATitle() {
    #expect(ProblemAction.tryAgain.title == "Try again")
    #expect(ProblemAction.copyInstallCommand.title == "Copy the install command")
  }
}

@Suite struct ProblemToneTests {
  @Test func whatWillPassOrNeedsAStepIsAWarning() {
    for code in [
      "drive.busy", "drive.stopping", "move.leftover", "move.not-listed-yet", "check.no-checksums", "eject.still-used",
      "legacy.migrate-blocked", AppProblem.launcherNotSet, AppProblem.linkFailed,
    ] {
      #expect(EngineMessage.tone(for: code) == .attention, "\(code)")
    }
  }

  @Test func whatFailedIsAnError() {
    for code in ["drive.unreachable", "move.copy-failed", "check.failed", AppProblem.trashFailed, EngineError.unexpected] {
      #expect(EngineMessage.tone(for: code) == .failure, "\(code)")
    }
    #expect(EngineMessage.tone(for: nil) == .failure)
  }
}

@Suite struct LockAndChangesMessageTests {
  @Test func aLockNamesTheMacThatHoldsIt() {
    let error = EngineError(stderr: ["@error lock.held name=goland host=Studio%20Mac"], status: 1)
    #expect(error.text(app: "GoLand") == "Studio Mac is writing GoLand right now. Try again once it is done there.")
  }

  @Test func aFailedCheckAfterAChangeAsksForAFullCheck() {
    #expect(EngineMessage.actions(for: "update.check-failed") == [.fullCheck])
    #expect(EngineMessage.actions(for: "rollback.check-failed") == [.fullCheck])
  }

  @Test func aLockOfAnotherMacOffersToTryAgain() {
    #expect(EngineMessage.actions(for: "lock.held") == [.tryAgain])
    #expect(EngineMessage.actions(for: "lock.lost") == [.tryAgain])
  }
}
