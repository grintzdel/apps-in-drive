import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct RunningTask: Identifiable {
  let id: String
  let appName: String
  let activity: Activity
  let startedAt: Date

  var download: DownloadProgress? {
    switch activity {
    case .opening(_, let download, _): download
    case .moving(let progress, _, _): progress.transfer
    case .working, .relocating: nil
    }
  }

  var fraction: Double? {
    switch activity {
    case .opening(_, let download, _): download?.fraction
    case .moving(let progress, _, _): progress.fraction
    case .relocating(let progress): progress.fraction
    case .working: nil
    }
  }

  @MainActor static func list(_ store: DriveStore) -> [RunningTask] {
    store.activities.compactMap { key, activity in
      if case .opening(true, _, _) = activity { return nil }
      let name: String
      if case .moving(_, let appName, _) = activity {
        name = appName
      } else {
        name = store.apps.first { $0.name == key }.map(\.displayName) ?? key
      }
      return RunningTask(id: key, appName: name, activity: activity, startedAt: store.startedAt[key] ?? .distantPast)
    }
    .sorted { $0.startedAt < $1.startedAt }
  }

  static func lead(_ tasks: [RunningTask]) -> RunningTask? {
    tasks.max { ($0.download?.secondsLeft ?? -1) < ($1.download?.secondsLeft ?? -1) }
  }
}

struct ActivityButton: View {
  let store: DriveStore
  let onShow: (String) -> Void

  var body: some View {
    let tasks = RunningTask.list(store)
    let lead = RunningTask.lead(tasks)
    Button {
      store.showsActivity.toggle()
    } label: {
      HStack(spacing: Spacing.xs + 2) {
        if let lead {
          ProgressRing(fraction: lead.fraction)
        } else {
          Image(systemName: "clock")
        }
        Text(ActivityButtonText.text(seconds: lead?.download?.secondsLeft, running: lead != nil))
          .monospacedDigit()
      }
      .overlay(alignment: .topTrailing) {
        if store.log.hasUnseenFailure {
          Circle().fill(Palette.error).frame(width: 8, height: 8).offset(x: 6, y: -4)
            .accessibilityHidden(true)
        }
      }
    }
    .help("Activity (⌥⌘A)")
    .accessibilityLabel(store.log.hasUnseenFailure ? "Activity, a task failed" : "Activity")
    .popover(isPresented: Binding(get: { store.showsActivity }, set: { store.showsActivity = $0 }), arrowEdge: .bottom) {
      ActivityView(store: store) { appID in
        store.showsActivity = false
        onShow(appID)
      }
    }
    .onChange(of: store.showsActivity) { _, shown in
      if shown { store.markActivitySeen() }
    }
  }
}

struct ProgressRing: View {
  let fraction: Double?

  var body: some View {
    ZStack {
      Circle().stroke(Palette.line, lineWidth: 2.2)
      if let fraction {
        Circle().trim(from: 0, to: fraction).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
          .rotationEffect(.degrees(-90))
      } else {
        ProgressView().controlSize(.mini)
      }
    }
    .frame(width: 14, height: 14)
    .accessibilityHidden(true)
  }
}

struct ActivityView: View {
  let store: DriveStore
  let onShow: (String) -> Void
  @State private var openDetails: Set<UUID> = []

  var body: some View {
    let running = RunningTask.list(store)
    VStack(spacing: 0) {
      HStack {
        Text("Activity").font(.title3)
        Spacer()
        if !store.log.finished.isEmpty {
          Button("Clear finished") { store.clearFinished() }.buttonStyle(.link).controlSize(.small)
        }
      }
      .padding(.horizontal, Spacing.l)
      .padding(.vertical, Spacing.m)
      Divider()
      ViewThatFits(in: .vertical) {
        content(running)
        ScrollView { content(running) }
      }
    }
    .frame(width: 420)
    .frame(maxHeight: 560)
  }

  private func content(_ running: [RunningTask]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      if running.isEmpty && store.log.finished.isEmpty {
        Text("Nothing is running. Moves, first launches and checks show here while they run, and stay here once they end.")
          .font(.callout).foregroundStyle(Palette.inkMuted).multilineTextAlignment(.center)
          .frame(maxWidth: .infinity).padding(.vertical, Spacing.xl)
      }
      if !running.isEmpty {
        section(String(localized: "In progress")) {
          ForEach(running) { RunningCard(task: $0) }
        }
      }
      if !store.log.finished.isEmpty {
        section(String(localized: "Finished")) {
          VStack(spacing: 0) {
            ForEach(store.log.finished) { task in
              FinishedRow(
                task: task, showsDetails: openDetails.contains(task.id), canRetry: store.retries[task.id] != nil,
                onToggleDetails: {
                  if openDetails.contains(task.id) { openDetails.remove(task.id) } else { openDetails.insert(task.id) }
                },
                onRetry: { store.retry(task) },
                onShow: { task.appID.map(onShow) })
              if task.id != store.log.finished.last?.id { Divider() }
            }
          }
        }
      }
    }
    .padding(Spacing.l)
  }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(title).font(.caption.weight(.semibold)).foregroundStyle(Palette.inkMuted)
      content()
    }
  }
}

struct RunningCard: View {
  let task: RunningTask

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      switch task.activity {
      case .moving(let progress, let appName, let detail):
        StepProgress(StepProgressModel(progress: progress, appName: appName), style: .expanded, detail: detail)
      case .relocating(let progress):
        StepProgress(StepProgressModel(move: progress), style: .expanded)
      case .opening(_, let download, let label):
        opening(download: download, label: label)
      case .working(let label, let detail):
        Text(label.hasSuffix("…") ? String(label.dropLast()) : label).font(.headline)
        ProgressView().progressViewStyle(.linear)
        if let detail {
          Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
        }
      }
    }
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.s + 2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.l))
    .overlay(RoundedRectangle(cornerRadius: Radius.l).stroke(Palette.line))
  }

  @ViewBuilder private func opening(download: DownloadProgress?, label: String?) -> some View {
    let first = LaunchActivity.isFirstLaunch(label)
    let downloaded = download.map { $0.totalBytes > 0 && $0.doneBytes >= $0.totalBytes } ?? false
    Text(LaunchActivity.title(app: task.appName, label: label)).font(.headline)
    if first {
      Text("Step \(downloaded ? 2 : 1) of 2 · \(downloaded ? String(localized: "macOS checks the app and opens it") : String(localized: "Downloading the whole app"))")
        .font(.callout).foregroundStyle(Palette.inkMuted)
    } else if let label {
      Text(label).font(.callout).foregroundStyle(Palette.inkMuted)
    }
    if let download, let fraction = download.fraction, !downloaded {
      ProgressView(value: fraction)
        .accessibilityValue("\(Int(fraction * 100)) percent, \(TimeLeft.long(seconds: download.secondsLeft))")
      HStack {
        Text(numbers(download)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        Spacer()
        Text(TimeLeft.long(seconds: download.secondsLeft)).font(.callout).monospacedDigit()
      }
    } else {
      ProgressView().progressViewStyle(.linear)
    }
    if first {
      Text("macOS reads every part of an app the first time it opens on a Mac, so all of it downloads before it opens. Later launches download only what the app reads.")
        .font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func numbers(_ download: DownloadProgress) -> String {
    let sizes = String(localized: "\(Bytes.text(download.doneBytes)) of \(Bytes.text(download.totalBytes))")
    guard let speed = download.bytesPerSecond else { return sizes }
    return "\(sizes) · \(TransferSpeed.text(bytesPerSecond: speed))"
  }
}

struct FinishedRow: View {
  let task: FinishedTask
  let showsDetails: Bool
  let canRetry: Bool
  let onToggleDetails: () -> Void
  let onRetry: () -> Void
  let onShow: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.s) {
      symbol.font(.body)
      VStack(alignment: .leading, spacing: 3) {
        Text(task.title).font(.body.weight(.semibold))
        if !task.text.isEmpty {
          Text(task.text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: Spacing.m) {
          if task.showsApp {
            Button("Show", action: onShow)
              .accessibilityLabel(String(localized: "Show \(task.appName)"))
          }
          if task.outcome == .failed && canRetry {
            Button(action: onRetry) { Label("Try again", systemImage: "arrow.clockwise") }
          }
          if task.details != nil {
            Button(action: onToggleDetails) {
              Label("Details", systemImage: showsDetails ? "chevron.down" : "chevron.right")
            }
            .accessibilityValue(showsDetails ? String(localized: "shown") : String(localized: "hidden"))
          }
        }
        .buttonStyle(.link).controlSize(.small)
        if showsDetails, let details = task.details {
          Text(details).font(.detailMono).textSelection(.enabled)
            .padding(Spacing.s).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
        }
      }
      Spacer(minLength: Spacing.s)
      VStack(alignment: .trailing, spacing: 2) {
        Text(task.endedAt, format: .dateTime.hour().minute())
        Text(ActivityTime.took(task.outcome, seconds: task.seconds))
      }
      .font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
    }
    .padding(.vertical, Spacing.s)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var symbol: some View {
    switch task.outcome {
    case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.verified)
    case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
    case .stopped: Image(systemName: "xmark.circle").foregroundStyle(Palette.inkMuted)
    }
  }
}
