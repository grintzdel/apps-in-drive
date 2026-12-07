import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct ActivityLogTests {
  let now = Date(timeIntervalSince1970: 1_796_403_720)

  func task(_ title: String, _ outcome: FinishedTask.Outcome = .done, hoursAgo: Double = 0) -> FinishedTask {
    FinishedTask(
      appName: "GoLand", title: title, text: "", outcome: outcome,
      endedAt: now.addingTimeInterval(-hoursAgo * 3600), seconds: 180)
  }

  @Test func listsTheNewestFirst() {
    var log = ActivityLog()
    log.add(task("First"), now: now)
    log.add(task("Second"), now: now)
    #expect(log.finished.map(\.title) == ["Second", "First"])
  }

  @Test func keepsTheLastThirty() {
    var log = ActivityLog()
    for i in 1...32 { log.add(task("Task \(i)"), now: now) }
    #expect(log.finished.count == 30)
    #expect(log.finished.last?.title == "Task 3")
  }

  @Test func dropsWhatEndedMoreThanSevenDaysAgo() {
    var log = ActivityLog()
    log.add(task("Old", hoursAgo: 8 * 24), now: now)
    log.add(task("Recent", hoursAgo: 6 * 24), now: now)
    #expect(log.finished.map(\.title) == ["Recent"])
  }

  @Test func aFailureStaysUnseenUntilActivityIsOpened() {
    var log = ActivityLog()
    log.add(task("Done"), now: now)
    #expect(!log.hasUnseenFailure)
    log.add(task("Moving Blender stopped", .failed), now: now)
    #expect(log.hasUnseenFailure)
    log.markSeen()
    #expect(!log.hasUnseenFailure)
  }

  @Test func clearEmptiesTheList() {
    var log = ActivityLog()
    log.add(task("Failed", .failed), now: now)
    log.clear()
    #expect(log.finished.isEmpty && !log.hasUnseenFailure)
  }

  @Test func survivesARestart() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    var log = ActivityLog()
    log.add(task("Xcode is on the drive"), now: now)
    log.add(task("Moving Blender stopped", .failed), now: now)
    try log.save(to: file)
    let loaded = ActivityLog.load(from: file, now: now)
    #expect(loaded == log)
  }

  @Test func anUnreadableFileGivesAnEmptyList() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("not json".utf8).write(to: file)
    #expect(ActivityLog.load(from: file, now: now).finished.isEmpty)
  }
}

@Suite struct NotificationRuleTests {
  @Test func aTaskThatEndsNotifiesOnlyFromOneMinuteAndWhenAway() {
    #expect(NotificationRule.shouldNotify(.done, seconds: 60, inFront: false))
    #expect(!NotificationRule.shouldNotify(.done, seconds: 59, inFront: false))
    #expect(!NotificationRule.shouldNotify(.done, seconds: 600, inFront: true))
  }

  @Test func aFailureNotifiesWhateverItsLengthWhenAway() {
    #expect(NotificationRule.shouldNotify(.failed, seconds: 3, inFront: false))
    #expect(!NotificationRule.shouldNotify(.failed, seconds: 3, inFront: true))
  }

  @Test func aTaskStoppedByThePersonNeverNotifies() {
    #expect(!NotificationRule.shouldNotify(.stopped, seconds: 600, inFront: false))
  }

  @Test func aQuietTaskNeverNotifiesEvenWhenItFails() {
    #expect(!NotificationRule.shouldNotify(.failed, seconds: 600, inFront: false, quiet: true))
    #expect(!NotificationRule.shouldNotify(.done, seconds: 600, inFront: false, quiet: true))
  }
}

@Suite struct ActivityTimeTests {
  private let en = Locale(identifier: "en_US")

  @Test func saysHowLongATaskTook() {
    #expect(ActivityTime.took(.done, seconds: 20, locale: en) == "took under 1 min")
    #expect(ActivityTime.took(.done, seconds: 170, locale: en) == "took 3 min")
    #expect(ActivityTime.took(.done, seconds: 2 * 3600 + 160, locale: en) == "took 2 hr, 3 min")
  }

  @Test func aStoppedOrFailedTaskSaysAfter() {
    #expect(ActivityTime.took(.failed, seconds: 360, locale: en) == "after 6 min")
    #expect(ActivityTime.took(.stopped, seconds: 3600, locale: en) == "after 1 hr")
  }
}

@Suite struct LongTimeLeftTests {
  private let en = Locale(identifier: "en_US")

  @Test func estimatesFirst() { #expect(TimeLeft.long(seconds: nil, locale: en) == "Estimating…") }
  @Test func underFortyFiveSeconds() { #expect(TimeLeft.long(seconds: 44, locale: en) == "Less than a minute left") }
  @Test func aboutOneMinute() { #expect(TimeLeft.long(seconds: 80, locale: en) == "About 1 minute left") }
  @Test func toTheMinuteUnderTwenty() { #expect(TimeLeft.long(seconds: 12 * 60 + 40, locale: en) == "About 13 minutes left") }
  @Test func toFiveMinutesUnderAnHour() { #expect(TimeLeft.long(seconds: 33 * 60 + 12, locale: en) == "About 35 minutes left") }
  @Test func toTenMinutesAbove() { #expect(TimeLeft.long(seconds: 83 * 60, locale: en) == "About 1 hour, 20 minutes left") }
  @Test func wholeHours() { #expect(TimeLeft.long(seconds: 2 * 3600 + 100, locale: en) == "About 2 hours left") }
  @Test func moreThanTenHours() {
    #expect(TimeLeft.long(seconds: 11 * 3600, locale: en) == "More than 10 hours left")
    #expect(TimeLeft.text(seconds: 11 * 3600, locale: en) == "more than 10 h left")
  }
}

@Suite struct LaunchActivityTests {
  @Test func namesAFirstLaunch() {
    #expect(LaunchActivity.title(app: "League of Legends", label: "First launch on this Mac (macOS checks the whole app)")
      == "First launch of League of Legends")
    #expect(LaunchActivity.title(app: "GoLand", label: "Prefetching startup bands") == "Opening GoLand")
    #expect(LaunchActivity.title(app: "GoLand", label: nil) == "Opening GoLand")
  }

  @Test func showsTheEngineStepInTheAppLanguageInsteadOfTheEngineWords() {
    #expect(LaunchActivity.step("Prefetching what the app reads at launch") == "Downloading what the app reads before it opens")
    #expect(LaunchActivity.step("Prefetching startup bands") == "Downloading what the app reads before it opens")
    #expect(LaunchActivity.step("First launch on this Mac (macOS checks the whole app)") == "Downloading the whole app")
    #expect(LaunchActivity.step("Full download") == "Downloading the whole app")
    #expect(LaunchActivity.step("Reading the whole image") == "Downloading the whole app")
    #expect(LaunchActivity.step("Keeping the whole app on this Mac") == "Downloading the whole app to keep it on this Mac")
  }

  @Test func anEngineStepTheAppDoesNotKnowIsNeverShownInTheEngineWords() {
    #expect(LaunchActivity.step("Prefetching 12 bands from r2:apps-in-drive") == "Downloading the app")
    #expect(LaunchActivity.step(nil) == "Downloading what the app reads before it opens")
  }

  @Test func saysWhatAFirstLaunchLeftOnThisMac() {
    let end = LaunchActivity.finished(app: "League of Legends", label: "First launch on this Mac (macOS checks the whole app)", bytes: 39_500_000_000)
    #expect(end.title == "League of Legends is ready")
    #expect(end.text == "Its first launch on this Mac is done and it is open.")
  }

  @Test func saysWhatAnotherLaunchDownloaded() {
    let end = LaunchActivity.finished(app: "GoLand", label: "Prefetching startup bands", bytes: 300_000_000)
    #expect(end.title == "GoLand is open")
    #expect(end.text == "What it reads first is on this Mac (\(Bytes.text(300_000_000))).")
  }

  @Test func aLaunchCanStopOnlyWhileItDownloads() {
    var download = DownloadProgress()
    #expect(!LaunchActivity.canStop(nil))
    download.record(done: 0, total: 100)
    #expect(LaunchActivity.canStop(download))
    download.record(done: 100, total: 100)
    #expect(!LaunchActivity.canStop(download))
  }

  @Test func saysWhyALaunchCannotStop() {
    var download = DownloadProgress()
    download.record(done: 100, total: 100)
    #expect(LaunchActivity.whyItCannotStop(download) == "macOS checks the app and opens it: this step cannot stop.")
    #expect(LaunchActivity.whyItCannotStop(nil) == "The image is opening: this step cannot stop.")
  }

  @Test func saysWhatAStoppedLaunchLeft() {
    let end = LaunchActivity.stopped(app: "League of Legends", label: "First launch on this Mac (macOS checks the whole app)")
    #expect(end.title == "First launch of League of Legends stopped")
    #expect(end.text == "What is downloaded stays on this Mac. Open it again to go on from there.")
    #expect(LaunchActivity.stopped(app: "GoLand", label: nil).title == "Opening GoLand stopped")
  }

  @Test func asksBeforeAStop() {
    #expect(LaunchActivity.stopQuestion(app: "League of Legends", label: "First launch on this Mac (macOS checks the whole app)")
      == "Stop the first launch of League of Legends? What is downloaded stays on this Mac. Open it again to go on from there.")
    #expect(LaunchActivity.stopQuestion(app: "GoLand", label: nil)
      == "Stop opening GoLand? What is downloaded stays on this Mac. Open it again to go on from there.")
  }

  @Test func theToolbarShowsTheShortTimeLeft() {
    #expect(ActivityButtonText.text(seconds: 33 * 60, running: true, locale: Locale(identifier: "en_US")) == "about 35 min")
    #expect(ActivityButtonText.text(seconds: nil, running: true) == "estimating…")
    #expect(ActivityButtonText.text(seconds: nil, running: false) == "Activity")
  }
}

@Suite struct TransferSpeedTests {
  @Test func measuresTheSpeedOverTheLastSamples() {
    var progress = DownloadProgress()
    let start = Date(timeIntervalSince1970: 1_000_000)
    progress.record(done: 0, total: 1_000_000_000, at: start)
    progress.record(done: 180_000_000, total: 1_000_000_000, at: start.addingTimeInterval(10))
    #expect(progress.bytesPerSecond == 18_000_000)
    #expect(DownloadProgress().bytesPerSecond == nil)
  }

  @Test func writesTheSpeedWithOneDecimal() {
    #expect(TransferSpeed.text(bytesPerSecond: 18_340_000, locale: Locale(identifier: "en_US")) == "18.3 MB/s")
  }

  @Test func writesTheSpeedWithTheDecimalSeparatorOfTheLanguage() {
    #expect(TransferSpeed.text(bytesPerSecond: 18_340_000, locale: Locale(identifier: "fr_FR")) == "18,3 MB/s")
  }
}

@Suite struct FinishedTaskShowTests {
  let ended = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func aDoneTaskAboutAnAppOnTheDriveCanBeShown() {
    let task = FinishedTask(appName: "GoLand", appID: "goland", title: "t", text: "", outcome: .done, endedAt: ended, seconds: 70)
    #expect(task.showsApp)
  }

  @Test func aTaskWithoutAnAppOrThatFailedIsNotShown() {
    #expect(!FinishedTask(appName: "GoLand", title: "t", text: "", outcome: .done, endedAt: ended, seconds: 70).showsApp)
    #expect(
      !FinishedTask(appName: "GoLand", appID: "goland", title: "t", text: "", outcome: .failed, endedAt: ended, seconds: 70)
        .showsApp)
  }

  @Test func aLogSavedBeforeAppIDsStillLoads() throws {
    let json = #"{"finished":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","appName":"GoLand","title":"t","text":"","outcome":"done","endedAt":"2026-12-04T10:00:00Z","seconds":70}],"hasUnseenFailure":false}"#
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID().uuidString).json")
    try json.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    let log = ActivityLog.load(from: url, now: Date(timeIntervalSince1970: 1_796_378_400))
    #expect(log.finished.first?.appName == "GoLand")
    #expect(log.finished.first?.appID == nil)
  }
}

@Suite struct PauseNotificationTests {
  @Test func waitsTwoMinutesBeforeSayingATransferIsPaused() {
    #expect(TransferPause.notifyAfterSeconds == 120)
  }

  @Test func namesThePausedTaskAndSaysItGoesOnByItself() {
    let note = TransferPause.unreachable.notification(task: "Moving Xcode")
    #expect(note.title == "Moving Xcode is paused")
    #expect(note.body == "The drive does not answer. It goes on by itself once it answers.")
  }

  @Test func saysWhenThisMacIsOffline() {
    let note = TransferPause.offline.notification(task: "First launch of League of Legends")
    #expect(note.title == "First launch of League of Legends is paused")
    #expect(note.body == "This Mac is offline. It goes on by itself once the network is back.")
  }
}

@Suite struct ShortTaskTests {
  let start = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func aTaskShowsOnlyOnceItHasRunForTwoSeconds() {
    #expect(!ShortTask.showsWhileRunning(startedAt: start, now: start.addingTimeInterval(1.9)))
    #expect(ShortTask.showsWhileRunning(startedAt: start, now: start.addingTimeInterval(2)))
  }
}

@Suite struct DownloadNumbersTests {
  private func download() -> DownloadProgress {
    var progress = DownloadProgress()
    let start = Date(timeIntervalSince1970: 1_000_000)
    progress.record(done: 0, total: 4 << 30, at: start)
    progress.record(done: 1 << 30, total: 4 << 30, at: start.addingTimeInterval(60))
    return progress
  }

  @Test func aRunningDownloadEndsWithItsTimeLeft() {
    let progress = download()
    #expect(
      DownloadNumbers.line(progress, secondsLeft: 600, pause: nil)
        == "\(Bytes.text(kb: 1 << 20)) of \(Bytes.text(kb: 4 << 20)) · \(TimeLeft.text(seconds: 600))")
  }

  @Test func aPausedDownloadEndsAtTheSizesAndLeavesTheReasonToThePauseLine() {
    #expect(DownloadNumbers.line(download(), secondsLeft: 600, pause: .unreachable) == "\(Bytes.text(kb: 1 << 20)) of \(Bytes.text(kb: 4 << 20))")
    #expect(DownloadNumbers.line(download(), secondsLeft: 600, pause: .offline) == "\(Bytes.text(kb: 1 << 20)) of \(Bytes.text(kb: 4 << 20))")
  }
}
