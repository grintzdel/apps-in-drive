import AppsInDriveCore

public struct StepProgressModel: Equatable, Sendable {
  public enum State: Equatable, Sendable { case done, current, later, stopped }

  public struct StepRow: Equatable, Sendable {
    public let step: MoveProgress.Step
    public let state: State

    public var accessibilityLabel: String {
      let state = switch state {
      case .done: "done"
      case .current: "in progress"
      case .later: "not started"
      case .stopped: "stopped"
      }
      return "\(step.title), \(state)"
    }
  }

  public let title: String
  public let stepLine: String
  public let steps: [StepRow]
  public let fraction: Double?
  public let numbers: String?
  public let stopped: Bool

  public init(progress: MoveProgress, appName: String, stopped: Bool = false) {
    let current = progress.step
    let total = MoveProgress.Step.allCases.count
    self.stopped = stopped
    title = stopped ? "Moving \(appName) stopped" : "Moving \(appName) to the drive"
    stepLine = "Step \(current.number) of \(total) · \(current.title)"
    steps = MoveProgress.Step.allCases.map { step in
      let state: State =
        step.number < current.number ? .done : step == current ? (stopped ? .stopped : .current) : .later
      return StepRow(step: step, state: state)
    }
    fraction = stopped ? nil : progress.fraction
    numbers = stopped ? nil : progress.transfer.map {
      "\(Bytes.text($0.doneBytes)) of \(Bytes.text($0.totalBytes)) · \(TimeLeft.text(seconds: $0.secondsLeft))"
    }
  }
}
