import Foundation
import Testing

@testable import AppsInDriveCore

private func drive(_ id: String, _ name: String? = nil) -> DriveInfo {
  DriveInfo(id: id, provider: "rclone", location: "\(id):apps", cacheMax: "20G", isMounted: false, name: name)
}

@Suite struct DriveMoveProgressTests {
  private func progress(_ lines: [String]) -> DriveMoveProgress {
    var progress = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    for line in lines { progress.read(line) }
    return progress
  }

  @Test func startsWithTheCopy() {
    #expect(progress([]).step == .copy)
    #expect(progress([]).stepLine == "Step 1 of 4 · Copying to Work NAS")
  }

  @Test func followsTheEngineSteps() {
    #expect(progress(["@copy", "@check"]).step == .check)
    #expect(progress(["@switch"]).stepLine == "Step 3 of 4 · Switching GoLand to Work NAS")
    #expect(progress(["@remove"]).stepLine == "Step 4 of 4 · Removing the copy on R2 personal")
  }

  @Test func namesEveryStep() {
    let move = progress([])
    #expect(DriveMoveProgress.Step.allCases.map(move.title) == [
      "Copying to Work NAS", "Checking the copy on Work NAS", "Switching GoLand to Work NAS",
      "Removing the copy on R2 personal",
    ])
  }

  @Test func readsTheCopyFractionFromRclone() {
    let line = "2026/12/04 14:00:00 NOTICE: 1.2 GiB / 4 GiB, 30%, 40 MiB/s, ETA 1m"
    #expect(progress(["@copy", line]).fraction == 0.3)
    #expect(progress(["@copy", line, "@check"]).fraction == nil)
    #expect(progress(["@check", line]).fraction == nil)
  }

  @Test func readsTheCopiedBytesFromRclone() {
    let move = progress(["@copy", "2026/12/04 14:00:00 NOTICE: 1 GiB / 4 GiB, 25%, 40 MiB/s, ETA 1m"])
    #expect(move.transfer?.doneBytes == 1 << 30)
    #expect(move.transfer?.totalBytes == 4 << 30)
  }

  @Test func givesNoTimeLeftBeforeTheCopyHasAPace() {
    #expect(progress(["@copy"]).secondsLeft == nil)
  }

  @Test func theTimeLeftOfTheCopyCountsTheCheckOnTheOtherDrive() {
    #expect(copying().secondsLeft == 30 + CheckTime.onTheDrive(bytes: 4 << 30))
  }

  @Test func whileItChecksTheCopyOnlyTheCheckIsLeft() {
    var move = copying()
    move.read("@check")
    #expect(move.secondsLeft == CheckTime.onTheDrive(bytes: 4 << 30))
    #expect(move.transfer == nil)
  }

  @Test func givesNoTimeLeftOnceTheCopyIsChecked() {
    var move = copying()
    move.read("@switch")
    #expect(move.secondsLeft == nil)
  }

  private func copying() -> DriveMoveProgress {
    var move = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    let start = Date(timeIntervalSince1970: 0)
    move.read("@copy", at: start)
    move.read("2026/12/04 14:00:00 NOTICE: 0 B / 4 GiB, 0%, 0 B/s, ETA -", at: start)
    move.read("2026/12/04 14:00:10 NOTICE: 1 GiB / 4 GiB, 25%, 100 MiB/s, ETA 30s", at: start.addingTimeInterval(10))
    return move
  }

  @Test func ignoresStepsItDoesNotKnow() {
    #expect(progress(["@check", "@upload"]).step == .check)
  }
}

@Suite struct DriveMoveTargetTests {
  @Test func everyOtherDriveThatAnswersCanTakeTheApp() {
    let targets = DriveMove.targets(
      from: "main", drives: [drive("main"), drive("nas", "Work NAS"), drive("old", "Old NAS")], unreachable: ["old"])
    #expect(targets.map(\.drive.id) == ["nas", "old"])
    #expect(targets.map(\.reason) == [nil, "Does not answer"])
  }

  @Test func theDriveItIsOnIsNotATarget() {
    let targets = DriveMove.targets(from: "nas", drives: [drive("main"), drive("nas")], unreachable: [])
    #expect(targets.map(\.drive.id) == ["main"])
  }
}

@Suite struct DriveMoveBlockerTests {
  private let ready = [DriveMoveTarget(drive: drive("nas", "Work NAS"), reason: nil)]

  @Test func anAppAtRestWithAnotherDriveCanMove() {
    #expect(DriveMove.blocker(menuApp("GoLand"), targets: ready) == nil)
  }

  @Test func anOpenAppMustBeQuitFirst() {
    #expect(DriveMove.blocker(menuApp("GoLand", mounted: true), targets: ready) == "Quit GoLand first.")
  }

  @Test func changesOnThisMacMustGoToTheDriveFirst() {
    #expect(
      DriveMove.blocker(menuApp("GoLand", shadowKB: 2_000), targets: ready)
        == "Put this Mac's changes on the drive first, or roll them back.")
  }

  @Test func noOtherDriveThatAnswersBlocksTheMove() {
    let targets = [DriveMoveTarget(drive: drive("old"), reason: "Does not answer")]
    #expect(DriveMove.blocker(menuApp("GoLand"), targets: targets) == "No other drive answers.")
    #expect(DriveMove.blocker(menuApp("GoLand"), targets: []) == "No other drive answers.")
  }
}

@Suite struct DriveMoveFailureTests {
  @Test func aStopBeforeTheSwitchLeavesTheAppWhereItWas() {
    let failure = DriveMove.failure(at: .check, appName: "GoLand", from: "R2 personal", to: "Work NAS")
    #expect(failure.title == "Moving GoLand stopped")
    #expect(failure.text == "GoLand stays on R2 personal and opens from there as before.")
    #expect(failure.canDropCopy)
    #expect(failure.retryTitle == "Try again")
    #expect(failure.dropTitle == "Remove the copy on Work NAS")
  }

  @Test func aStopAfterTheSwitchLeavesOnlyTheOldCopy() {
    let failure = DriveMove.failure(at: .remove, appName: "GoLand", from: "R2 personal", to: "Work NAS")
    #expect(failure.title == "GoLand is on Work NAS")
    #expect(failure.text == "Its old copy on R2 personal could not be removed. Nothing is lost.")
    #expect(!failure.canDropCopy)
    #expect(failure.retryTitle == "Remove the old copy")
  }

  @Test func aStopAtTheSwitchIsFinishedByRunningTheMoveAgain() {
    let failure = DriveMove.failure(at: .switch, appName: "GoLand", from: "R2 personal", to: "Work NAS")
    #expect(!failure.canDropCopy)
    #expect(failure.retryTitle == "Try again")
  }

  @Test(arguments: [
    ("move.no-drive", "Work NAS is no longer set up on this Mac."),
    ("move.already-there", "GoLand is already on Work NAS."),
    ("move.exists-there", "Work NAS already holds an app with the same name. Remove it there first."),
    ("move.same-storage", "R2 personal and Work NAS use the same storage, so there is nothing to move."),
    ("move.drive-settings", "Work NAS has no usable settings. Fix them in Settings first."),
    ("move.unfinished", "An earlier move of GoLand to another drive did not finish. Try that move again, or remove its copy, first."),
    ("app.in-use", "GoLand is open. Quit it, then try again."),
  ])
  func aRefusedMoveSaysWhyItDidNotStart(code: String, text: String) {
    let failure = DriveMove.failure(at: .copy, appName: "GoLand", from: "R2 personal", to: "Work NAS", code: code)
    #expect(failure.title == "Moving GoLand did not start")
    #expect(failure.text == text)
    #expect(!failure.canDropCopy)
    #expect(failure.retryTitle == "Try again")
  }

  @Test func aCopyThatDoesNotMatchSaysSo() {
    let failure = DriveMove.failure(at: .check, appName: "GoLand", from: "R2 personal", to: "Work NAS", code: "move.copy-mismatch")
    #expect(failure.title == "Moving GoLand stopped")
    #expect(failure.text == "The copy on Work NAS does not match GoLand. GoLand stays on R2 personal and opens from there as before.")
    #expect(failure.canDropCopy)
  }

  @Test func anOtherCodeKeepsTheStepText() {
    let failure = DriveMove.failure(at: .copy, appName: "GoLand", from: "R2 personal", to: "Work NAS", code: "move.copy-stopped")
    #expect(failure.text == "GoLand stays on R2 personal and opens from there as before.")
    #expect(failure.canDropCopy)
  }
}

@Suite struct OtherDriveMenuTests {
  private func app(mounted: Bool = false) -> LibraryApp {
    LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand", mounted: mounted), place: .drive)
  }

  private func item(_ sections: [[AppMenuItem]]) -> AppMenuItem? {
    sections.joined().first { $0.action == .moveToOtherDrive }
  }

  @Test func withOneDriveTheItemIsHidden() {
    #expect(item(AppMenu.sections(for: app(), isBusy: false, moveBlocker: nil)) == nil)
  }

  @Test func comesRightAfterKeepTheWholeApp() {
    let checks = AppMenu.sections(for: app(), isBusy: false, moveBlocker: nil, otherDrive: .ready)[1].map(\.action)
    let keep = checks.firstIndex(of: .keepWhole)!
    #expect(checks[keep + 1] == .moveToOtherDrive)
    #expect(item(AppMenu.sections(for: app(), isBusy: false, moveBlocker: nil, otherDrive: .ready))?.isEnabled == true)
  }

  @Test func aBlockedMoveIsDisabledAndABusyAppToo() {
    #expect(
      item(AppMenu.sections(for: app(), isBusy: false, moveBlocker: nil, otherDrive: .blocked("No other drive answers.")))?
        .isEnabled == false)
    #expect(item(AppMenu.sections(for: app(), isBusy: true, moveBlocker: nil, otherDrive: .ready))?.isEnabled == false)
  }

  @Test func readsMoveToAnotherDrive() {
    #expect(
      item(AppMenu.sections(for: app(), isBusy: false, moveBlocker: nil, otherDrive: .ready))?.title
        == "Move to Another Drive…")
  }
}

@Suite struct DriveMoveMenuBarTests {
  @Test func describesAMoveBetweenDrives() {
    var move = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    move.read("@copy")
    move.read("2026/12/04 14:00:00 NOTICE: 1 GiB / 4 GiB, 25%, 40 MiB/s, ETA 1m")
    let task = MenuBarTask.relocating(key: "goland", progress: move)
    #expect(task.title == "Moving GoLand to Work NAS")
    #expect(task.subtitle == "Step 1 of 4 · 25%")
    #expect(task.fraction == 0.25)
  }
}

@Suite struct PackTargetTests {
  @Test func everyDriveCanTakeANewAppUnlessItDoesNotAnswer() {
    let targets = DriveMove.packTargets(drives: [drive("main"), drive("nas"), drive("old")], unreachable: ["old"])
    #expect(targets.map(\.drive.id) == ["main", "nas", "old"])
    #expect(targets.map(\.reason) == [nil, nil, "Does not answer"])
  }

  @Test func theMainDriveIsTheFirstChoice() {
    let targets = DriveMove.packTargets(drives: [drive("main"), drive("nas")], unreachable: [])
    #expect(DriveMove.firstChoice(targets) == "main")
  }

  @Test func whenTheMainDriveDoesNotAnswerTheNextOneIsChosen() {
    let targets = DriveMove.packTargets(drives: [drive("main"), drive("nas")], unreachable: ["main"])
    #expect(DriveMove.firstChoice(targets) == "nas")
    #expect(DriveMove.firstChoice(DriveMove.packTargets(drives: [drive("main")], unreachable: ["main"])) == nil)
  }
}

@Suite struct MoveJournalTests {
  @Test func readsAJournalLeftByTheEngine() {
    let journal = MoveJournal.parse("from=nas\nto=main\nstep=copy\npid=4242\n")
    #expect(journal == MoveJournal(from: "nas", to: "main", step: .copy, pid: 4242))
  }

  @Test func aJournalWithoutAPidHasStopped() {
    let journal = MoveJournal.parse("from=nas\nto=main\nstep=remove\n")
    #expect(journal?.pid == nil)
    #expect(journal?.hasStopped { _ in true } == true)
  }

  @Test func aJournalWhoseProcessIsGoneHasStopped() {
    let journal = MoveJournal(from: "nas", to: "main", step: .copy, pid: 4242)
    #expect(journal.hasStopped { _ in false })
    #expect(!journal.hasStopped { $0 == 4242 })
  }

  @Test(arguments: ["", "from=nas\nstep=copy\n", "from=nas\nto=main\nstep=dance\n"])
  func anIncompleteJournalIsIgnored(text: String) {
    #expect(MoveJournal.parse(text) == nil)
  }

  @Test func aStopBeforeTheSwitchOffersToTryAgainOrDropTheCopy() {
    let journal = MoveJournal(from: "nas", to: "main", step: .copy, pid: nil)
    let progress = journal.progress(appName: "Steam", from: "Studio NAS", to: "Cloudflare R2")
    #expect(progress.step == .copy)
    #expect(DriveMove.failure(at: progress.step, appName: "Steam", from: "Studio NAS", to: "Cloudflare R2").canDropCopy)
  }

  @Test func aStopAfterTheSwitchOffersToRemoveTheOldCopy() {
    let journal = MoveJournal(from: "nas", to: "main", step: .remove, pid: nil)
    let progress = journal.progress(appName: "Steam", from: "Studio NAS", to: "Cloudflare R2")
    #expect(progress.step == .remove)
    #expect(
      DriveMove.failure(at: progress.step, appName: "Steam", from: "Studio NAS", to: "Cloudflare R2").retryTitle
        == "Remove the old copy")
  }
}
