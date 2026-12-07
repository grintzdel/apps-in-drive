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

  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let items = drive.menuBarMenu.dockItems
    return items.isEmpty ? nil : dockMenu(items)
  }

  private func dockMenu(_ items: [DockMenuItem]) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      let entry = NSMenuItem(title: item.title, action: #selector(openFromDock(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = item.appName
      entry.subtitle = item.subtitle
      entry.isEnabled = item.isEnabled
      if let app = drive.apps.first(where: { $0.name == item.appName }), let icon = drive.icon(for: app) {
        entry.image = MenuBarContent.small(icon)
      }
      if !item.submenu.isEmpty {
        entry.action = nil
        entry.submenu = dockMenu(item.submenu)
      }
      menu.addItem(entry)
    }
    return menu
  }

  @objc private func openFromDock(_ sender: NSMenuItem) {
    guard let name = sender.representedObject as? String, let app = drive.apps.first(where: { $0.name == name }) else { return }
    drive.launch(app)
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
