import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct DriveAppRow: View {
  let app: DriveApp
  var original: InstalledApp?
  let activity: Activity?
  let icon: NSImage?
  let menu: [[AppMenuItem]]
  let cacheLimit: CacheLimitChoice?
  var drive: DriveInfo?
  var isUnreachable = false
  var pause: TransferPause?
  let spoken: AccessibilityFocusState<String?>.Binding
  let rowID: String
  var problem: AnyView?
  let onAction: (AppAction) -> Void

  private var checkAction: AppAction { app.hasFingerprint ? .check : .fullCheck }

  private var lastLaunch: String {
    guard let seconds = app.lastLaunchSeconds, let kb = app.lastDownloadedKB else { return "" }
    let downloaded = kb > 0 ? String(localized: "\(Bytes.text(kb: kb)) downloaded") : String(localized: "nothing downloaded")
    return " · " + String(localized: "last launch \(LastLaunch.text(seconds: seconds)), \(downloaded)")
  }

  private var openState: Bool? {
    if case .opening(let isOpen, _, _) = activity { return isOpen }
    return nil
  }

  private var name: String { original?.name ?? app.displayName }

  private var button: RowButton { RowButton.for(app, name: name, hasOriginal: original != nil) }

  private var badges: [RowBadge] {
    AppRowModel.badges(for: app, hasOriginal: original != nil, isOpening: openState != nil)
  }

  private var sizes: String {
    SizesLine.text(for: app, driveName: drive?.displayName, isUnreachable: isUnreachable) + lastLaunch
  }

  private var checkLine: String? {
    guard original != nil, app.failedCheck == nil else { return nil }
    if let checked = app.lastCheck {
      return String(localized: "Copy checked on the drive on \(CheckDate.text(checked)). The original can go.")
    }
    return String(localized: "Copy not checked yet. Check it before removing the original.")
  }

  private var launcherLine: String? {
    app.launcher.map {
      String(localized: "Opens with \(URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent)")
    }
  }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      AppIcon(image: icon)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        summary
        if let failed = app.failedCheck {
          Banner(
            .failed,
            message: String(localized: "The check on \(CheckDate.text(failed)) found \(app.failedCheckFiles ?? 1) files of the \(app.displayName) image missing or different on the drive. Check it again before you rely on it.")
          ) {
            Button("Check again") { onAction(checkAction) }.disabled(activity != nil || app.isMounted)
          }
        } else if LocalChanges.looksLikeAnUpdate(shadowKB: app.shadowKB, isMounted: app.isMounted) {
          Banner(
            .attention,
            message: String(localized: "\(app.displayName) changed \(Bytes.text(kb: app.shadowKB)) on this Mac, maybe an update. Other Macs do not have these changes until they are on the drive.")
          ) {
            Button("Put them on the drive…") { onAction(.keepChanges) }.disabled(activity != nil)
          }
        }
        if app.linkLeadsElsewhere, let link = app.link {
          Banner(
            .attention,
            message: String(localized: "The link to \(app.displayName) in \(URL(fileURLWithPath: link).deletingLastPathComponent().lastPathComponent) still leads to an old place. Repair it so other apps can find \(app.displayName).")
          ) {
            Button("Repair the link") { onAction(.repairLink) }.disabled(activity != nil)
          }
        }
        if case .working(let label, let detail, let download) = activity {
          ActivityLine(label: label, detail: detail, download: download, pause: pause)
        }
        if case .relocating(let progress) = activity { StepProgress(StepProgressModel(move: progress)) }
        if case .waiting(let title, _) = activity { WaitingLine(title: title) }
        if let pause { PauseLine(pause: pause) }
        if case .opening(false, let download?, let label) = activity {
          DownloadLine(download: download, label: label, pause: pause)
        }
        if case .opening(true, let download?, _) = activity, BackgroundDownload.isRunning(download) {
          DownloadLine(download: download, label: BackgroundDownload.title(app: app.displayName), pause: pause)
        }
        if let problem { problem }
      }
      Spacer()
      switch openState {
      case .some(true):
        Button("Open", action: {}).disabled(true)
          .accessibilityLabel(String(localized: "Open \(name)"))
          .accessibilityHint(String(localized: "\(name) is already open."))
      case .some(false):
        Button(action: {}) {
          HStack(spacing: Spacing.s) {
            ProgressView().controlSize(.mini)
            Text("Opening…")
          }
        }
        .disabled(true)
        .accessibilityLabel(String(localized: "Opening \(name)"))
      case .none:
        rowButton
      }
      Menu {
        AppMenuItems(sections: menu, showsShortcuts: true, cacheLimit: cacheLimit, perform: onAction)
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .accessibilityLabel("More actions for \(app.displayName)")
      .menuStyle(.borderlessButton)
      .fixedSize()
    }
    .padding(.vertical, Spacing.s)
  }

  private var summary: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      AppTitleLine(name: name, version: app.version) {
        ForEach(badges, id: \.word) { StatusBadge(word: $0.word, symbol: $0.symbol, tone: $0.tone, detail: $0.detail) }
      }
      HStack(spacing: Spacing.xs) {
        if let drive {
          Image(systemName: isUnreachable ? "externaldrive.trianglebadge.exclamationmark" : drive.symbol)
            .accessibilityHidden(true)
        }
        Text(sizes)
      }
      .font(.callout).foregroundStyle(RowInk(isUnreachable ? .error : .inkMuted)).monospacedDigit()
      if let checkLine {
        Label {
          Text(checkLine)
        } icon: {
          if app.lastCheck != nil {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(RowInk(.verified))
          } else {
            Image(systemName: "circle.dotted").foregroundStyle(RowInk(.inkMuted))
          }
        }
        .font(.callout)
        .foregroundStyle(RowInk(app.lastCheck != nil ? .ink : .inkMuted))
      }
      if let launcherLine {
        Text(launcherLine).font(.callout).foregroundStyle(RowInk(.inkMuted))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(AppRowModel.label(name: name, version: app.version))
    .accessibilityValue(
      AppRowModel.value(
        attention: AppAttention.title(for: app), words: badges.map(\.word),
        lines: [sizes, checkLine, launcherLine].compactMap { $0 }))
    .accessibilityFocused(spoken, equals: rowID)
    .accessibilityActions {
      ForEach(menu.joined().filter(\.isEnabled), id: \.action) { item in
        Button(item.title) { onAction(item.action) }
      }
    }
  }

  private var disabledReason: String? {
    if activity != nil { return String(localized: "Wait for the current task to end.") }
    let needsQuit = button.action == .check || button.action == .fullCheck
    return needsQuit && app.isMounted ? String(localized: "Quit \(name) first.") : nil
  }

  private var rowButton: some View {
    Group {
      if button.action == .launch {
        Button { onAction(.launch) } label: { Label(button.title, systemImage: "play.fill") }
          .buttonStyle(.borderedProminent)
      } else {
        Button(button.title) { onAction(button.action) }
          .buttonStyle(.bordered)
      }
    }
    .disabled(disabledReason != nil)
    .accessibilityLabel(button.spokenTitle)
    .accessibilityHint(disabledReason ?? "")
  }
}

struct RowControlsSpace: View {
  var body: some View {
    HStack(spacing: Spacing.m) {
      Button {} label: { Label("Open", systemImage: "play.fill") }
        .buttonStyle(.borderedProminent)
      Menu {} label: { Image(systemName: "ellipsis.circle") }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
    .hidden()
    .accessibilityHidden(true)
  }
}

struct WaitingLine: View {
  let title: String

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title).font(.callout)
      Label(TransferQueue.rowText, systemImage: "clock").font(.callout).foregroundStyle(RowInk(.inkMuted))
    }
    .accessibilityElement(children: .combine)
  }
}

struct PauseLine: View {
  let pause: TransferPause

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Label(pause.title, systemImage: pause.symbol).font(.callout)
      Text(pause.text).font(.callout).foregroundStyle(RowInk(.inkMuted)).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

struct ActivityLine: View {
  let label: String
  let detail: String?
  var download: DownloadProgress?
  var pause: TransferPause?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      if let download, download.fraction != nil {
        DownloadLine(download: download, label: label, pause: pause)
      } else {
        Text(label).font(.callout)
        ProgressView().progressViewStyle(.linear).accessibilityLabel(label)
      }
      if let detail {
        Text(detail).font(.detailMono).foregroundStyle(RowInk(.inkMuted)).lineLimit(1).truncationMode(.middle)
      }
    }
  }
}

struct DownloadLine: View {
  let download: DownloadProgress
  let label: String?
  var pause: TransferPause?

  private var numbers: String {
    DownloadNumbers.line(download, secondsLeft: LaunchActivity.secondsLeft(download: download, label: label), pause: pause)
  }

  private var step: String {
    label.map(LaunchActivity.step) ?? String(localized: "Downloading what the app reads before it opens")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(step).font(.callout)
      ProgressView(value: download.fraction ?? 0).progressViewStyle(.linear)
        .accessibilityLabel(step)
        .accessibilityValue(AppRowModel.spoken(numbers))
      Text(numbers)
        .font(.callout).foregroundStyle(RowInk(.inkMuted)).monospacedDigit()
    }
  }
}

struct AppTitleLine<Badges: View>: View {
  let name: String
  let version: String?
  @ViewBuilder let badges: Badges

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.s) {
        title
        badges
      }
      VStack(alignment: .leading, spacing: Spacing.xs) {
        title
        FlowLayout { badges }
      }
    }
  }

  private var title: some View {
    HStack(spacing: Spacing.s) {
      Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
      if let version, !version.isEmpty { Text(version).foregroundStyle(RowInk(.inkMuted)).lineLimit(1).fixedSize() }
    }
  }
}

struct AppIcon: View {
  let image: NSImage?

  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable()
      } else {
        Image(systemName: "app.dashed").resizable().foregroundStyle(.tertiary)
      }
    }
    .frame(width: Size.iconAppRow, height: Size.iconAppRow)
    .accessibilityHidden(true)
  }
}

