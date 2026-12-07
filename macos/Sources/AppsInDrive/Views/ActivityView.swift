import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct RunningTask: Identifiable {
  let id: String
  let appName: String
  let activity: Activity
  let startedAt: Date
  var paused = false
  var pause: TransferPause?
  var needsYou: String?

  var inBackground: Bool {
    if case .opening(true, _, _) = activity { return true }
    return false
  }

  var download: DownloadProgress? {
    switch activity {
    case .opening(_, let download, _): download
    case .moving(let progress, _, _): progress.transfer
    case .relocating(let progress): progress.transfer
    case .working(_, _, let download): download
    case .waiting: nil
    }
  }

  var secondsLeft: Int? {
    switch activity {
    case .opening(_, let download, let label): LaunchActivity.secondsLeft(download: download, label: label)
    case .moving(let progress, _, _): progress.secondsLeft
    case .relocating(let progress): progress.secondsLeft
    case .working(_, _, let download): download?.secondsLeft
    case .waiting: nil
    }
  }

  var fraction: Double? {
    switch activity {
    case .opening(_, let download, _): download?.fraction
    case .moving(let progress, _, _): progress.fraction
    case .relocating(let progress): progress.fraction
    case .working(_, _, let download): download?.fraction
    case .waiting: nil
    }
  }

  @MainActor static func list(_ store: DriveStore, now: Date = Date()) -> [RunningTask] {
    let running = store.activities.compactMap { key, activity -> RunningTask? in
      if case .waiting = activity { return nil }
      if let started = store.startedAt[key], store.needsYou[key] == nil,
        !ShortTask.showsWhileRunning(startedAt: started, now: now)
      {
        return nil
      }
      if case .opening(true, let download, _) = activity, !BackgroundDownload.isRunning(download) { return nil }
      let name: String
      if case .moving(_, let appName, _) = activity {
        name = appName
      } else {
        name = store.apps.first { $0.name == key }.map(\.displayName) ?? key
      }
      return RunningTask(
        id: key, appName: name, activity: activity, startedAt: store.startedAt[key] ?? .distantPast,
        pause: store.transferPauses[key], needsYou: store.needsYou[key])
    }
    let paused = store.pausedLaunches.map { key, launch in
      RunningTask(
        id: key, appName: launch.app.displayName,
        activity: .opening(isOpen: false, download: launch.download, label: launch.label), startedAt: launch.startedAt,
        paused: true)
    }
    let pausedMoves = store.pausedMoves.map { key, move in
      RunningTask(
        id: key, appName: move.app.name, activity: .moving(move.progress, appName: move.app.name, detail: nil),
        startedAt: move.startedAt, paused: true)
    }
    return (running + paused + pausedMoves).sorted { $0.startedAt < $1.startedAt }
  }

  static func lead(_ tasks: [RunningTask]) -> RunningTask? {
    tasks.filter { !$0.paused && !$0.inBackground }.max { ($0.secondsLeft ?? -1) < ($1.secondsLeft ?? -1) }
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
        Text(ActivityButtonText.text(seconds: lead?.secondsLeft, running: lead != nil))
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
  @State private var contentHeight: CGFloat = 120

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      panel(RunningTask.list(store, now: context.date))
    }
  }

  private func panel(_ running: [RunningTask]) -> some View {
    VStack(spacing: 0) {
      HStack {
        Text("Activity").font(.title3).accessibilityAddTraits(.isHeader)
        Spacer()
        if !store.log.finished.isEmpty {
          Button("Clear finished") { store.clearFinished() }.buttonStyle(.link).controlSize(.small)
        }
      }
      .padding(.horizontal, Spacing.l)
      .padding(.vertical, Spacing.m)
      Divider()
      ScrollViewReader { reader in
        ScrollView {
          content(running).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .frame(height: min(contentHeight, 500))
        .task(id: store.activityFocus) {
          guard let focus = store.activityFocus else { return }
          openDetails.insert(focus)
          try? await Task.sleep(for: .milliseconds(100))
          reader.scrollTo(focus, anchor: .top)
        }
      }
    }
    .frame(width: 420)
  }

  private func content(_ running: [RunningTask]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      if running.isEmpty && store.waitingTransfers.isEmpty && store.log.finished.isEmpty {
        Text("Nothing is running. Moves, first launches and checks show here while they run, and stay here once they end.")
          .font(.callout).foregroundStyle(Palette.inkMuted).multilineTextAlignment(.center)
          .frame(maxWidth: .infinity).padding(.vertical, Spacing.xl)
      }
      let waitingForYou = running.filter { $0.needsYou != nil }
      if !waitingForYou.isEmpty {
        section(String(localized: "Needs you")) {
          ForEach(waitingForYou) { task in card(task) }
        }
      }
      let inProgress = running.filter { $0.needsYou == nil }
      if !inProgress.isEmpty {
        section(String(localized: "In progress")) {
          if store.keepsMacAwake {
            Label(KeepAwake.note, systemImage: "powerplug")
              .font(.callout).foregroundStyle(Palette.inkMuted)
          }
          ForEach(inProgress) { task in card(task) }
        }
      }
      if !store.waitingTransfers.isEmpty {
        section(String(localized: "Waiting")) {
          ForEach(store.waitingTransfers, id: \.key) { item in
            WaitingCard(title: item.title, text: TransferQueue.waitingText(after: store.runningTransferTitle)) {
              store.removeWaiting(item.key)
            }
          }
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
              .id(task.id)
              .background(store.activityFocus == task.id ? Palette.surfaceAlt : .clear)
              if task.id != store.log.finished.last?.id { Divider() }
            }
          }
        }
      }
    }
    .padding(Spacing.l)
  }

  @ViewBuilder private func card(_ task: RunningTask) -> some View {
    if case .moving = task.activity {
      RunningCard(
        task: task, canStop: store.canStopMove(task.id), canPause: store.canPauseMove(task.id),
        onPause: { store.stopMove(task.id, pause: true) },
        onStop: { task.paused ? store.stopPausedMove(task.id) : store.stopMove(task.id, pause: false) },
        onResume: { store.resumeMove(task.id) })
    } else {
      RunningCard(
        task: task, canStop: store.canStopLaunch(task.id), canStopWork: store.canStopWork(task.id),
        onPause: { store.stopLaunch(task.id, pause: true) },
        onStopWork: { store.stopWork(task.id) },
        onStop: { task.paused ? store.stopPausedLaunch(task.id) : store.stopLaunch(task.id, pause: false) },
        onResume: { store.resumeLaunch(task.id) },
        onStopBackground: { store.stopBackground(task.id) })
    }
  }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(title).font(.caption.weight(.semibold)).foregroundStyle(Palette.inkMuted)
      content()
    }
  }
}

struct WaitingCard: View {
  let title: String
  let text: String
  let onRemove: () -> Void

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(Palette.inkMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Button(action: onRemove) { Image(systemName: "xmark.circle.fill") }
        .buttonStyle(.borderless).controlSize(.small)
        .help(String(localized: "Remove from the list"))
        .accessibilityLabel(String(localized: "Remove \(title) from the list"))
    }
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.s + 2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(RoundedRectangle(cornerRadius: Radius.l).stroke(Palette.line))
  }
}

struct RunningCard: View {
  let task: RunningTask
  var canStop = false
  var canPause: Bool?
  var canStopWork = false
  var onPause: () -> Void = {}
  var onStopWork: () -> Void = {}
  var onStop: () -> Void = {}
  var onResume: () -> Void = {}
  var onStopBackground: () -> Void = {}
  @State private var confirmsStop = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      switch task.activity {
      case .moving(let progress, let appName, let detail):
        StepProgress(
          StepProgressModel(progress: progress, appName: appName, pause: task.pause, paused: task.paused), style: .expanded,
          detail: detail
        ) {
          controls(
            why: MoveActivity.whyItCannotStop, whyNoPause: MoveActivity.whyItCannotPause,
            pause: String(localized: "Pause: what is uploaded stays"),
            resume: String(localized: "Go on from what is uploaded"),
            stop: String(localized: "Stop: \(appName) stays as it is on this Mac"))
        }
        if confirmsStop {
          confirmation(MoveActivity.stopQuestion(app: appName, at: progress.step))
        } else if task.paused {
          Text(MoveActivity.pausedText).font(.callout).foregroundStyle(Palette.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      case .relocating(let progress):
        StepProgress(StepProgressModel(move: progress), style: .expanded)
      case .opening(true, let download?, _):
        background(download)
      case .opening(_, let download, let label):
        opening(download: download, label: label)
      case .waiting(let title, _):
        Text(title).font(.headline)
      case .working(let label, let detail, let download):
        HStack(alignment: .firstTextBaseline) {
          Text(label.hasSuffix("…") ? String(label.dropLast()) : label).font(.headline)
          Spacer()
          if canStopWork {
            Button(action: onStopWork) { Image(systemName: "stop.fill") }
              .buttonStyle(.borderless).controlSize(.small)
              .help(String(localized: "Stop: nothing changes on the drive"))
              .accessibilityLabel(String(localized: "Stop checking \(task.appName)"))
          }
        }
        if let download, let fraction = download.fraction {
          ProgressView(value: fraction)
            .accessibilityValue("\(Int(fraction * 100)) percent, \(timeLeft(download))")
          HStack {
            Text(numbers(download)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
            Spacer()
            if task.pause == nil { Text(timeLeft(download)).font(.callout).monospacedDigit() }
          }
        } else {
          ProgressView().progressViewStyle(.linear)
        }
        if let detail, task.needsYou != nil {
          Text(detail).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        } else if let detail {
          Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
        }
      }
      if let pause = task.pause { PauseLine(pause: pause) }
    }
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.s + 2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.l))
    .overlay(RoundedRectangle(cornerRadius: Radius.l).stroke(Palette.line))
  }

  @ViewBuilder private func background(_ download: DownloadProgress) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(BackgroundDownload.title(app: task.appName)).font(.headline)
      Spacer()
      Button(action: onStopBackground) { Image(systemName: "stop.fill") }
        .buttonStyle(.borderless).controlSize(.small)
        .help(String(localized: "Stop: the rest downloads when the app reads it"))
        .accessibilityLabel(String(localized: "Stop downloading what \(task.appName) reads later"))
    }
    Text(BackgroundDownload.explanation(app: task.appName))
      .font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
    if let fraction = download.fraction {
      ProgressView(value: fraction)
        .accessibilityValue("\(Int(fraction * 100)) percent, \(timeLeft(download))")
    }
    HStack {
      Text(numbers(download)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
      Spacer()
      if task.pause == nil { Text(timeLeft(download)).font(.callout).monospacedDigit() }
    }
  }

  @ViewBuilder private func opening(download: DownloadProgress?, label: String?) -> some View {
    let first = LaunchActivity.isFirstLaunch(label)
    let downloaded = download.map { $0.totalBytes > 0 && $0.doneBytes >= $0.totalBytes } ?? false
    HStack(alignment: .firstTextBaseline) {
      Text(LaunchActivity.title(app: task.appName, label: label)).font(.headline)
      Spacer()
      launchControls(download: download)
    }
    if confirmsStop {
      stopQuestion(label: label)
    } else if task.paused {
      Text("Paused").font(.callout).foregroundStyle(Palette.inkMuted)
    } else if first {
      Text("Step \(downloaded ? 2 : 1) of 2 · \(downloaded ? String(localized: "macOS checks the app and opens it") : String(localized: "Downloading the whole app"))")
        .font(.callout).foregroundStyle(Palette.inkMuted)
    } else if let label {
      Text(LaunchActivity.step(label)).font(.callout).foregroundStyle(Palette.inkMuted)
    }
    if task.paused {
      if let fraction = download?.fraction {
        ProgressView(value: fraction).accessibilityValue("\(Int(fraction * 100)) percent, paused")
      }
    } else if let download, let fraction = download.fraction, !downloaded {
      ProgressView(value: fraction)
        .accessibilityValue("\(Int(fraction * 100)) percent, \(timeLeft(download, label: label))")
      HStack {
        Text(numbers(download)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        Spacer()
        if task.pause == nil { Text(timeLeft(download, label: label)).font(.callout).monospacedDigit() }
      }
    } else {
      ProgressView().progressViewStyle(.linear)
    }
    if first && !task.paused {
      Text("macOS reads every part of an app the first time it opens on a Mac, so all of it downloads before it opens. Later launches download only what the app reads.")
        .font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private func launchControls(download: DownloadProgress?) -> some View {
    let why = LaunchActivity.whyItCannotStop(download)
    controls(
      why: why, whyNoPause: why, pause: String(localized: "Pause: what is downloaded stays"),
      resume: String(localized: "Go on from what is downloaded"), stop: String(localized: "Stop: what is downloaded stays"))
  }

  @ViewBuilder private func controls(why: String, whyNoPause: String, pause: String, resume: String, stop: String) -> some View {
    let pausable = canPause ?? canStop
    HStack(spacing: Spacing.xs) {
      if task.paused {
        Button(action: onResume) { Image(systemName: "play.fill") }
          .help(resume)
          .accessibilityLabel(String(localized: "Resume \(task.appName)"))
      } else {
        Button(action: onPause) { Image(systemName: "pause.fill") }
          .disabled(!pausable)
          .help(pausable ? pause : whyNoPause)
          .accessibilityLabel(String(localized: "Pause \(task.appName)"))
      }
      Button { confirmsStop = true } label: { Image(systemName: "stop.fill") }
        .disabled(!(canStop || task.paused) || confirmsStop)
        .help(canStop || task.paused ? stop : why)
        .accessibilityLabel(String(localized: "Stop \(task.appName)"))
    }
    .buttonStyle(.borderless)
    .controlSize(.small)
  }

  @ViewBuilder private func stopQuestion(label: String?) -> some View {
    confirmation(LaunchActivity.stopQuestion(app: task.appName, label: label))
  }

  @ViewBuilder private func confirmation(_ question: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Text(question)
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: Spacing.s) {
        Button("Stop", role: .destructive) {
          confirmsStop = false
          onStop()
        }
        Button(task.paused ? String(localized: "Keep it paused") : String(localized: "Keep going")) { confirmsStop = false }
          .keyboardShortcut(.cancelAction)
      }
      .buttonStyle(.bordered).controlSize(.small)
    }
  }

  private func timeLeft(_ download: DownloadProgress, label: String? = nil) -> String {
    TimeLeft.long(seconds: LaunchActivity.secondsLeft(download: download, label: label), pause: task.pause)
  }

  private func numbers(_ download: DownloadProgress) -> String {
    let sizes = String(localized: "\(Bytes.text(download.doneBytes)) of \(Bytes.text(download.totalBytes))")
    guard task.pause == nil, !task.paused, let speed = download.bytesPerSecond else { return sizes }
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
          if task.outcome == .stopped && canRetry {
            if let again = task.againTitle {
              Button(action: onRetry) { Label(again, systemImage: "arrow.clockwise") }
            } else {
              Button(action: onRetry) { Label("Open again", systemImage: "play") }
                .accessibilityLabel(String(localized: "Open \(task.appName) again"))
            }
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
      .font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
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
