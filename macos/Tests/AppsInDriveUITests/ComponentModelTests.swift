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
}

@Suite struct StorageGaugeModelTests {
  let gb: Int64 = 1 << 30

  @Test func showsUsedAgainstTheLimit() {
    let model = StorageGaugeModel(usedBytes: 19 * gb, limitBytes: 20 * gb, keptBytes: 5 * gb)
    #expect(model.value == "\(Bytes.text(19 * gb)) of \(Bytes.text(20 * gb))")
    #expect(model.keptDoNotFit == false)
    #expect(model.fraction == 0.95)
  }

  @Test func aFullCacheIsNormal() {
    let model = StorageGaugeModel(usedBytes: 20 * gb, limitBytes: 20 * gb, keptBytes: 0)
    #expect(model.keptDoNotFit == false)
    #expect(model.note == "Full is normal: the cache makes room by removing what was read longest ago.")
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
