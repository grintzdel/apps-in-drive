import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct MacAppsView: View {
  let apps: [InstalledApp]
  let driveApps: [DriveApp]
  let sizes: [URL: Int64]
  let isScanning: Bool
  let movingNames: Set<String>
  let isConfigured: Bool
  let driveListLoaded: Bool
  let onMove: (InstalledApp) -> Void
  let onUninstall: (InstalledApp, DriveApp) -> Void
  let onRescan: () -> Void

  private var totalBytes: Int64 { apps.reduce(0) { $0 + (sizes[$1.url] ?? 0) } }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("\(apps.count) apps on this Mac · \(Bytes.text(totalBytes))")
          .foregroundStyle(Palette.inkMuted)
        if isScanning || sizes.count < apps.count { ProgressView().controlSize(.small) }
        Spacer()
        if !isConfigured {
          Label {
            Text("Set up the drive in Settings first")
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
          }
        } else if !driveListLoaded {
          Text("Reading the drive…").foregroundStyle(Palette.inkMuted)
        }
        Button("Refresh", action: onRescan)
      }
      .padding(.horizontal, Spacing.xl)
      .padding(.vertical, Spacing.m)
      Table(apps) {
        TableColumn("App") { app in
          HStack(spacing: Spacing.m) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 24, height: 24)
            Text(app.name)
          }
        }
        TableColumn("Version") { app in Text(app.version ?? "—").foregroundStyle(Palette.inkMuted) }
          .width(80)
        TableColumn("Size") { app in
          Text(sizes[app.url].map { Bytes.text($0) } ?? "calculating…").monospacedDigit()
        }
        .width(80)
        TableColumn("Location") { app in
          Text(app.url.deletingLastPathComponent().path).foregroundStyle(Palette.inkMuted).lineLimit(1)
        }
        TableColumn("") { app in
          action(for: app)
        }
        .width(210)
      }
    }
  }

  @ViewBuilder private func action(for app: InstalledApp) -> some View {
    switch InstalledApps.moveAvailability(
      of: app, driveApps: driveApps, driveListLoaded: driveListLoaded, isConfigured: isConfigured,
      movingNames: movingNames)
    {
    case .onDrive(let copy):
      HStack(spacing: Spacing.s) {
        StatusBadge(.onDrive)
        if copy.lastCheck != nil { StatusBadge(.checked) }
        Button("Uninstall from this Mac…") { onUninstall(app, copy) }
          .controlSize(.small)
      }
    case .moving:
      HStack(spacing: Spacing.s) {
        ProgressView().controlSize(.small)
        Text("Moving…").foregroundStyle(Palette.inkMuted)
      }
    case .available, .driveListLoading, .driveNotConfigured:
      Button {
        onMove(app)
      } label: {
        Label("Move to drive", systemImage: "arrow.up.to.line")
      }
      .buttonStyle(.bordered)
      .controlSize(.small)
      .disabled(!isConfigured || !driveListLoaded)
      .help(driveListLoaded ? "Copy the app to the drive" : "Available once the list of apps on the drive is loaded")
    }
  }
}

struct MoveSheet: View {
  let app: InstalledApp
  let sizeBytes: Int64?
  let driveApps: [DriveApp]
  let onCancel: () -> Void
  let onConfirm: (String, URL?) -> Void
  @State private var name = ""
  @State private var launcher: URL?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      SheetHeader(app: app, title: "Move \(app.name) to the drive",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) to upload" } ?? "Calculating size")
      Form {
        TextField("Name on the drive", text: $name)
        if let problem = InstalledApps.nameProblem(name, driveApps: driveApps), !name.isEmpty {
          Label {
            Text(problem).font(.callout)
          } icon: {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
          }
        }
        LabeledContent("Open with") {
          HStack {
            Text(launcher?.deletingPathExtension().lastPathComponent ?? "the app itself")
            Button("Choose…") { launcher = chooseApp(message: "App to open instead of \(app.name)") }
            if launcher != nil { Button("Remove") { launcher = nil } }
          }
        }
      }
      .formStyle(.grouped)
      Text("Apps in Drive copies the app into an image, checks the copy, uploads it to the drive, then checks the uploaded image. The app stays installed on the Mac: you can uninstall it afterwards. It temporarily needs as much free space as the size of the app.")
        .font(.callout).foregroundStyle(Palette.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel, action: onCancel)
        Button("Move") { onConfirm(name, launcher) }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction)
          .disabled(InstalledApps.nameProblem(name, driveApps: driveApps) != nil)
      }
    }
    .padding(Spacing.xl)
    .frame(width: Size.sheetWidth)
    .onAppear { name = Slug.make(app.url.lastPathComponent) }
  }
}

struct UninstallSheet: View {
  let app: InstalledApp
  let copy: DriveApp
  let sizeBytes: Int64?
  let onCancel: () -> Void
  let onVerify: () -> Void
  let onConfirm: (Bool) -> Void
  @State private var keepLink = true

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      SheetHeader(app: app, title: "Uninstall \(app.name) from this Mac",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) freed once the Trash is emptied" } ?? "Calculating size")
      if copy.lastCheck == nil {
        Banner(.attention, message: "The image on the drive has not been checked yet. Check it before you uninstall \(app.name).") {
          Button("Check the image", action: onVerify)
        }
      } else {
        Banner(.checked, message: "The image on the drive is checked.")
      }
      Form {
        Toggle(isOn: $keepLink) {
          VStack(alignment: .leading) {
            Text("Leave a link at \(app.url.deletingLastPathComponent().path)")
            Text("Useful when other software launches this app (the Riot client for its games, for example).")
              .font(.caption).foregroundStyle(Palette.inkMuted)
          }
        }
      }
      .formStyle(.grouped)
      Text("The app goes to the Trash and can still be launched from Apps in Drive.")
        .font(.callout).foregroundStyle(Palette.inkMuted)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel, action: onCancel)
          .keyboardShortcut(.defaultAction)
        Button("Uninstall", role: .destructive) { onConfirm(keepLink) }
          .buttonStyle(.bordered)
      }
    }
    .padding(Spacing.xl)
    .frame(width: Size.sheetWidth)
  }
}

struct SheetHeader: View {
  let app: InstalledApp
  let title: String
  let subtitle: String

  var body: some View {
    HStack(spacing: Spacing.m) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable()
        .frame(width: Size.iconAppSheet, height: Size.iconAppSheet)
      VStack(alignment: .leading) {
        Text(title).font(.sheetTitle)
        Text(subtitle).foregroundStyle(Palette.inkMuted).monospacedDigit()
      }
    }
  }
}
