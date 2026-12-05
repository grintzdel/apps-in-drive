import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct LauncherOpenedTests {
  private func app(_ name: String, launcher: String?, mounted: Bool = false) -> DriveApp {
    DriveApp(
      name: name, appFile: "\(name).app", version: "1.0", driveKB: 1, localKB: 0, shadowKB: 0,
      isMounted: mounted, link: nil, launcher: launcher, bundleID: nil)
  }

  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: url.appendingPathComponent("Riot Client.app"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: url.appendingPathComponent("Client Riot.app"),
      withDestinationURL: url.appendingPathComponent("Riot Client.app"))
    return url
  }

  @Test func findsTheAppWhoseLauncherOpenedThroughItsLink() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let lol = app("lol", launcher: root.appendingPathComponent("Client Riot.app").path)
    let opened = LauncherOpened.apps(opened: root.appendingPathComponent("Riot Client.app"), in: [lol])
    #expect(opened.map(\.name) == ["lol"])
  }

  @Test func leavesAnAppAlreadyOpen() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let lol = app("lol", launcher: root.appendingPathComponent("Riot Client.app").path, mounted: true)
    #expect(LauncherOpened.apps(opened: root.appendingPathComponent("Riot Client.app"), in: [lol]).isEmpty)
  }

  @Test func leavesAppsWithoutThatLauncher() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let apps = [app("goland", launcher: nil), app("other", launcher: "/Applications/Steam.app")]
    #expect(LauncherOpened.apps(opened: root.appendingPathComponent("Riot Client.app"), in: apps).isEmpty)
  }

  @Test func ignoresATrailingSlash() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let lol = app("lol", launcher: root.appendingPathComponent("Riot Client.app").path + "/")
    #expect(LauncherOpened.apps(opened: root.appendingPathComponent("Riot Client.app"), in: [lol]).count == 1)
  }
}
