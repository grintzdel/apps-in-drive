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
}

@Suite struct ActivityTimeTests {
  @Test func saysHowLongATaskTook() {
    #expect(ActivityTime.took(.done, seconds: 20) == "took under 1 min")
    #expect(ActivityTime.took(.done, seconds: 170) == "took 3 min")
    #expect(ActivityTime.took(.done, seconds: 2 * 3600 + 160) == "took 2 h 3 min")
  }

  @Test func aStoppedOrFailedTaskSaysAfter() {
    #expect(ActivityTime.took(.failed, seconds: 360) == "after 6 min")
    #expect(ActivityTime.took(.stopped, seconds: 3600) == "after 1 h")
  }
}

@Suite struct LongTimeLeftTests {
  @Test func estimatesFirst() { #expect(TimeLeft.long(seconds: nil) == "Estimating…") }
  @Test func underFortyFiveSeconds() { #expect(TimeLeft.long(seconds: 44) == "Less than a minute left") }
  @Test func aboutOneMinute() { #expect(TimeLeft.long(seconds: 80) == "About 1 minute left") }
  @Test func toTheMinuteUnderTwenty() { #expect(TimeLeft.long(seconds: 12 * 60 + 40) == "About 13 minutes left") }
  @Test func toFiveMinutesUnderAnHour() { #expect(TimeLeft.long(seconds: 33 * 60 + 12) == "About 35 minutes left") }
  @Test func toTenMinutesAbove() { #expect(TimeLeft.long(seconds: 83 * 60) == "About 1 hour 20 minutes left") }
  @Test func wholeHours() { #expect(TimeLeft.long(seconds: 2 * 3600 + 100) == "About 2 hours left") }
  @Test func moreThanTenHours() {
    #expect(TimeLeft.long(seconds: 11 * 3600) == "More than 10 hours left")
    #expect(TimeLeft.text(seconds: 11 * 3600) == "more than 10 h left")
  }
}
