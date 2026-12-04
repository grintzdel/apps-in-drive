import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

@main
struct AppsInDriveApp: App {
  @State private var drive = DriveStore()
  @State private var macApps = MacAppsStore()

  var body: some Scene {
    Window("Apps in Drive", id: "main") {
      ContentView(drive: drive, macApps: macApps)
        .frame(minWidth: 900, minHeight: 560)
    }
    .defaultSize(width: 1180, height: 760)
    .commands {
      CommandGroup(before: .windowList) {
        ActivityCommand(drive: drive)
      }
    }
    MenuBarExtra {
      MenuBarContent(
        apps: drive.apps,
        busy: Set(drive.activities.keys),
        onLaunch: drive.launch,
        onRefresh: { Task { await drive.refresh() } })
    } label: {
      Image(nsImage: MenuBarGlyph.image(drive.apps.contains(where: \.isMounted) ? .inUse : .idle))
    }
  }
}

struct ActivityCommand: View {
  let drive: DriveStore
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Button("Activity") {
      openWindow(id: "main")
      drive.showsActivity = true
    }
    .keyboardShortcut("a", modifiers: [.command, .option])
    Divider()
  }
}

struct MenuBarContent: View {
  let apps: [DriveApp]
  let busy: Set<String>
  let onLaunch: (DriveApp) -> Void
  let onRefresh: () -> Void
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    if apps.isEmpty {
      Text("No app on the drive")
    }
    ForEach(apps) { app in
      Button(busy.contains(app.name) ? "\(app.displayName) (working)" : "Launch \(app.displayName)") { onLaunch(app) }
        .disabled(busy.contains(app.name))
    }
    Divider()
    Button("Open Apps in Drive") {
      openWindow(id: "main")
      NSApp.activate()
    }
    Button("Refresh", action: onRefresh)
    Divider()
    Button("Quit Apps in Drive") { NSApp.terminate(nil) }
  }
}
