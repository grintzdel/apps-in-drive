import AppDriveCore
import AppKit
import SwiftUI

@main
struct AppDriveApp: App {
  @State private var drive = DriveStore()
  @State private var macApps = MacAppsStore()

  var body: some Scene {
    Window("AppDrive", id: "main") {
      ContentView(drive: drive, macApps: macApps)
        .frame(minWidth: 900, minHeight: 560)
    }
    .defaultSize(width: 1180, height: 760)
    MenuBarExtra("AppDrive", systemImage: "externaldrive.badge.icloud") {
      MenuBarContent(
        apps: drive.apps,
        busy: Set(drive.activities.keys),
        onLaunch: drive.launch,
        onRefresh: { Task { await drive.refresh() } })
    }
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
      Text("Aucune app sur le drive")
    }
    ForEach(apps) { app in
      Button(busy.contains(app.name) ? "\(app.displayName) (en cours)" : "Lancer \(app.displayName)") { onLaunch(app) }
        .disabled(busy.contains(app.name))
    }
    Divider()
    Button("Ouvrir AppDrive") {
      openWindow(id: "main")
      NSApp.activate()
    }
    Button("Actualiser", action: onRefresh)
    Divider()
    Button("Quitter AppDrive") { NSApp.terminate(nil) }
  }
}
