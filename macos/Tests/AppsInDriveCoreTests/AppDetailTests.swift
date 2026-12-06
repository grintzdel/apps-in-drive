import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct SessionHistoryTests {
  let history = """
    2026-11-30T20:15:00Z\tnormal\t1.2\t114.0\t6000.0\t2202009
    2026-12-02T07:30:00Z\tprefetch\t\t\t220.0\t1887436
    2026-12-03T19:31:00Z\tnormal\t0.9\t31.0\t7500.0\t671088
    garbage
    2026-12-04T17:02:00Z\tfirst\t1.0\t25.4\t4320.0\t
    """

  @Test func readsTheHistoryNewestFirst() {
    let sessions = SessionHistory.parse(history)
    #expect(sessions.map(\.kind) == [.first, .normal, .prefetch, .normal])
    #expect(sessions[0].start == Date(timeIntervalSince1970: 1_796_403_720))
    #expect(sessions[0].launchSeconds == 25.4)
    #expect(sessions[0].downloadedKB == 0)
    #expect(sessions[2].launchSeconds == nil)
    #expect(sessions[2].durationSeconds == 220)
  }

  @Test func summarizesLaunchesAndDownloads() {
    let summary = SessionHistory.summary(SessionHistory.parse(history))
    #expect(summary.sessions == 3)
    #expect(summary.averageLaunchSeconds == (114.0 + 31.0 + 25.4) / 3)
    #expect(summary.downloadedKB == 2_202_009 + 1_887_436 + 671_088)
  }

  @Test func anEmptyHistoryHasNoAverage() {
    let summary = SessionHistory.summary([])
    #expect(summary.sessions == 0)
    #expect(summary.averageLaunchSeconds == nil)
  }

  @Test func kindsReadAsWords() {
    #expect(AppSession.Kind.first.title == "First launch")
    #expect(AppSession.Kind.normal.title == "Launch")
    #expect(AppSession.Kind.writable.title == "Update")
    #expect(AppSession.Kind.prefetch.title == "Download")
  }

  @Test func durationsReadInHoursMinutesOrSeconds() {
    let en = Locale(identifier: "en_US")
    #expect(SessionTime.text(seconds: 25.4, locale: en) == "25 sec")
    #expect(SessionTime.text(seconds: 220, locale: en) == "3 min, 40 sec")
    #expect(SessionTime.text(seconds: 4320, locale: en) == "1 hr, 12 min")
    #expect(SessionTime.text(seconds: 7505, locale: en) == "2 hr, 5 min")
  }

  @Test func durationsFollowTheLanguageOfTheLocale() {
    #expect(SessionTime.text(seconds: 4320, locale: Locale(identifier: "fr_FR")) == "1\u{202F}h et 12\u{00A0}min")
  }
}

@Suite struct DetailActionTests {
  func app(
    mounted: Bool = false, localKB: Int64 = 6_000_000, shadowKB: Int64 = 0, launcher: String? = "Riot Client",
    previousKB: Int64? = 1_200_000, lock: WriteLock? = nil
  ) -> DriveApp {
    DriveApp(
      name: "lol", appFile: "League of Legends.app", version: "25.23", driveKB: 39_000_000, localKB: localKB,
      shadowKB: shadowKB, isMounted: mounted, link: nil, launcher: launcher, bundleID: "com.riotgames.lol",
      writeLock: lock, previousVersionKB: previousKB)
  }

  let otherMac = WriteLock(holder: "Mac Studio", since: "21:40", state: .otherMac)

  @Test func everythingRunsOnAQuietApp() {
    let a = app(shadowKB: 73_000)
    for action in DetailAction.allCases {
      #expect(action.blocker(a) == nil, "\(action)")
    }
  }

  @Test func anOpenAppMustBeQuitWithItsLauncherFirst() {
    let a = app(mounted: true, shadowKB: 73_000)
    let quit = "Quit League of Legends and Riot Client first."
    #expect(DetailAction.freeUp.blocker(a) == quit)
    #expect(DetailAction.keepChanges.blocker(a) == quit)
    #expect(DetailAction.update.blocker(a) == quit)
    #expect(DetailAction.rollback.blocker(a) == quit)
    #expect(DetailAction.remove.blocker(a) == quit)
    #expect(DetailAction.check.blocker(a) == nil)
    #expect(DetailAction.chooseLauncher.blocker(a) == nil)
  }

  @Test func withoutALauncherOnlyTheAppIsNamed() {
    #expect(DetailAction.update.blocker(app(mounted: true, launcher: nil)) == "Quit League of Legends first.")
  }

  @Test func writingActionsWaitForAnotherMac() {
    let a = app(shadowKB: 73_000, lock: otherMac)
    let wait = "Mac Studio is writing it. This waits until it is done."
    #expect(DetailAction.keepChanges.blocker(a) == wait)
    #expect(DetailAction.update.blocker(a) == wait)
    #expect(DetailAction.rollback.blocker(a) == wait)
    #expect(DetailAction.remove.blocker(a) == wait)
    #expect(DetailAction.check.blocker(a) == wait)
    #expect(DetailAction.chooseLauncher.blocker(a) == wait)
    #expect(DetailAction.freeUp.blocker(a) == nil)
  }

  @Test func thisMacsOwnLockDoesNotBlock() {
    let a = app(lock: WriteLock(holder: "MacBook Pro", since: "21:40", state: .thisMac))
    #expect(DetailAction.update.blocker(a) == nil)
  }

  @Test func saysWhenThereIsNothingToDo() {
    let a = app(localKB: 0, previousKB: nil)
    #expect(DetailAction.freeUp.blocker(a) == "Nothing of it is on this Mac.")
    #expect(DetailAction.keepChanges.blocker(a) == "Nothing changed on this Mac.")
    #expect(DetailAction.rollback.blocker(a) == "No previous version is kept on the drive.")
  }
}
