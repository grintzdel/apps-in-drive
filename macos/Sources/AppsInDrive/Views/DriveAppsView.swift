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

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      AppIcon(image: icon)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        HStack(spacing: Spacing.s) {
          Text(original?.name ?? app.displayName).font(.headline)
          Text(app.version).foregroundStyle(Palette.inkMuted)
          if original != nil {
            StatusBadge(word: String(localized: "On both"), symbol: "square.on.square", tone: .drive)
          } else {
            StatusBadge(.onDrive)
          }
          if app.keepsWholeApp {
            StatusBadge(.keptOnMac, detail: String(localized: "The whole app stays in the cache on this Mac"))
          }
          if let failed = app.failedCheck {
            StatusBadge(.checkFailed, detail: String(localized: "Checked on \(CheckDate.text(failed))"))
          } else if let checked = app.lastCheck {
            StatusBadge(.checked, detail: String(localized: "Checked on \(CheckDate.text(checked))"))
          }
          if openState == nil && app.isMounted { StatusBadge(.inUse) }
        }
        HStack(spacing: Spacing.xs) {
          if let drive {
            Image(systemName: isUnreachable ? "externaldrive.trianglebadge.exclamationmark" : drive.symbol)
              .accessibilityHidden(true)
          }
          Text(SizesLine.text(for: app, driveName: drive?.displayName, isUnreachable: isUnreachable) + lastLaunch)
        }
        .font(.callout).foregroundStyle(isUnreachable ? Palette.error : Palette.inkMuted).monospacedDigit()
        if original != nil, app.failedCheck == nil {
          if let checked = app.lastCheck {
            Label {
              Text("Copy checked on the drive on \(CheckDate.text(checked)). The original can go.")
            } icon: {
              Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.verified)
            }
            .font(.callout)
          } else {
            Label {
              Text("Copy not checked yet. Check it before removing the original.")
            } icon: {
              Image(systemName: "circle.dotted").foregroundStyle(Palette.inkMuted)
            }
            .font(.callout).foregroundStyle(Palette.inkMuted)
          }
        }
        if let launcher = app.launcher {
          Text("Opens with \(URL(fileURLWithPath: launcher).deletingPathExtension().lastPathComponent)")
            .font(.caption).foregroundStyle(Palette.inkMuted)
        }
        if let failed = app.failedCheck {
          Banner(
            .failed,
            message: String(localized: "The check on \(CheckDate.text(failed)) found \(app.failedCheckFiles ?? 1) file(s) of the \(app.displayName) image missing or different on the drive. Check it again before you rely on it.")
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
        if case .working(let label, let detail) = activity { ActivityLine(label: label, detail: detail) }
        if case .relocating(let progress) = activity { StepProgress(StepProgressModel(move: progress)) }
        if case .opening(false, let download?, let label) = activity { DownloadLine(download: download, label: label) }
      }
      Spacer()
      switch openState {
      case .some(true):
        Button("Open", action: {}).disabled(true)
      case .some(false):
        Button(action: {}) {
          HStack(spacing: Spacing.s) {
            ProgressView().controlSize(.mini)
            Text("Opening…")
          }
        }
        .disabled(true)
      case .none:
        if original == nil {
          Button { onAction(.launch) } label: { Label("Open", systemImage: "play.fill") }
            .buttonStyle(.borderedProminent)
            .disabled(activity != nil)
        } else if app.lastCheck != nil && app.failedCheck == nil {
          Button("Remove the original…") { onAction(.uninstall) }
            .buttonStyle(.bordered)
            .disabled(activity != nil)
        } else {
          Button("Check the copy") { onAction(checkAction) }
            .buttonStyle(.bordered)
            .disabled(activity != nil || app.isMounted)
        }
      }
      Menu {
        AppMenuItems(sections: menu, cacheLimit: cacheLimit, perform: onAction)
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .accessibilityLabel("More actions for \(app.displayName)")
      .menuStyle(.borderlessButton)
      .fixedSize()
    }
    .padding(.vertical, Spacing.s)
    .accessibilityAction(named: "Show info") { onAction(.showInfo) }
  }
}

struct ActivityLine: View {
  let label: String
  let detail: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(label).font(.callout)
      ProgressView().progressViewStyle(.linear)
      if let detail {
        Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
      }
    }
  }
}

struct DownloadLine: View {
  let download: DownloadProgress
  let label: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(label ?? String(localized: "Downloading what the app reads before it opens")).font(.callout)
      ProgressView(value: download.fraction ?? 0).progressViewStyle(.linear)
      Text("\(Bytes.text(kb: download.doneBytes / 1024)) of \(Bytes.text(kb: download.totalBytes / 1024)) · \(TimeLeft.text(seconds: download.secondsLeft))")
        .font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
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
  }
}

