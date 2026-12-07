import AppsInDriveCore

public struct StepProgressModel: Equatable, Sendable {
  public enum State: Equatable, Sendable { case done, current, paused, later, stopped }

  public struct StepRow: Equatable, Sendable {
    public let number: Int
    public let title: String
    public let state: State

    public var accessibilityLabel: String {
      let state = switch state {
      case .done: String(localized: "done")
      case .current: String(localized: "in progress")
      case .paused: String(localized: "paused")
      case .later: String(localized: "not started")
      case .stopped: String(localized: "stopped")
      }
      return "\(title), \(state)"
    }
  }

  public let title: String
  public let stepLine: String
  public let current: Int
  public let steps: [StepRow]
  public let fraction: Double?
  public let numbers: String?
  public let stopped: Bool
  public let pausedSymbol: String
  public let pausedTone: PaletteToken

  public var spokenValue: String {
    [stepLine, numbers].compactMap { $0 }.map(AppRowModel.spoken).joined(separator: ", ")
  }

  public func announcement(after previous: StepProgressModel) -> String? {
    guard current != previous.current || stopped != previous.stopped else { return nil }
    return [title, AppRowModel.spoken(stepLine)].joined(separator: ", ")
  }

  public init(
    progress: MoveProgress, appName: String, stopped: Bool = false, pause: TransferPause? = nil, paused: Bool = false
  ) {
    self.init(
      title: stopped ? String(localized: "Moving \(appName) stopped") : String(localized: "Moving \(appName) to the drive"),
      stepTitles: MoveProgress.Step.allCases.map(\.title), current: progress.step.number, stopped: stopped,
      fraction: progress.fraction, numbers: Self.numbers(progress, paused: paused || pause != nil),
      paused: paused || pause != nil, pausedSymbol: pause?.symbol ?? "pause.circle",
      pausedTone: pause == nil ? .inkMuted : .warning)
  }

  private static func numbers(_ progress: MoveProgress, paused: Bool) -> String? {
    if paused {
      return progress.transfer.map { String(localized: "\(Bytes.text($0.doneBytes)) of \(Bytes.text($0.totalBytes))") }
    }
    let left = TimeLeft.text(seconds: progress.secondsLeft)
    guard let transfer = progress.transfer else { return progress.secondsLeft == nil ? nil : left }
    return String(localized: "\(Bytes.text(transfer.doneBytes)) of \(Bytes.text(transfer.totalBytes)) · \(left)")
  }

  public init(move: DriveMoveProgress, stopped: Bool = false) {
    self.init(
      title: stopped ? String(localized: "Moving \(move.appName) stopped") : String(localized: "Moving \(move.appName) to \(move.to)"),
      stepTitles: DriveMoveProgress.Step.allCases.map(move.title), current: move.step.number, stopped: stopped,
      fraction: move.fraction, numbers: Self.numbers(move))
  }

  private static func numbers(_ move: DriveMoveProgress) -> String? {
    guard let seconds = move.secondsLeft else { return nil }
    guard let transfer = move.transfer else { return TimeLeft.text(seconds: seconds) }
    return String(localized: "\(Bytes.text(transfer.doneBytes)) of \(Bytes.text(transfer.totalBytes)) · \(TimeLeft.text(seconds: seconds))")
  }

  private init(
    title: String, stepTitles: [String], current: Int, stopped: Bool, fraction: Double?, numbers: String?,
    paused: Bool = false, pausedSymbol: String = "pause.circle", pausedTone: PaletteToken = .inkMuted
  ) {
    self.title = title
    self.current = current
    self.stopped = stopped
    self.pausedSymbol = pausedSymbol
    self.pausedTone = pausedTone
    stepLine = String(localized: "Step \(current) of \(stepTitles.count) · \(stepTitles[current - 1])")
    steps = stepTitles.enumerated().map { index, title in
      let number = index + 1
      let now: State = stopped ? .stopped : paused ? .paused : .current
      let state: State = number < current ? .done : number == current ? now : .later
      return StepRow(number: number, title: title, state: state)
    }
    self.fraction = stopped ? nil : fraction
    self.numbers = stopped ? nil : numbers
  }
}
