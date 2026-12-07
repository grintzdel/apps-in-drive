import AppsInDriveCore
import Foundation
import Testing
@testable import AppsInDriveUI

@Suite struct StepProgressModelTests {
  func progress(_ lines: [String]) -> MoveProgress {
    var progress = MoveProgress()
    let start = Date(timeIntervalSince1970: 0)
    for (i, line) in lines.enumerated() { progress.read(line, at: start.addingTimeInterval(Double(i) * 10)) }
    return progress
  }

  @Test func namesTheAppAndTheStep() {
    let model = StepProgressModel(progress: progress(["@copy", "@check", "@upload"]), appName: "GoLand")
    #expect(model.title == "Moving GoLand to the drive")
    #expect(model.stepLine == "Step 3 of 4 · Uploading to the drive")
  }

  @Test func marksStepsDoneCurrentAndLater() {
    let model = StepProgressModel(progress: progress(["@check"]), appName: "GoLand")
    #expect(model.steps.map(\.state) == [.done, .current, .later, .later])
    #expect(model.steps.map(\.title) == MoveProgress.Step.allCases.map(\.title))
  }

  @Test func aStoppedMoveMarksTheStepItStoppedAt() {
    let model = StepProgressModel(progress: progress(["@upload"]), appName: "Xcode", stopped: true)
    #expect(model.steps.map(\.state) == [.done, .done, .stopped, .later])
    #expect(model.title == "Moving Xcode stopped")
  }

  @Test func givesNumbersOnlyWhenTheStepReportsThem() {
    let checking = StepProgressModel(progress: progress(["@check"]), appName: "GoLand")
    #expect(checking.fraction == nil)
    #expect(checking.numbers == nil)
    let uploading = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m"]), appName: "GoLand")
    #expect(uploading.fraction == 0.25)
    #expect(uploading.numbers?.hasPrefix("\(Bytes.text(1 << 30)) of \(Bytes.text(4 << 30)) · ") == true)
  }

  @Test func anUploadWaitingForTheDriveEndsItsNumbersAtTheSizesAndMarksItsStepPaused() {
    let model = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m"]),
      appName: "GoLand", pause: .unreachable)
    #expect(model.numbers == "\(Bytes.text(1 << 30)) of \(Bytes.text(4 << 30))")
    #expect(model.steps.map(\.state) == [.done, .done, .paused, .later])
    #expect(model.pausedSymbol == "pause.circle")
    #expect(model.pausedTone == .warning)
  }

  @Test func anUploadWaitingForTheNetworkShowsTheOfflineSymbolOnItsStep() {
    let model = StepProgressModel(progress: progress(["@upload"]), appName: "GoLand", pause: .offline)
    #expect(model.steps[2].state == .paused)
    #expect(model.pausedSymbol == "wifi.slash")
    #expect(model.pausedTone == .warning)
  }

  @Test func anUploadPausedByTheUserGivesNoTimeLeftAndMarksItsStepPaused() {
    let model = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m"]),
      appName: "GoLand", paused: true)
    #expect(model.numbers == "\(Bytes.text(1 << 30)) of \(Bytes.text(4 << 30))")
    #expect(model.steps.map(\.state) == [.done, .done, .paused, .later])
    #expect(model.pausedSymbol == "pause.circle")
    #expect(model.pausedTone == .inkMuted)
    #expect(model.steps[2].accessibilityLabel == "Uploading to the drive, paused")
  }

  @Test func aRunningUploadKeepsItsSpinnerAndTimeLeft() {
    let model = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m"]),
      appName: "GoLand")
    #expect(model.steps[2].state == .current)
    #expect(model.numbers?.hasPrefix("\(Bytes.text(1 << 30)) of \(Bytes.text(4 << 30)) · ") == true)
  }

  @Test func readsEachStepWithItsStateForVoiceOver() {
    let model = StepProgressModel(progress: progress(["@check"]), appName: "GoLand")
    #expect(model.steps.map(\.accessibilityLabel) == [
      "Copying the app into an image, done", "Checking the copy, in progress",
      "Uploading to the drive, not started", "Checking the image on the drive, not started",
    ])
  }

  @Test func aMoveBetweenDrivesNamesBothDrives() {
    var move = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    move.read("@check")
    let model = StepProgressModel(move: move)
    #expect(model.title == "Moving GoLand to Work NAS")
    #expect(model.stepLine == "Step 2 of 4 · Checking the copy on Work NAS")
    #expect(model.steps.map(\.state) == [.done, .current, .later, .later])
    #expect(model.steps.last?.accessibilityLabel == "Removing the copy on R2 personal, not started")
  }

  @Test func aStoppedMoveBetweenDrivesSaysSo() {
    var move = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    move.read("@copy")
    move.read("2026/12/04 14:00:00 NOTICE: 1 GiB / 4 GiB, 25%, 40 MiB/s, ETA 1m")
    let model = StepProgressModel(move: move, stopped: true)
    #expect(model.title == "Moving GoLand stopped")
    #expect(model.steps.first?.state == .stopped)
    #expect(model.fraction == nil)
    let running = StepProgressModel(move: move)
    #expect(running.fraction == 0.25)
  }

  @Test func aCopyBetweenDrivesGivesItsSizesAndTheTimeLeftOfTheWholeMove() {
    var move = DriveMoveProgress(appName: "GoLand", from: "R2 personal", to: "Work NAS")
    let start = Date(timeIntervalSince1970: 0)
    move.read("@copy", at: start)
    #expect(StepProgressModel(move: move).numbers == nil)
    move.read("2026/12/04 14:00:00 NOTICE: 0 B / 4 GiB, 0%, 0 B/s, ETA -", at: start)
    move.read("2026/12/04 14:00:10 NOTICE: 1 GiB / 4 GiB, 25%, 100 MiB/s, ETA 30s", at: start.addingTimeInterval(10))
    #expect(StepProgressModel(move: move).numbers
      == "\(Bytes.text(1 << 30)) of \(Bytes.text(4 << 30)) · \(TimeLeft.text(seconds: 30 + CheckTime.onTheDrive(bytes: 4 << 30)))")
    move.read("@check")
    #expect(StepProgressModel(move: move).numbers == TimeLeft.text(seconds: CheckTime.onTheDrive(bytes: 4 << 30)))
    move.read("@switch")
    #expect(StepProgressModel(move: move).numbers == nil)
  }

  @Test func announcesANewStepWithTheAppAndTheStep() {
    let checking = StepProgressModel(progress: progress(["@check"]), appName: "GoLand")
    let uploading = StepProgressModel(progress: progress(["@check", "@upload"]), appName: "GoLand")
    #expect(uploading.announcement(after: checking) == "Moving GoLand to the drive, Step 3 of 4, Uploading to the drive")
  }

  @Test func staysQuietWhileTheSameStepMovesOn() {
    let quarter = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m"]), appName: "GoLand")
    let half = StepProgressModel(
      progress: progress(["@upload", "2026/12/04 03:00:10 NOTICE: Transferred:   2 GiB / 4 GiB, 50%, 10 MiB/s, ETA 3m"]), appName: "GoLand")
    #expect(half.announcement(after: quarter) == nil)
  }

  @Test func whileItChecksTheCopyAMoveGivesTheTimeLeftOfTheWholeMove() {
    var progress = MoveProgress(sizeBytes: 12_000_000_000, uploadSpeed: 24_000_000)
    progress.read("@check")
    let model = StepProgressModel(progress: progress, appName: "GoLand")
    #expect(model.numbers == TimeLeft.text(seconds: 24 + 500 + 8))
  }

  @Test func anUploadGivesItsSizesAndTheTimeLeftOfTheWholeMove() {
    var progress = MoveProgress(sizeBytes: 12_000_000_000, uploadSpeed: 24_000_000)
    progress.read("@upload")
    #expect(StepProgressModel(progress: progress, appName: "GoLand").numbers == TimeLeft.text(seconds: 500 + 8))
    progress.read("2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 10 GiB, 10%, 10 MiB/s, ETA 5m")
    #expect(StepProgressModel(progress: progress, appName: "GoLand").numbers
      == "\(Bytes.text(1 << 30)) of \(Bytes.text(10 << 30)) · \(TimeLeft.text(seconds: 403 + 8))")
  }

  @Test func announcesAStop() {
    let running = StepProgressModel(progress: progress(["@upload"]), appName: "Xcode")
    let stopped = StepProgressModel(progress: progress(["@upload"]), appName: "Xcode", stopped: true)
    #expect(stopped.announcement(after: running) == "Moving Xcode stopped, Step 3 of 4, Uploading to the drive")
  }
}

@Suite struct StorageGaugeModelTests {
  let gb: Int64 = 1 << 30

  @Test func showsUsedAgainstTheLimit() {
    let model = StorageGaugeModel(usedBytes: 19 * gb, limitBytes: 20 * gb, keptBytes: 5 * gb)
    #expect(model.value == "\(Bytes.text(19 * gb)) of \(Bytes.text(20 * gb))")
    #expect(model.keptDoNotFit == false)
    #expect(model.fraction == 0.95)
  }

  @Test func theCacheNoteExplainsWhatHappensWhenItIsFullWithoutSayingItIs() {
    let model = StorageGaugeModel(usedBytes: 20 * gb, limitBytes: 20 * gb, keptBytes: 0)
    #expect(model.keptDoNotFit == false)
    #expect(model.note == "When it is full, the cache makes room by removing what was read longest ago.")
  }

  @Test func warnsOnlyWhenKeptAppsNeedMoreThanTheLimit() {
    let model = StorageGaugeModel(usedBytes: 20 * gb, limitBytes: 20 * gb, keptBytes: 24 * gb)
    #expect(model.keptDoNotFit)
    #expect(model.note == "Apps kept whole need \(Bytes.text(24 * gb)), more than the limit.")
  }

  @Test func saysItIsReadingWhileTheSizeIsUnknown() {
    let model = StorageGaugeModel(usedBytes: nil, limitBytes: 20 * gb, keptBytes: 0)
    #expect(model.value == "—")
    #expect(model.fraction == nil)
    #expect(model.note == "Reading the cache…")
  }

  @Test func neverOverfillsTheBar() {
    #expect(StorageGaugeModel(usedBytes: 30 * gb, limitBytes: 20 * gb, keptBytes: 0).fraction == 1)
  }
}
