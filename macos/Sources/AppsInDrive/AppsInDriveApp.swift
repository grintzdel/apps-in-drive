import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

@main
struct AppsInDriveApp: App {
  @State private var drive = DriveStore()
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
      MenuBarContent(drive: drive, nav: nav)
    } label: {
      MenuBarLabel(drive: drive)
    }
  }
}
