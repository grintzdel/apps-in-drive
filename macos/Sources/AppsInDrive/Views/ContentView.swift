import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

enum Pane: Hashable {
  case library, storage, settings
}

struct ContentView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  @State private var pane: Pane? = .library
  @State private var moving: InstalledApp?
  @State private var uninstalling: Uninstall?
  @State private var showsSetup = false

  var body: some View {
    Group {
      if showsSetup {
        SetupView(
          drive: drive, macApps: macApps,
          onLater: { leaveSetup(nil) },
          onDone: { leaveSetup($0) })
      } else {
        library
      }
    }
    .task {
      async let driveRead: Void = drive.refresh()
      async let macScan: Void = macApps.reload()
      _ = await (driveRead, macScan)
      if drive.hasNoDrive {
        showsSetup = !drive.setupPostponed
      } else if !drive.isConfigured {
        pane = .settings
      }
    }
  }

  private func leaveSetup(_ notice: String?) {
    if drive.hasNoDrive { drive.setupPostponed = true }
    drive.notice = notice
    pane = .library
    showsSetup = false
  }

  private var library: some View {
    NavigationSplitView {
      List(selection: $pane) {
        Label("Library", systemImage: "square.grid.2x2").tag(Pane.library)
          .badge(attentionCount)
        Label {
          HStack {
            Text("Storage")
            if cacheNearlyFull {
              Spacer()
              Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
                .accessibilityLabel("The cache is nearly full")
            }
          }
        } icon: {
          Image(systemName: "chart.pie")
        }
        .tag(Pane.storage)
        Label("Settings", systemImage: "gearshape").tag(Pane.settings)
      }
      .navigationSplitViewColumnWidth(210)
    } detail: {
      VStack(spacing: 0) {
        SummaryBar(
          providerLabel: drive.hasNoDrive ? "No drive yet" : drive.settings.provider.label,
          summary: drive.summary,
          driveKB: drive.driveKB,
          appCount: drive.apps.count,
          keptKB: drive.apps.filter(\.keepsWholeApp).reduce(0) { $0 + $1.driveKB })
        Divider()
        if drive.hasNoDrive {
          HStack(spacing: Spacing.m) {
            Image(systemName: "externaldrive").foregroundStyle(Palette.drive).accessibilityHidden(true)
            Text("No drive set up yet. Choose where your apps live, then move the first one. It takes about 10 minutes.")
              .lineLimit(2)
            Spacer(minLength: Spacing.s)
            Button("Set up the drive…") { showsSetup = true }.buttonStyle(.borderedProminent)
          }
          .padding(.vertical, Spacing.m)
          .padding(.horizontal, Spacing.l)
          .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.l))
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.m)
        }
        if let notice = drive.notice {
          Banner(.done, message: notice, onClose: { drive.notice = nil })
            .padding(.horizontal, Spacing.xl)
            .padding(.top, Spacing.m)
        }
        detail
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) { ActivityButton(store: drive) }
      }
    }
    .sheet(item: $moving) { app in
      MoveSheet(
        app: app,
        sizeBytes: macApps.sizes[app.url],
        driveApps: drive.apps,
        onCancel: { moving = nil },
        onConfirm: { name, launcher in
          drive.move(app, sizeBytes: macApps.sizes[app.url] ?? 0, name: name, launcher: launcher)
          moving = nil
          pane = .library
        })
    }
    .sheet(item: $uninstalling) { item in
      UninstallSheet(
        app: item.app,
        copy: item.copy,
        sizeBytes: macApps.sizes[item.app.url],
        onCancel: { uninstalling = nil },
        onVerify: {
          drive.verify(item.copy, installedCopy: item.app.url)
          uninstalling = nil
          pane = .library
        },
        onConfirm: { keepLink in
          uninstalling = nil
          Task {
            if await drive.uninstall(item.app, copy: item.copy, sizeBytes: macApps.sizes[item.app.url], keepLink: keepLink) {
              macApps.forget(item.app)
              await drive.refresh()
            }
          }
        })
    }
    .alert(
      "Apps in Drive",
      isPresented: Binding(get: { drive.error != nil }, set: { if !$0 { drive.error = nil } }),
      actions: { Button("OK") { drive.error = nil } },
      message: { Text(drive.error ?? "") })
  }

  private var cacheNearlyFull: Bool {
    guard let summary = drive.summary, summary.kind != "icloud" else { return false }
    return Storage.nearlyFull(usedBytes: summary.cacheKB * 1024, limitBytes: CacheSize.bytes(summary.cacheMax))
  }

  private var attentionCount: Int {
    Library.items(installed: macApps.apps, driveApps: drive.apps, moving: []).filter(\.needsAttention).count
  }

  @ViewBuilder private var detail: some View {
    switch pane ?? .library {
    case .library:
      LibraryView(
        drive: drive, macApps: macApps,
        onMove: { moving = $0 },
        onRemoveOriginal: { uninstalling = Uninstall(app: $0, copy: $1) },
        onOpenSettings: { if drive.hasNoDrive { showsSetup = true } else { pane = .settings } })
    case .storage:
      StorageView(drive: drive)
    case .settings:
      SettingsView(
        settings: drive.settings,
        hasKeys: drive.hasKeys,
        onSave: drive.save,
        onCheck: drive.checkConnection,
        onImport: drive.importFromRclone,
        onDeleteRemote: drive.deleteRcloneRemote)
    }
  }
}

struct Uninstall: Identifiable {
  var id: URL { app.url }
  let app: InstalledApp
  let copy: DriveApp
}

@MainActor func chooseApp(message: String) -> URL? {
  let panel = NSOpenPanel()
  panel.message = message
  panel.directoryURL = URL(fileURLWithPath: "/Applications")
  panel.allowedContentTypes = [.application]
  panel.canChooseDirectories = false
  return panel.runModal() == .OK ? panel.url : nil
}

