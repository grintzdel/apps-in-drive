import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct ContentView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  @Bindable var nav: Navigation
  @State private var dismissedKeptWarning: String?

  var body: some View {
    Group {
      if nav.showsSetup {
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
        nav.showsSetup = !drive.setupPostponed
      } else if !drive.isConfigured {
        nav.pane = .settings
      }
    }
  }

  private var keptWarning: String? {
    guard let summary = drive.summary, summary.kind != "icloud" else { return nil }
    let keptKB = drive.apps.filter(\.keepsWholeApp).reduce(0) { $0 + $1.driveKB }
    return Storage.keptDoNotFit(keptBytes: keptKB * 1024, limitBytes: CacheSize.bytes(summary.cacheMax))
  }

  private func leaveSetup(_ notice: String?) {
    if drive.hasNoDrive { drive.setupPostponed = true }
    drive.notice = notice
    nav.show(.library)
  }

  private var library: some View {
    NavigationSplitView {
      List(selection: $nav.sidebarSelection) {
        Label("Library", systemImage: "square.grid.2x2")
          .badge(attentionCount)
          .tag(Pane.library)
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
        if drive.hasSeveralDrives {
          Section("Drives") {
            ForEach(drive.drives) { item in
              Label {
                HStack {
                  Text(item.displayName)
                  Spacer()
                  if drive.unreachable[item.id] != nil {
                    Image(systemName: "externaldrive.trianglebadge.exclamationmark").foregroundStyle(Palette.error)
                      .accessibilityLabel("Does not answer")
                  }
                  Text("\(drive.apps(on: item.id).count)").foregroundStyle(Palette.inkMuted).monospacedDigit()
                }
              } icon: {
                Image(systemName: item.symbol)
              }
              .tag(Pane.drive(item.id))
            }
          }
        }
      }
      .navigationSplitViewColumnWidth(210)
    } detail: {
      VStack(spacing: 0) {
        SummaryBar(
          providerLabel: drive.hasNoDrive ? String(localized: "No drive yet") : drive.settings.provider.label,
          summary: drive.summary,
          driveKB: drive.driveKB,
          appCount: drive.apps.count,
          keptKB: drive.apps.filter(\.keepsWholeApp).reduce(0) { $0 + $1.driveKB },
          column: DriveColumn.state(hasNoDrive: drive.hasNoDrive, hasLoaded: drive.hasLoaded, listLoaded: drive.listLoaded))
        Divider()
        if drive.hasNoDrive {
          HStack(spacing: Spacing.m) {
            Image(systemName: "externaldrive").foregroundStyle(Palette.drive).accessibilityHidden(true)
            Text("No drive set up yet. Choose where your apps live, then move the first one. It takes about 10 minutes.")
              .lineLimit(2)
            Spacer(minLength: Spacing.s)
            Button("Set up the drive…") { nav.showsSetup = true }.buttonStyle(.borderedProminent)
          }
          .padding(.vertical, Spacing.m)
          .padding(.horizontal, Spacing.l)
          .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.l))
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.m)
        }
        if let problem = drive.problem {
          ProblemBanner(
            problem: problem, actions: ProblemActions(drive: drive, macApps: macApps, nav: nav),
            onClose: { drive.problem = nil })
          .environment(\.bannerGrowsToFit, false)
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.m)
        }
        if let notice = drive.shownNotice {
          Banner(notice.checked ? .checked : .done, message: notice.text, onClose: { drive.notice = nil }) {
            if let item = uninstallable(notice) {
              Button("Uninstall from this Mac…") {
                drive.notice = nil
                AppActions(drive: drive, macApps: macApps, nav: nav).perform(.uninstall, on: item)
              }
            }
          }
          .environment(\.bannerGrowsToFit, false)
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.m)
        }
        if let warning = keptWarning, warning != dismissedKeptWarning {
          Banner(.attention, message: warning, onClose: { dismissedKeptWarning = warning }) {
            Button("Change the limit…") { nav.show(.storage) }
          }
          .environment(\.bannerGrowsToFit, false)
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.m)
        }
        detail
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          ActivityButton(store: drive) { show($0) }
        }
      }
    }
    .onChange(of: drive.showsAppRequest, initial: true) { _, appID in
      guard let appID else { return }
      drive.showsAppRequest = nil
      show(appID)
    }
    .sheet(isPresented: $nav.addsDrive) {
      SetupView(
        drive: drive, macApps: macApps,
        onLater: { nav.addsDrive = false },
        onDone: { message in
          drive.notice = message
          nav.addsDrive = false
        },
        addsDrive: true)
        .frame(width: 900, height: 620)
    }
    .sheet(item: $nav.moving) { app in
      MoveSheet(
        app: app,
        sizeBytes: macApps.sizes[app.url],
        driveApps: drive.apps,
        targets: drive.hasSeveralDrives
          ? DriveMove.packTargets(drives: drive.drives, unreachable: Set(drive.unreachable.keys)) : [],
        freeBytes: drive.freeBytesHere,
        leftoverBytes: drive.moveLeftoverBytes,
        onCancel: { nav.moving = nil },
        onConfirm: { name, launcher, target, retry in
          drive.move(app, sizeBytes: macApps.sizes[app.url] ?? 0, name: name, launcher: launcher, to: target, retry: retry)
          nav.moving = nil
          nav.show(.library)
        })
    }
    .sheet(item: $nav.relocating) { app in
      RelocateSheet(drive: drive, app: app, onClose: { nav.relocating = nil })
    }
    .sheet(item: $nav.uninstalling) { item in
      UninstallSheet(
        app: item.app,
        copy: item.copy,
        sizeBytes: macApps.sizes[item.app.url],
        onCancel: { nav.uninstalling = nil },
        onVerify: {
          drive.verify(item.copy, installedCopy: item.app.url)
          nav.uninstalling = nil
          nav.show(.library)
        },
        onConfirm: { keepLink in
          nav.uninstalling = nil
          Task {
            await drive.uninstall(item.app, copy: item.copy, sizeBytes: macApps.sizes[item.app.url], keepLink: keepLink) {
              macApps.forget(item.app)
              await drive.refresh()
            }
          }
        })
    }
    .confirmationDialog(
      confirmationTitle, isPresented: Binding(get: { nav.confirming != nil }, set: { if !$0 { nav.confirming = nil } }),
      titleVisibility: .visible, presenting: nav.confirming
    ) { confirmation in
      switch confirmation {
      case .rollback(let app): Button("Roll back", role: .destructive) { drive.rollback(app) }
      case .keepChanges(let app): Button("Put them on the drive") { drive.keepChanges(app) }
      case .update(let app): Button("Start the update") { drive.update(app) }
      case .unlock(let app): Button("Remove the lock", role: .destructive) { drive.unlock(app) }
      case .replaceOnDrive(let installed, let copy, let sizeBytes):
        Button("Replace on the drive", role: .destructive) {
          drive.moveAgain(installed, replacing: copy, sizeBytes: sizeBytes)
        }
      }
    } message: { confirmation in
      switch confirmation {
      case .update(let app):
        Text(
          UpdateConfirmation.message(
            app: app.displayName, launcher: app.launcher.map(appName),
            drive: drive.driveName(of: app) ?? drive.settings.provider.label, changesKB: app.shadowKB))
      case .rollback(let app):
        Text(
          "The image on the drive goes back, on every Mac, to the version it had before the last update or rollback. The version it replaces stays on the drive, so rolling back again returns to it. Changes \(app.displayName) made on this Mac since are dropped."
        )
      case .unlock(let app):
        Text(UnlockConfirmation.message(app: app.displayName, holder: app.writeLock?.holder))
      case .replaceOnDrive(_, let copy, _):
        Text(
          ReplaceConfirmation.message(
            app: copy.displayName, drive: drive.driveName(of: copy) ?? drive.settings.provider.label))
      case .keepChanges(let app):
        Text(
          "Every Mac gets the files \(app.displayName) added, changed or removed here, such as an update its launcher installed. The version on the drive now is kept, so Roll back returns to it."
        )
      }
    }
  }

  private func show(_ appID: String) {
    nav.show(.library)
    nav.detail = nil
    nav.selection = DriveStore.rowID(drive: appID)
  }

  private var confirmationTitle: String {
    switch nav.confirming {
    case .rollback(let app)?: String(localized: "Roll \(app.displayName) back to its previous version?")
    case .keepChanges(let app)?: String(localized: "Put the changes \(app.displayName) made on this Mac on the drive?")
    case .update(let app)?: UpdateConfirmation.title(app: app.displayName)
    case .unlock(let app)?: UnlockConfirmation.title(holder: app.writeLock?.holder)
    case .replaceOnDrive(_, let copy, _)?: ReplaceConfirmation.title(app: copy.displayName)
    case nil: ""
    }
  }

  private func uninstallable(_ notice: Notice) -> LibraryApp? {
    guard let name = notice.uninstall else { return nil }
    return AppActions(drive: drive, macApps: macApps, nav: nav).items.first {
      $0.drive?.name == name && $0.installed != nil
    }
  }

  private var cacheNearlyFull: Bool {
    guard let summary = drive.summary, summary.kind != "icloud" else { return false }
    return Storage.nearlyFull(usedBytes: summary.cacheKB * 1024, limitBytes: CacheSize.bytes(summary.cacheMax))
  }

  private var attentionCount: Int {
    Library.items(installed: macApps.apps, driveApps: drive.apps, moving: []).filter(\.needsAttention).count
  }

  @ViewBuilder private var detail: some View {
    switch nav.pane ?? .library {
    case .library, .drive:
      LibraryView(
        drive: drive, macApps: macApps, nav: nav,
        onOpenSettings: { if drive.hasNoDrive { nav.showsSetup = true } else { nav.show(.settings) } })
    case .storage:
      StorageView(drive: drive)
    case .settings:
      if let info = drive.drives.first(where: { $0.id == nav.settingsDrive && $0.id != DriveInfo.mainID }) {
        OtherDriveSettings(drive: drive, info: info, selection: $nav.settingsDrive, onAdd: { nav.addsDrive = true })
      } else {
        SettingsView(
          settings: drive.settings,
          hasKeys: drive.hasKeys,
          openApps: drive.apps.filter(\.isMounted).map(\.displayName),
          onSave: {
            await drive.save($0, keys: $1)
              ? nil : (drive.problem?.text ?? String(localized: "Could not save"), drive.problem?.details)
          },
          onCheck: { await drive.check(DriveInfo.mainID) },
          onImport: drive.importFromRclone,
          onDeleteRemote: drive.deleteRcloneRemote,
          drivesList: drive.drives.isEmpty
            ? nil : DrivesListSection(drive: drive, selection: $nav.settingsDrive, onAdd: { nav.addsDrive = true }))
      }
    }
  }
}

@MainActor func chooseApp(message: String) -> URL? {
  let panel = NSOpenPanel()
  panel.message = message
  panel.directoryURL = URL(fileURLWithPath: "/Applications")
  panel.allowedContentTypes = [.application]
  panel.canChooseDirectories = false
  return panel.runModal() == .OK ? panel.url : nil
}

