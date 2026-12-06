import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct WaitingForAppTests {
  @Test func readsTheAppTheEngineWaitsFor() {
    #expect(WaitingForApp(line: "@waiting app=Riot%20Client")?.other == "Riot Client")
  }

  @Test func ignoresOtherLines() {
    #expect(WaitingForApp(line: "@open") == nil)
    #expect(WaitingForApp(line: "Waiting for Riot Client to quit…") == nil)
    #expect(WaitingForApp(line: "@waiting app=") == nil)
  }

  @Test func saysWhatToQuit() {
    let waiting = WaitingForApp(line: "@waiting app=Riot%20Client")
    #expect(waiting?.label == "Waiting for Riot Client to quit")
    #expect(waiting?.detail(app: "League of Legends") == "Riot Client still uses the files of League of Legends. Quit it to finish.")
  }

  @Test func notifiesWhatToQuit() {
    let note = WaitingForApp(line: "@waiting app=Riot%20Client")?.notification(app: "League of Legends")
    #expect(note?.title == "Quit Riot Client so League of Legends can finish")
    #expect(note?.body == "League of Legends goes on as soon as Riot Client quits.")
  }
}
