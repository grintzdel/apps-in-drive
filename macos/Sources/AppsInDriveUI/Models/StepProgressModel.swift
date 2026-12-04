import AppsInDriveCore

public struct StepProgressModel: Equatable, Sendable {
  public enum State: Equatable, Sendable { case done, current, later, stopped }

  public struct StepRow: Equatable, Sendable {
    public let number: Int
    public let title: String
    public let state: State

    public var accessibilityLabel: String {
      let state = switch state {
      case .done: "done"
      case .current: "in progress"
      case .later: "not started"
      case .stopped: "stopped"
      }
      return "\(title), \(state)"
    }
  }

  public let title: String
  public let stepLine: String
  public let steps: [StepRow]
  public let fraction: Double?
  public let numbers: String?
  public let stopped: Bool

  public init(progress: MoveProgress, appName: String, stopped: Bool = false) {
    self.init(
      title: stopped ? "Moving \(appName) stopped" : "Moving \(appName) to the drive",
      stepTitles: MoveProgress.Step.allCases.map(\.title), current: progress.step.number, stopped: stopped,
      fraction: progress.fraction,
      numbers: progress.transfer.map {
        "\(Bytes.text($0.doneBytes)) of \(Bytes.text($0.totalBytes)) · \(TimeLeft.text(seconds: $0.secondsLeft))"
      })
  }

  public init(move: DriveMoveProgress, stopped: Bool = false) {
    self.init(
      title: stopped ? "Moving \(move.appName) stopped" : "Moving \(move.appName) to \(move.to)",
      stepTitles: DriveMoveProgress.Step.allCases.map(move.title), current: move.step.number, stopped: stopped,
      fraction: move.fraction, numbers: nil)
  }

  private init(title: String, stepTitles: [String], current: Int, stopped: Bool, fraction: Double?, numbers: String?) {
    self.title = title
    self.stopped = stopped
    stepLine = "Step \(current) of \(stepTitles.count) · \(stepTitles[current - 1])"
    steps = stepTitles.enumerated().map { index, title in
      let number = index + 1
      let state: State = number < current ? .done : number == current ? (stopped ? .stopped : .current) : .later
      return StepRow(number: number, title: title, state: state)
    }
    self.fraction = stopped ? nil : fraction
    self.numbers = stopped ? nil : numbers
  }
}
