import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct CheckActivityTests {
  @Test(arguments: [["verify", "lol"], ["verify", "lol", "--deep"], ["verify", "lol", "--deep", "--against", "/Applications/X.app"]])
  func aCheckCanStop(arguments: [String]) {
    #expect(CheckActivity.canStop(arguments: arguments))
  }

  @Test(arguments: [["keep-changes", "lol"], ["rollback", "lol"], ["set", "lol", "cache", "all"], ["evict", "lol"]])
  func whatWritesCannotStop(arguments: [String]) {
    #expect(!CheckActivity.canStop(arguments: arguments))
  }

  @Test func aStoppedFullCheckSaysTheDownloadStays() {
    let end = CheckActivity.stopped(app: "GoLand", arguments: ["verify", "goland", "--deep"])
    #expect(end.title == "Full check of GoLand stopped")
    #expect(end.text.contains("downloaded stays"))
  }

  @Test func aStoppedCheckSaysNothingChanged() {
    let end = CheckActivity.stopped(app: "GoLand", arguments: ["verify", "goland"])
    #expect(end.title == "Check of GoLand stopped")
    #expect(end.text.contains("Nothing changed"))
  }
}

@Suite struct NotificationActionsTests {
  @Test func aFailureThatCanBeRetriedOffersOnlyTryAgain() {
    let category = NotificationActions.category(outcome: .failed, hasApp: true, canRetry: true)
    #expect(category?.actions == [.tryAgain])
  }

  @Test func everyNotificationHasAtMostOneButton() {
    #expect(NotificationActions.all.allSatisfy { $0.actions.count <= 1 })
  }

  @Test func aTaskThatNeedsYouOffersShow() {
    #expect(NotificationActions.needsYou.actions == [.show])
  }

  @Test func aFailureWithoutRetryOffersShow() {
    #expect(NotificationActions.category(outcome: .failed, hasApp: true, canRetry: false)?.actions == [.show])
  }

  @Test func aTaskDoneOnAnAppOffersShow() {
    #expect(NotificationActions.category(outcome: .done, hasApp: true, canRetry: false)?.actions == [.show])
  }

  @Test func withNothingToOfferThereIsNoCategory() {
    #expect(NotificationActions.category(outcome: .done, hasApp: false, canRetry: false) == nil)
    #expect(NotificationActions.category(outcome: .failed, hasApp: false, canRetry: false) == nil)
  }

  @Test func everyCategoryIsRegistered() {
    let registered = Set(NotificationActions.all.map(\.id))
    for outcome in [FinishedTask.Outcome.done, .failed] {
      for hasApp in [true, false] {
        for canRetry in [true, false] {
          if let category = NotificationActions.category(outcome: outcome, hasApp: hasApp, canRetry: canRetry) {
            #expect(registered.contains(category.id))
          }
        }
      }
    }
  }

  @Test func readsTheActionBackFromItsIdentifier() {
    #expect(NotificationAction(rawValue: NotificationAction.tryAgain.rawValue) == .tryAgain)
  }
}

@Suite struct FinishedTaskAgainTests {
  @Test func aLogWrittenBeforeAgainTitlesStillLoads() throws {
    let json = #"""
      {"finished":[{"id":"8F2C6B1E-3D4A-4F5B-9C7D-1E2F3A4B5C6D","appName":"lol","title":"Opening stopped","text":"",
      "outcome":"stopped","endedAt":"2026-12-01T10:00:00Z","seconds":3}],"hasUnseenFailure":false}
      """#
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let log = try decoder.decode(ActivityLog.self, from: Data(json.utf8))
    #expect(log.finished.count == 1)
    #expect(log.finished.first?.againTitle == nil)
  }
}
