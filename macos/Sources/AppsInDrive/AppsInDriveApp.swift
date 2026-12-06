import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  let drive = DriveStore()
  private var quitsWhenDone = false

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let alert = QuitGuard.alert(for: drive.runningWrites) else { return .terminateNow }
    let panel = NSAlert()
    panel.messageText = alert.title
    panel.informativeText = alert.text
    panel.addButton(withTitle: String(localized: "Quit when done"))
    panel.addButton(withTitle: String(localized: "Cancel"))
    let now = panel.addButton(withTitle: String(localized: "Quit now"))
    now.hasDestructiveAction = true
    switch panel.runModal() {
    case .alertFirstButtonReturn:
      quitWhenDone()
      return .terminateCancel
    case .alertThirdButtonReturn:
      drive.stopWritesForQuit()
      return .terminateNow
    default:
      quitsWhenDone = false
      return .terminateCancel
    }
  }

  private func quitWhenDone() {
    quitsWhenDone = true
    drive.notice = String(localized: "Apps in Drive quits as soon as what it writes to the drive is done.")
    Task {
      while quitsWhenDone && !drive.runningWrites.isEmpty { try? await Task.sleep(for: .seconds(1)) }
      if quitsWhenDone { NSApp.terminate(nil) }
    }
  }
}

@main
struct AppsInDriveApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  private var drive: DriveStore { delegate.drive }
  @State private var macApps = MacAppsStore()
  @State private var nav = Navigation()

  var body: some Scene {
    Window("Apps in Drive", id: "main") {
      ContentView(drive: drive, macApps: macApps, nav: nav)
        .frame(minWidth: 900, minHeight: 560)
    }
    .defaultSize(width: 1180, height: 760)
    .commandsRemoved()
    .commands {
      AppsInDriveCommands(drive: drive, macApps: macApps, nav: nav)
    }
    MenuBarExtra {
      MenuBarContent(drive: drive, macApps: macApps, nav: nav)
    } label: {
      MenuBarLabel(drive: drive)
    }
  }
}
